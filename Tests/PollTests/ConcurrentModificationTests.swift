// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Port of polling 3.11.0 tests/concurrent_modification.rs.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Synchronization
import Testing
@testable import Poll

extension PollTests {
    @Suite struct ConcurrentModification {
        @Test func concurrentAdd() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            var events = Events()

            let thread = TestThread {
                sleepThread(milliseconds: 100)
                try! poller.add(reader.fd, .readable(0))
                try! writer.writeAll([1])
            }
            try poller.wait(&events, timeout: nil)
            thread.join()
            try poller.delete(reader.fd)

            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(0))
        }

        @Test func concurrentModify() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            try poller.add(reader.fd, .none(0))
            var events = Events()

            let thread = TestThread {
                sleepThread(milliseconds: 100)
                try! poller.modify(reader.fd, .readable(0))
                try! writer.writeAll([1])
            }
            try poller.wait(&events, timeout: .seconds(10))
            thread.join()

            #expect(events.count == 1)
            #expect(events.first { _ in true }?.withNoExtra() == .readable(0))
        }

        /// A signal that interrupts `wait` is retried, not reported.
        ///
        /// The waiting side runs on its own pthread: Darwin refuses `pthread_kill` on the
        /// workqueue threads that run Swift concurrency (`ENOTSUP`).
        @Test func concurrentInterruption() throws {
            let (reader, writer) = try tcpPair()
            defer { reader.close(); writer.close() }
            let poller = try Poller()
            try poller.add(reader.fd, .none(0))

            // A signal that is ignored by default does not interrupt a syscall, so install
            // a handler that does nothing.
            let previous = signal(SIGURG) { _ in }
            defer { signal(SIGURG, previous) }

            let outcome = Mutex<Result<Int, PollError>?>(nil)
            let waiter = TestThread {
                var events = Events()
                let result = Result { () throws(PollError) -> Int in
                    try poller.wait(&events, timeout: .seconds(1))
                    return events.count
                }
                outcome.withLock { $0 = result }
            }
            sleepThread(milliseconds: 100)
            #expect(pthread_kill(waiter.pthread, SIGURG) == 0)
            waiter.join()

            #expect(try outcome.withLock { $0 }?.get() == 0)
        }
    }
}
