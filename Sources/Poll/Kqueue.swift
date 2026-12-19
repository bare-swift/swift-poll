// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

#if canImport(Darwin)
import Darwin
import Synchronization

/// The kqueue backend: `EVFILT_READ`/`EVFILT_WRITE` for readiness and `EVFILT_USER` for
/// `notify`. A port of `polling`'s `kqueue.rs`.
final class Backend: Sendable {
    let kqueueFD: Int32
    /// Registered descriptors. kqueue itself has no "already registered" error, so the set
    /// provides `add`/`modify`/`delete` the same errors as epoll.
    private let sources = Mutex<Set<Int32>>([])

    init() throws(PollError) {
        let fd = kqueue()
        guard fd >= 0 else { throw lastError("kqueue") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        kqueueFD = fd
        do {
            try submit([Self.userEvent(flags: UInt16(EV_ADD) | UInt16(EV_RECEIPT) | UInt16(EV_CLEAR), fflags: 0)])
        } catch {
            closeFD(fd)
            throw error
        }
    }

    deinit {
        _ = try? submit([Self.userEvent(flags: UInt16(EV_DELETE) | UInt16(EV_RECEIPT), fflags: 0)])
        closeFD(kqueueFD)
    }

    private static func userEvent(flags: UInt16, fflags: UInt32) -> kevent {
        kevent(
            ident: 0,
            filter: Int16(EVFILT_USER),
            flags: flags,
            fflags: fflags,
            data: 0,
            udata: UnsafeMutableRawPointer(bitPattern: Poller.reservedKey)
        )
    }

    func add(_ fd: Int32, _ event: Event, mode: PollMode) throws(PollError) {
        let inserted = sources.withLock { $0.insert(fd).inserted }
        guard inserted else { throw .alreadyRegistered(fd: fd) }
        try modify(fd, event, mode: mode)
    }

    func modify(_ fd: Int32, _ event: Event, mode: PollMode) throws(PollError) {
        let known = sources.withLock { $0.contains(fd) }
        guard known else { throw .notRegistered(fd: fd) }
        try submitInterest(fd, event, mode: mode)
    }

    func delete(_ fd: Int32) throws(PollError) {
        try modify(fd, .none(0), mode: .oneshot)
        let removed = sources.withLock { $0.remove(fd) != nil }
        guard removed else { throw .notRegistered(fd: fd) }
    }

    private func submitInterest(_ fd: Int32, _ event: Event, mode: PollMode) throws(PollError) {
        let modeFlags = Self.modeFlags(mode)
        let add = UInt16(EV_ADD) | modeFlags | UInt16(EV_RECEIPT)
        let delete = UInt16(EV_DELETE) | UInt16(EV_RECEIPT)
        let udata = UnsafeMutableRawPointer(bitPattern: event.key)
        try submit([
            kevent(ident: UInt(fd), filter: Int16(EVFILT_READ), flags: event.readable ? add : delete,
                   fflags: 0, data: 0, udata: udata),
            kevent(ident: UInt(fd), filter: Int16(EVFILT_WRITE), flags: event.writable ? add : delete,
                   fflags: 0, data: 0, udata: udata),
        ])
    }

    static func modeFlags(_ mode: PollMode) -> UInt16 {
        switch mode {
        case .oneshot: UInt16(EV_ONESHOT)
        case .level: 0
        case .edge: UInt16(EV_CLEAR)
        case .edgeOneshot: UInt16(EV_ONESHOT) | UInt16(EV_CLEAR)
        }
    }

    /// Applies changes with `EV_RECEIPT`, so each change reports its own result. Deleting a
    /// filter that was never added (`ENOENT`) and `EPIPE` are not errors, as in `polling`.
    private func submit(_ changes: [kevent]) throws(PollError) {
        var receipts: [kevent] = Array(repeating: kevent(), count: changes.count)
        let n = changes.withUnsafeBufferPointer { changeBuffer in
            receipts.withUnsafeMutableBufferPointer { receiptBuffer in
                kevent(kqueueFD, changeBuffer.baseAddress, Int32(changeBuffer.count),
                       receiptBuffer.baseAddress, Int32(receiptBuffer.count), nil)
            }
        }
        guard n >= 0 else { throw lastError("kevent") }
        for receipt in receipts.prefix(Int(n)) {
            let code = Int32(truncatingIfNeeded: receipt.data)
            if receipt.flags & UInt16(EV_ERROR) != 0, code != 0, code != ENOENT, code != EPIPE {
                throw .system(errno: code, operation: "kevent")
            }
        }
    }

    func wait(_ events: inout Events, deadline: ContinuousClock.Instant?) throws(PollError) {
        let timeout: Duration? = deadline.map { deadline in
            let remaining = deadline - ContinuousClock.now
            return remaining < .zero ? .zero : remaining
        }
        var spec = timespec()
        if let timeout {
            let (seconds, nanoseconds) = secondsAndNanoseconds(timeout)
            spec.tv_sec = Int(seconds)
            spec.tv_nsec = Int(nanoseconds)
        }

        let room = events.spare
        guard room > 0 else { return }
        var failure: Int32 = 0
        let raw = withUnsafeTemporaryAllocation(of: kevent.self, capacity: room) { buffer -> [kevent] in
            let n: Int32
            if timeout != nil {
                n = withUnsafePointer(to: spec) { kevent(kqueueFD, nil, 0, buffer.baseAddress, Int32(room), $0) }
            } else {
                n = kevent(kqueueFD, nil, 0, buffer.baseAddress, Int32(room), nil)
            }
            guard n >= 0 else {
                failure = errno
                return []
            }
            return Array(buffer.prefix(Int(n)))
        }
        if failure != 0 { throw .system(errno: failure, operation: "kevent") }

        for ev in raw {
            let key = Int(bitPattern: ev.udata)
            if key == Poller.reservedKey { continue }
            let isRead = ev.filter == Int16(EVFILT_READ)
            events.list.append(Event(
                key: key,
                readable: isRead,
                writable: ev.filter == Int16(EVFILT_WRITE) || (isRead && ev.flags & UInt16(EV_EOF) != 0),
                extra: 0
            ))
        }
    }

    func notify() throws(PollError) {
        try submit([Self.userEvent(flags: UInt16(EV_ADD) | UInt16(EV_RECEIPT), fflags: UInt32(NOTE_TRIGGER))])
    }
}
#endif
