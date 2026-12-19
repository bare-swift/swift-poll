// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// Errors thrown by ``Poller``.
///
/// This enum is not frozen: a later minor release may add cases. Include a `default:` case
/// when you `switch` over it.
public enum PollError: Error, Sendable, Hashable, CustomStringConvertible {
    /// A system call failed. `operation` names the call, such as `"epoll_ctl"`.
    case system(errno: Int32, operation: String)
    /// The file descriptor is already registered with this poller (`EEXIST`).
    case alreadyRegistered(fd: Int32)
    /// The file descriptor is not registered with this poller (`ENOENT`).
    case notRegistered(fd: Int32)
    /// The key is ``Poller/reservedKey``, which the poller uses for notifications.
    case reservedKey

    public var description: String {
        switch self {
        case let .system(errno, operation): "\(operation) failed with errno \(errno)"
        case let .alreadyRegistered(fd): "file descriptor \(fd) is already registered"
        case let .notRegistered(fd): "file descriptor \(fd) is not registered"
        case .reservedKey: "the key is not allowed to be Int.max"
        }
    }
}
