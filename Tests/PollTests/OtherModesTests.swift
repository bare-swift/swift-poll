// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Port of polling 3.11.0 tests/other_modes.rs (level and edge triggered modes).

import Testing
@testable import Poll

extension PollTests {
    @Suite struct OtherModes {
        let data: [UInt8] = [1, 2, 3, 4, 5]

        @Test func levelTriggered() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let token = 1
            let poller = try Poller()
            try poller.add(reader.fd, .readable(token), mode: .level)

            try writer.writeAll(data)

            // A "readable" notification should be delivered.
            var events = Events()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))

            // If we read some of the data, the notification should still be available.
            _ = try reader.readExact(3)
            events.clear()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))

            // If we read the rest of the data, the notification should be gone.
            _ = try reader.readExact(2)
            events.clear()
            try poller.wait(&events, timeout: .zero)
            #expect(events.isEmpty)

            // After modifying the stream and sending more data, it should be oneshot.
            try poller.modify(reader.fd, .readable(token), mode: .oneshot)
            try writer.writeAll(data)
            events.clear()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))

            // After reading, the notification should vanish.
            _ = try reader.readSome(5)
            events.clear()
            try poller.wait(&events, timeout: .zero)
            #expect(events.isEmpty)
        }

        @Test func edgeTriggered() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let token = 1
            let poller = try Poller()
            try poller.add(reader.fd, .readable(token), mode: .edge)

            try writer.writeAll(data)

            var events = Events()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))

            // If we read some of the data, the notification should not still be available.
            _ = try reader.readExact(3)
            events.clear()
            try poller.wait(&events, timeout: .zero)
            #expect(events.isEmpty)

            // If we write more data, a notification should be delivered.
            try writer.writeAll(data)
            events.clear()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))

            // After modifying the stream and sending more data, it should be oneshot.
            try poller.modify(reader.fd, .readable(token), mode: .oneshot)
            try writer.writeAll(data)
            events.clear()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))
        }

        @Test func edgeOneshotTriggered() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let token = 1
            let poller = try Poller()
            try poller.add(reader.fd, .readable(token), mode: .edgeOneshot)

            try writer.writeAll(data)

            var events = Events()
            try poller.wait(&events, timeout: .seconds(10))
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))

            // If we read some of the data, the notification should not still be available.
            _ = try reader.readExact(3)
            events.clear()
            try poller.wait(&events, timeout: .zero)
            #expect(events.isEmpty)

            // If we modify to re-enable the notification, it should be delivered.
            try poller.modify(reader.fd, .readable(token), mode: .edgeOneshot)
            events.clear()
            try poller.wait(&events, timeout: .zero)
            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(token))
        }
    }
}
