// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.
//
// Tests with no upstream counterpart. See Tests/Vectors/EXCEPTIONS.md.

import Testing
@testable import Poll

extension PollTests {
    @Suite struct Added {
        @Test func reservedKeyIsRejected() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            #expect(throws: PollError.reservedKey) {
                try poller.add(reader.fd, .readable(Poller.reservedKey))
            }
            try poller.add(reader.fd, .readable(1))
            #expect(throws: PollError.reservedKey) {
                try poller.modify(reader.fd, .readable(Poller.reservedKey))
            }
            try poller.delete(reader.fd)
        }

        @Test func unregisteredDescriptor() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            #expect(throws: PollError.notRegistered(fd: reader.fd)) {
                try poller.modify(reader.fd, .readable(1))
            }
            #expect(throws: PollError.notRegistered(fd: reader.fd)) {
                try poller.delete(reader.fd)
            }
        }

        /// A full list receives nothing more and does not block on the kernel.
        @Test func fullEventsList() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            try poller.add(reader.fd, .readable(1), mode: .level)
            try writer.writeAll([1])
            var events = Events(capacity: 1)
            #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
            #expect(try poller.wait(&events, timeout: .zero) == 1)
            events.clear()
            #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
            try poller.delete(reader.fd)
        }

        @Test func writableAndLargeKeys() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            let key = Int.max - 1
            try poller.add(writer.fd, .writable(key))
            var events = Events()
            #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .writable(key))
            try poller.delete(writer.fd)
        }

        #if os(Linux)
        /// The pipe fallback for containers without eventfd.
        @Test func pipeNotifier() throws {
            let poller = try Poller(forcePipeNotifier: true)
            var events = Events()
            for _ in 0..<10 {
                try poller.notify()
                try poller.wait(&events, timeout: nil)
                #expect(events.isEmpty)
            }
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            try poller.add(reader.fd, .readable(3))
            try writer.writeAll([1])
            #expect(try poller.wait(&events, timeout: .seconds(1)) == 1)
            try poller.delete(reader.fd)
        }
        #endif
    }
}
