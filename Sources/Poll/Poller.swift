// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import Synchronization

/// Waits for I/O readiness on many file descriptors at once.
///
/// `Poller` wraps epoll on Linux and kqueue on Darwin. Register a file descriptor with
/// ``add(_:_:mode:)``, then call ``wait(_:timeout:)`` to block until one or more registered
/// descriptors are ready. Every method can be called from any thread, including while another
/// thread is blocked in `wait`; ``notify()`` wakes that thread.
///
/// ```swift
/// let poller = try Poller()
/// try poller.add(socket, .readable(7))
/// var events = Events()
/// try poller.wait(&events, timeout: .seconds(1))
/// for event in events where event.key == 7 {
///     // `socket` is readable. In the default oneshot mode, call
///     // `modify` to receive the next event.
/// }
/// try poller.delete(socket)
/// ```
///
/// The poller does not own registered file descriptors. Delete a descriptor before you close it.
public final class Poller: Sendable {
    /// The key the poller uses internally for notifications. Registering it throws
    /// ``PollError/reservedKey``.
    public static let reservedKey = Int.max

    let backend: Backend
    /// Held by the thread inside `wait`. A second concurrent `wait` returns at once.
    private let waiting = Atomic<Bool>(false)
    /// Whether a notification is pending, so repeated `notify` calls cost one wakeup.
    private let notified = Atomic<Bool>(false)

    /// Creates a poller.
    public init() throws(PollError) {
        backend = try Backend()
    }

    #if os(Linux)
    /// Test hook: use the pipe notifier even where eventfd works, as `polling`'s
    /// `polling_test_epoll_pipe` cfg does.
    init(forcePipeNotifier: Bool) throws(PollError) {
        backend = try Backend(forcePipeNotifier: forcePipeNotifier)
    }
    #endif

    /// Whether level-triggered mode is supported. `true` on epoll and kqueue.
    public var supportsLevel: Bool { true }

    /// Whether edge-triggered mode is supported. `true` on epoll and kqueue.
    public var supportsEdge: Bool { true }

    /// Registers a file descriptor with the given interest.
    ///
    /// - Precondition: `fd` stays open until it is passed to ``delete(_:)``.
    /// - Throws: ``PollError/alreadyRegistered(fd:)`` if `fd` is already registered,
    ///   ``PollError/reservedKey`` if the key is ``reservedKey``.
    public func add(_ fd: Int32, _ interest: Event, mode: PollMode = .oneshot) throws(PollError) {
        guard interest.key != Self.reservedKey else { throw .reservedKey }
        try backend.add(fd, interest, mode: mode)
    }

    /// Changes the interest of a registered file descriptor. In oneshot mode this also
    /// re-enables it after an event.
    ///
    /// - Throws: ``PollError/notRegistered(fd:)`` if `fd` is not registered.
    public func modify(_ fd: Int32, _ interest: Event, mode: PollMode = .oneshot) throws(PollError) {
        guard interest.key != Self.reservedKey else { throw .reservedKey }
        try backend.modify(fd, interest, mode: mode)
    }

    /// Removes a file descriptor from the poller.
    ///
    /// - Throws: ``PollError/notRegistered(fd:)`` if `fd` is not registered.
    public func delete(_ fd: Int32) throws(PollError) {
        try backend.delete(fd)
    }

    /// Waits for at least one event, a notification, or the timeout, and appends what arrived
    /// to `events`.
    ///
    /// A `nil` timeout waits forever, and `.zero` does not block. If another thread is already
    /// waiting on this poller, this call returns at once without blocking.
    ///
    /// - Returns: The number of events in `events` afterwards.
    @discardableResult
    public func wait(_ events: inout Events, timeout: Duration?) throws(PollError) -> Int {
        try waitImpl(&events, deadline: timeout.map { ContinuousClock.now.advanced(by: $0) })
    }

    /// Waits as ``wait(_:timeout:)`` does, until a deadline.
    @discardableResult
    public func wait(_ events: inout Events, deadline: ContinuousClock.Instant) throws(PollError) -> Int {
        try waitImpl(&events, deadline: deadline)
    }

    private func waitImpl(_ events: inout Events, deadline: ContinuousClock.Instant?) throws(PollError) -> Int {
        guard waiting.compareExchange(expected: false, desired: true, ordering: .acquiring).exchanged else {
            return 0
        }
        defer { waiting.store(false, ordering: .releasing) }
        while true {
            do {
                try backend.wait(&events, deadline: deadline)
            } catch {
                if case .system(errno: interruptedErrno, operation: _) = error {
                    events.clear()
                    continue
                }
                throw error
            }
            _ = notified.exchange(false, ordering: .sequentiallyConsistent)
            return events.count
        }
    }

    /// Wakes the current or the next call to ``wait(_:timeout:)``.
    ///
    /// Safe to call from any thread. Calls made before the woken `wait` returns are merged.
    public func notify() throws(PollError) {
        if notified.compareExchange(expected: false, desired: true, ordering: .sequentiallyConsistent).exchanged {
            try backend.notify()
        }
    }
}
