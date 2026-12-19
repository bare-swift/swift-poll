// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Port of polling 3.11.0 tests/timeout.rs and tests/precision.rs.

import Testing
@testable import Poll

extension PollTests {
    @Suite struct Timeout {
        @Test func twice() throws {
            let poller = try Poller()
            var events = Events()
            for _ in 0..<2 {
                let start = ContinuousClock.now
                try poller.wait(&events, timeout: .seconds(1))
                #expect(ContinuousClock.now - start >= .seconds(1))
            }
        }

        @Test func nonBlocking() throws {
            let poller = try Poller()
            var events = Events()
            for _ in 0..<100 {
                try poller.wait(&events, timeout: .zero)
            }
        }
    }

    @Suite struct Precision {
        private func measure(_ duration: Duration) throws {
            let poller = try Poller()
            var events = Events()
            let margin = Duration.microseconds(500)
            var lowest = Duration.seconds(1000)
            for _ in 0..<1_000 {
                let start = ContinuousClock.now
                let n = try poller.wait(&events, timeout: duration)
                let elapsed = ContinuousClock.now - start
                #expect(n == 0)
                #expect(elapsed >= duration, "\(elapsed) < \(duration)")
                lowest = min(lowest, elapsed)
            }
            #expect(lowest < duration + margin, "lowest \(lowest)")
        }

        @Test func belowMillisecond() throws {
            try measure(.microseconds(100))
        }

        @Test func aboveMillisecond() throws {
            try measure(.microseconds(3_100))
        }
    }
}
