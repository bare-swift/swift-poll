// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Port of polling 3.11.0 tests/multiple_pollers.rs: one source in two pollers.

import Testing
@testable import Poll

private func expectNone(_ poller: Poller, _ events: inout Events) throws {
    #expect(try poller.wait(&events, timeout: .seconds(1)) == 0)
    #expect(events.isEmpty)
}

private func expectOne(_ poller: Poller, _ events: inout Events, key: Int) throws {
    #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
    #expect(events.count == 1)
    #expect(events.first { _ in true }?.withNoExtra() == .readable(key))
}

private func expectZeroOrOne(_ poller: Poller, _ events: inout Events, key: Int) throws {
    switch try poller.wait(&events, timeout: .seconds(1)) {
    case 1:
        #expect(events.count == 1)
        #expect(events.first { _ in true }?.withNoExtra() == .readable(key))
    case 0:
        #expect(events.isEmpty)
    case let n:
        Issue.record("unexpected event count \(n)")
    }
}

extension PollTests {
    @Suite struct MultiplePollers {
        @Test func levelTriggered() throws {
            let poller1 = try Poller()
            let poller2 = try Poller()
            var events = Events()
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            try poller1.add(reader.fd, .readable(1), mode: .level)
            try poller2.add(reader.fd, .readable(2), mode: .level)

            try expectNone(poller1, &events)
            try expectNone(poller2, &events)

            try writer.writeAll([1])
            try expectOne(poller1, &events, key: 1)
            events.clear()
            try expectZeroOrOne(poller2, &events, key: 2)

            // Writing more data should cause the same event.
            try writer.writeAll([1])
            events.clear()
            try expectOne(poller1, &events, key: 1)
            events.clear()
            try expectZeroOrOne(poller2, &events, key: 2)

            _ = try reader.readExact(2)
            events.clear()
            try expectNone(poller1, &events)
            try expectNone(poller2, &events)

            try poller1.delete(reader.fd)
            try poller2.delete(reader.fd)
        }

        @Test func edgeTriggered() throws {
            let poller1 = try Poller()
            let poller2 = try Poller()
            var events = Events()
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            try poller1.add(reader.fd, .readable(1), mode: .edge)
            try poller2.add(reader.fd, .readable(2), mode: .edge)

            try expectNone(poller1, &events)
            try expectNone(poller2, &events)

            // Both pollers should have an event.
            try writer.writeAll([1])
            try expectOne(poller1, &events, key: 1)
            events.clear()
            try expectOne(poller2, &events, key: 2)

            // Writing again should cause one event in each.
            try writer.writeAll([1])
            events.clear()
            try expectOne(poller1, &events, key: 1)
            events.clear()
            try expectOne(poller2, &events, key: 2)

            _ = try reader.readExact(2)
            events.clear()
            try expectNone(poller1, &events)
            try expectNone(poller2, &events)

            try poller1.delete(reader.fd)
            try poller2.delete(reader.fd)
        }

        @Test func oneshotTriggered() throws {
            let poller1 = try Poller()
            let poller2 = try Poller()
            var events = Events()
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            try poller1.add(reader.fd, .readable(1), mode: .oneshot)
            try poller2.add(reader.fd, .readable(2), mode: .oneshot)

            try expectNone(poller1, &events)
            try expectNone(poller2, &events)

            // Sources should have either one or no events.
            try writer.writeAll([1])
            try expectZeroOrOne(poller1, &events, key: 1)
            events.clear()
            try expectZeroOrOne(poller2, &events, key: 2)
            events.clear()

            // Writing more data should not cause an event.
            try writer.writeAll([1])
            try expectNone(poller1, &events)
            try expectNone(poller2, &events)

            _ = try reader.readExact(2)
            try expectNone(poller1, &events)
            try expectNone(poller2, &events)
        }
    }
}
