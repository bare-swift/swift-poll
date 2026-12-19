// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

#if os(Linux)
import CPoll
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// The epoll backend: epoll for readiness, an eventfd (or a pipe) for `notify`, and a
/// timerfd for timeouts finer than epoll's milliseconds. A port of `polling`'s `epoll.rs`.
final class Backend: Sendable {
    static let hupFlag: UInt32 = EPOLLHUP.rawValue
    static let priFlag: UInt32 = EPOLLPRI.rawValue
    static let errFlag: UInt32 = EPOLLERR.rawValue

    static let readFlags: UInt32 = EPOLLIN.rawValue | EPOLLHUP.rawValue | EPOLLERR.rawValue | EPOLLPRI.rawValue
    static let writeFlags: UInt32 = EPOLLOUT.rawValue | EPOLLHUP.rawValue | EPOLLERR.rawValue

    let epollFD: Int32
    let notifier: Notifier
    /// `-1` when timerfd is unavailable; timeouts then fall back to epoll's milliseconds.
    let timerFD: Int32

    init(forcePipeNotifier: Bool = false) throws(PollError) {
        let epollFD = epoll_create1(Int32(EPOLL_CLOEXEC))
        guard epollFD >= 0 else { throw lastError("epoll_create1") }
        let notifier: Notifier
        do {
            notifier = try Notifier(forcePipe: forcePipeNotifier)
        } catch {
            closeFD(epollFD)
            throw error
        }
        self.epollFD = epollFD
        self.notifier = notifier
        self.timerFD = timerfd_create(CLOCK_MONOTONIC, Int32(TFD_CLOEXEC) | Int32(TFD_NONBLOCK))

        if timerFD >= 0 {
            try add(timerFD, .none(Poller.reservedKey), mode: .oneshot)
        }
        try add(notifier.fd, .readable(Poller.reservedKey), mode: .oneshot)
    }

    deinit {
        if timerFD >= 0 { closeFD(timerFD) }
        notifier.close()
        closeFD(epollFD)
    }

    func add(_ fd: Int32, _ event: Event, mode: PollMode) throws(PollError) {
        try control(EPOLL_CTL_ADD, fd, event, mode: mode)
    }

    func modify(_ fd: Int32, _ event: Event, mode: PollMode) throws(PollError) {
        try control(EPOLL_CTL_MOD, fd, event, mode: mode)
    }

    func delete(_ fd: Int32) throws(PollError) {
        var unused = epoll_event()
        if epoll_ctl(epollFD, EPOLL_CTL_DEL, fd, &unused) != 0 {
            throw lastError("epoll_ctl", fd: fd)
        }
    }

    private func control(_ op: Int32, _ fd: Int32, _ event: Event, mode: PollMode) throws(PollError) {
        var ev = epoll_event()
        ev.events = Self.flags(event, mode) | event.extra
        ev.data.u64 = UInt64(UInt(bitPattern: event.key))
        if epoll_ctl(epollFD, op, fd, &ev) != 0 {
            throw lastError("epoll_ctl", fd: fd)
        }
    }

    static func flags(_ interest: Event, _ mode: PollMode) -> UInt32 {
        var flags: UInt32
        switch mode {
        case .oneshot: flags = EPOLLONESHOT.rawValue
        case .level: flags = 0
        case .edge: flags = EPOLLET.rawValue
        case .edgeOneshot: flags = EPOLLET.rawValue | EPOLLONESHOT.rawValue
        }
        if interest.readable { flags |= readFlags }
        if interest.writable { flags |= writeFlags }
        return flags
    }

