// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// A reusable list of events filled by ``Poller/wait(_:timeout:)``.
///
/// `wait` appends to the list rather than replacing it, up to ``capacity`` events. Call
/// ``clear()`` between waits when you only want the newest events.
public struct Events: Sendable, Sequence {
    /// The default capacity, 1024 events.
    public static let defaultCapacity = 1024

    var list: [Event]

    /// The most events the list holds.
    public let capacity: Int

    /// Creates an empty list that holds up to `capacity` events.
    ///
    /// - Precondition: `capacity > 0`.
    public init(capacity: Int = Events.defaultCapacity) {
        precondition(capacity > 0, "Events capacity must be positive")
        self.capacity = capacity
        self.list = []
        self.list.reserveCapacity(capacity)
    }

    /// The number of events in the list.
    public var count: Int { list.count }

    /// Whether the list has no events.
    public var isEmpty: Bool { list.isEmpty }

    /// Room left before the list is full.
    var spare: Int { capacity - list.count }

    /// Removes every event, keeping the storage.
    public mutating func clear() {
        list.removeAll(keepingCapacity: true)
    }

    public func makeIterator() -> IndexingIterator<[Event]> {
        list.makeIterator()
    }
}
