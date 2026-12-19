// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Builds a ``PollError`` from the current `errno`.
@inline(__always)
func lastError(_ operation: String, fd: Int32 = -1) -> PollError {
    let code = errno
    switch code {
    case EEXIST where fd >= 0: return .alreadyRegistered(fd: fd)
    case ENOENT where fd >= 0: return .notRegistered(fd: fd)
    default: return .system(errno: code, operation: operation)
    }
}

/// Splits a non-negative duration into whole seconds and nanoseconds.
@inline(__always)
func secondsAndNanoseconds(_ duration: Duration) -> (seconds: Int64, nanoseconds: Int64) {
    let (seconds, attoseconds) = duration.components
    return (seconds, attoseconds / 1_000_000_000)
}

/// `EINTR`, re-exported so the platform-independent `Poller` can test for it.
let interruptedErrno: Int32 = EINTR

/// Closes a file descriptor, ignoring errors (as `OwnedFd`'s `Drop` does).
@inline(__always)
func closeFD(_ fd: Int32) {
    _ = close(fd)
}