    func wait(_ events: inout Events, deadline: ContinuousClock.Instant?) throws(PollError) {
        let timeout: Duration? = deadline.map { deadline in
            let remaining = deadline - ContinuousClock.now
            return remaining < .zero ? .zero : remaining
        }

        if timerFD >= 0 {
            var spec = itimerspec()
            if let timeout {
                let (seconds, nanoseconds) = secondsAndNanoseconds(timeout)
                spec.it_value.tv_sec = Int(seconds)
                spec.it_value.tv_nsec = Int(nanoseconds)
            }
            if timerfd_settime(timerFD, 0, &spec, nil) != 0 {
                throw lastError("timerfd_settime")
            }
            try modify(timerFD, .readable(Poller.reservedKey), mode: .oneshot)
        }

        // With a timerfd armed, epoll itself waits forever unless the timeout is zero.
        let milliseconds: Int32
        switch timeout {
        case .some(.zero):
            milliseconds = 0
        case let .some(timeout) where timerFD < 0:
            let (seconds, nanoseconds) = secondsAndNanoseconds(timeout)
            let total = seconds.multipliedReportingOverflow(by: 1000)
            if total.overflow || total.partialValue > Int64(Int32.max) {
                milliseconds = -1
            } else {
                let rounded = total.partialValue + (nanoseconds + 999_999) / 1_000_000
                milliseconds = Int32(clamping: rounded)
            }
        default:
            milliseconds = -1
        }

        let room = events.spare
        if room > 0 {
            var failure: Int32 = 0
            let raw = withUnsafeTemporaryAllocation(of: epoll_event.self, capacity: room) { buffer -> [epoll_event] in
                let n = epoll_wait(epollFD, buffer.baseAddress!, Int32(room), milliseconds)
                guard n >= 0 else {
                    failure = errno
                    return []
                }
                return Array(buffer.prefix(Int(n)))
            }
            if failure != 0 { throw .system(errno: failure, operation: "epoll_wait") }
            for ev in raw {
                let key = Int(bitPattern: UInt(ev.data.u64))
                if key == Poller.reservedKey { continue }
                let flags = ev.events
                events.list.append(Event(
                    key: key,
                    readable: flags & Self.readFlags != 0,
                    writable: flags & Self.writeFlags != 0,
                    extra: flags
                ))
            }
        }

        notifier.clear()
        try modify(notifier.fd, .readable(Poller.reservedKey), mode: .oneshot)
    }

    func notify() throws(PollError) {
        notifier.notify()
    }
}

/// Wakes a blocked `epoll_wait`. An eventfd where the kernel allows it, otherwise a
/// non-blocking pipe (some container runtimes hide eventfd).
struct Notifier: Sendable {
    let fd: Int32
    /// The write end of the pipe, or `-1` when `fd` is an eventfd.
    let writeFD: Int32

    init(forcePipe: Bool = false) throws(PollError) {
        let event = forcePipe ? -1 : eventfd(0, Int32(EFD_CLOEXEC) | Int32(EFD_NONBLOCK))
        if event >= 0 {
            fd = event
            writeFD = -1
            return
        }
        var ends: (Int32, Int32) = (-1, -1)
        let result = withUnsafeMutablePointer(to: &ends) {
            $0.withMemoryRebound(to: Int32.self, capacity: 2) { pipe($0) }
        }
        guard result == 0 else { throw lastError("pipe") }
        // Same fallback as `polling`: set close-on-exec on both ends, non-blocking on the read end.
        _ = fcntl(ends.0, F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends.1, F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends.0, F_SETFL, fcntl(ends.0, F_GETFL) | O_NONBLOCK)
        fd = ends.0
        writeFD = ends.1
    }

    func notify() {
        if writeFD < 0 {
            var one: UInt64 = 1
            _ = write(fd, &one, 8)
        } else {
            var zero: UInt8 = 0
            _ = write(writeFD, &zero, 1)
        }
    }

    func clear() {
        if writeFD < 0 {
            var value: UInt64 = 0
            _ = read(fd, &value, 8)
        } else {
            var scratch = (UInt64(0), UInt64(0), UInt64(0), UInt64(0))
            while withUnsafeMutableBytes(of: &scratch, { read(fd, $0.baseAddress, $0.count) }) > 0 {}
        }
    }

    func close() {
        closeFD(fd)
        if writeFD >= 0 { closeFD(writeFD) }
    }
}
#endif
