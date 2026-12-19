// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Port of polling 3.11.0 tests/notify.rs.

import Testing
@testable import Poll

extension PollTests {
    @Suite struct Notify {
        @Test func simple() throws {
            let poller = try Poller()
            var events = Events()
            for _ in 0..<10 {
                try poller.notify()
                try poller.wait(&events, timeout: nil)
                #expect(events.isEmpty)
            }
        }

        @Test func concurrent() throws {
            let poller = try Poller()
            var events = Events()
            for _ in 0..<2 {
                let thread = TestThread {
                    sleepThread(milliseconds: 0)
                    try! poller.notify()
                }
                try poller.wait(&events, timeout: nil)
                thread.join()
            }
        }
    }
}
