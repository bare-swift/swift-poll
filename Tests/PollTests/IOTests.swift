// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Port of polling 3.11.0 tests/io.rs and tests/many_connections.rs.

import Testing
@testable import Poll

extension PollTests {
    @Suite struct IO {
        @Test func basicIO() throws {
            let poller = try Poller()
            let (read, write) = try tcpPair()
            defer { read.close(); write.close() }
            try poller.add(read.fd, .readable(1))

            // Nothing should be available at first.
            var events = Events()
            #expect(try poller.wait(&events, timeout: .zero) == 0)
            #expect(events.isEmpty)

            // After a write, the event should be available now.
            try write.writeAll([1])
            #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(1))
            try poller.delete(read.fd)
        }

        @Test func insertTwice() throws {
            let (read, write) = try tcpPair()
            defer { read.close(); write.close() }
            let poller = try Poller()
            try poller.add(read.fd, .readable(1))
            #expect(throws: PollError.alreadyRegistered(fd: read.fd)) {
                try poller.add(read.fd, .readable(1))
            }

            try write.writeAll([1])
            var events = Events()
            #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(1))
            try poller.delete(read.fd)
        }

        /// `wait` appends events rather than overwriting them.
        @Test func appendEvents() throws {
            var pairs: [(TestSocket, TestSocket)] = []
            for _ in 0..<4 { pairs.append(try tcpPair()) }
            defer { for (a, b) in pairs { a.close(); b.close() } }

            let poller = try Poller()
            for (read, _) in pairs { try poller.add(read.fd, .readable(1)) }

            var events = Events()
            for (index, (_, write)) in pairs.enumerated() {
                try write.writeAll([1])
                #expect(try poller.wait(&events, timeout: .seconds(1)) == index + 1)
                #expect(events.count == index + 1)
                for event in events { #expect(event.withNoExtra() == .readable(1)) }
            }
            for (read, _) in pairs { try poller.delete(read.fd) }
        }
    }

    @Suite struct ManyConnections {
        /// More than 32 connections can be polled at once.
        @Test func manyConnections() throws {
            var connections: [(Int, TestSocket, TestSocket)] = []
            for i in 0..<100 {
                let (reader, writer) = try tcpPair()
                connections.append((i, reader, writer))
            }
            let poller = try Poller()
            for (i, reader, _) in connections { try poller.add(reader.fd, .readable(i)) }

            var events = Events()
            var generator = SystemRandomNumberGenerator()
            while !connections.isEmpty {
                let (id, reader, writer) = connections.remove(at: Int.random(in: 0..<connections.count, using: &generator))
                try writer.writeAll([1])
                try poller.wait(&events, timeout: .seconds(10))
                let current = Array(events)
                #expect(current.count == 1, "events: \(current)")
                #expect(current.first?.withNoExtra() == .readable(id))
                #expect(try reader.readExact(1) == [1])
                try poller.delete(reader.fd)
                events.clear()
                reader.close()
                writer.close()
            }
        }
    }
}
