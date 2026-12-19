// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// Interest in I/O events, or a readiness event delivered by ``Poller/wait(_:timeout:)``.
///
/// Pass an `Event` to ``Poller/add(_:_:mode:)`` or ``Poller/modify(_:_:mode:)`` to say which
/// readiness you want reported for a file descriptor, and under which key. ``Poller/wait(_:timeout:)``
/// reports events with the same key.
public struct Event: Sendable, Hashable, CustomStringConvertible {
    /// The key that identifies the source. ``Poller/reservedKey`` may not be used.
    public var key: Int
    /// Interest in, or readiness for, reading.
    public var readable: Bool
    /// Interest in, or readiness for, writing.
    public var writable: Bool

    /// Backend flags. On epoll this holds the raw `EPOLL*` bits; on kqueue it is unused.
    var extra: UInt32

    /// Creates an event.
    public init(key: Int, readable: Bool, writable: Bool) {
        self.key = key
        self.readable = readable
        self.writable = writable
        self.extra = 0
    }

    init(key: Int, readable: Bool, writable: Bool, extra: UInt32) {
        self.key = key
        self.readable = readable
        self.writable = writable
        self.extra = extra
    }

    /// Interest in both reading and writing.
    public static func all(_ key: Int) -> Event { Event(key: key, readable: true, writable: true) }

    /// Interest in reading only.
    public static func readable(_ key: Int) -> Event { Event(key: key, readable: true, writable: false) }

    /// Interest in writing only.
    public static func writable(_ key: Int) -> Event { Event(key: key, readable: false, writable: true) }

    /// No interest. Use it to keep a source registered without receiving events.
    public static func none(_ key: Int) -> Event { Event(key: key, readable: false, writable: false) }

    /// Whether the event reports a hang-up (`EPOLLHUP`). Always `false` on kqueue.
    public var isInterrupt: Bool {
        #if os(Linux)
        extra & Backend.hupFlag != 0
        #else
        false
        #endif
    }

    /// Whether the event reports urgent data (`EPOLLPRI`). Always `false` on kqueue.
    public var isPriority: Bool {
        #if os(Linux)
        extra & Backend.priFlag != 0
        #else
        false
        #endif
    }

    /// Whether the event reports an error condition (`EPOLLERR`), or `nil` where the
    /// backend cannot tell (kqueue).
    ///
    /// A connect that failed reports both ``isErr`` and ``isInterrupt``.
    public var isErr: Bool? {
        #if os(Linux)
        extra & Backend.errFlag != 0
        #else
        nil
        #endif
    }

    /// Asks to be told about hang-ups as well. Only meaningful on epoll.
    public func withInterrupt() -> Event {
        var copy = self
        #if os(Linux)
        copy.extra |= Backend.hupFlag
        #endif
        return copy
    }

    /// Asks to be told about urgent data as well. Only meaningful on epoll.
    public func withPriority() -> Event {
        var copy = self
        #if os(Linux)
        copy.extra |= Backend.priFlag
        #endif
        return copy
    }

    /// The same event without backend flags, for comparing with a constructed event.
    public func withNoExtra() -> Event {
        var copy = self
        copy.extra = 0
        return copy
    }

    public var description: String {
        "Event(key: \(key), readable: \(readable), writable: \(writable))"
    }
}

/// How a registered source reports readiness.
public enum PollMode: Sendable, Hashable {
    /// Report readiness once, then disable the source until it is modified again.
    /// This is the default and the most portable mode.
    case oneshot
    /// Report readiness on every ``Poller/wait(_:timeout:)`` while the source stays ready.
    case level
    /// Report readiness only when it changes from not-ready to ready.
    case edge
    /// Edge-triggered, and disabled after the first event until modified again.
    case edgeOneshot
}
