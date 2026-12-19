// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.
//
// Blocking TCP sockets and threads for the tests, standing in for Rust's
// std::net and easy_parallel. Raw syscalls only: no Foundation.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct SocketError: Error, CustomStringConvertible {
    let operation: String
    let code: Int32
    var description: String { "\(operation) failed: errno \(code)" }
}

/// A blocking TCP socket.
struct TestSocket: Sendable {
    let fd: Int32

    func writeAll(_ bytes: [UInt8]) throws {
        var offset = 0
        while offset < bytes.count {
            let n = bytes[offset...].withUnsafeBytes { send(fd, $0.baseAddress, $0.count, sendFlags) }
            guard n > 0 else { throw SocketError(operation: "send", code: errno) }
            offset += n
        }
    }

    func readExact(_ count: Int) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let n = out[offset...].withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            guard n > 0 else { throw SocketError(operation: "recv", code: n == 0 ? 0 : errno) }
            offset += n
        }
        return out
    }

    /// One `recv` of up to `count` bytes.
    func readSome(_ count: Int) throws -> Int {
        var out = [UInt8](repeating: 0, count: count)
        let n = out.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
        guard n >= 0 else { throw SocketError(operation: "recv", code: errno) }
        return n
    }

    func close() { _ = closeSocket(fd) }
}

private let closeSocket: @Sendable (Int32) -> Int32 = { close($0) }

#if canImport(Darwin)
private let streamType = SOCK_STREAM
private let sendFlags: Int32 = 0
#else
private let streamType = Int32(SOCK_STREAM.rawValue)
private let sendFlags = Int32(MSG_NOSIGNAL)
#endif

private func loopback(port: UInt16) -> sockaddr_in {
    var address = sockaddr_in()
    #if canImport(Darwin)
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
    return address
}

private func check(_ result: Int32, _ operation: String) throws {
    if result < 0 { throw SocketError(operation: operation, code: errno) }
}

/// A connected pair of blocking loopback TCP sockets, like the upstream tests' `tcp_pair`.
func tcpPair() throws -> (TestSocket, TestSocket) {
    let listener = socket(AF_INET, streamType, 0)
    try check(listener, "socket")
    defer { _ = closeSocket(listener) }

    var address = loopback(port: 0)
    let size = socklen_t(MemoryLayout<sockaddr_in>.size)
    try check(withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, size) }
    }, "bind")
    try check(listen(listener, 8), "listen")
    var length = size
    try check(withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &length) }
    }, "getsockname")

    let client = socket(AF_INET, streamType, 0)
    try check(client, "socket")
    #if canImport(Darwin)
    var one: Int32 = 1
    _ = setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    #endif
    try check(withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, size) }
    }, "connect")
    let server = accept(listener, nil, nil)
    try check(server, "accept")
    #if canImport(Darwin)
    _ = setsockopt(server, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    #endif
    return (TestSocket(fd: client), TestSocket(fd: server))
}

/// A joinable OS thread, so a test can block in `wait` without tying up the
/// Swift concurrency pool.
final class TestThread: @unchecked Sendable {
    #if canImport(Darwin)
    private var handle: pthread_t?
    #else
    private var handle = pthread_t()
    #endif
    private let body: @Sendable () -> Void

    init(_ body: @escaping @Sendable () -> Void) {
        self.body = body
        let context = Unmanaged.passRetained(self).toOpaque()
        let result = pthread_create(&handle, nil, { raw in
            #if canImport(Darwin)
            let thread = Unmanaged<TestThread>.fromOpaque(raw).takeRetainedValue()
            #else
            let thread = Unmanaged<TestThread>.fromOpaque(raw!).takeRetainedValue()
            #endif
            thread.body()
            return nil
        }, context)
        precondition(result == 0, "pthread_create failed")
    }

    func join() {
        #if canImport(Darwin)
        _ = pthread_join(handle!, nil)
        #else
        _ = pthread_join(handle, nil)
        #endif
    }

    #if canImport(Darwin)
    var pthread: pthread_t { handle! }
    #else
    var pthread: pthread_t { handle }
    #endif
}

/// Sleeps the calling OS thread.
func sleepThread(milliseconds: Int) {
    var request = timespec(tv_sec: milliseconds / 1000, tv_nsec: (milliseconds % 1000) * 1_000_000)
    var remaining = timespec()
    while nanosleep(&request, &remaining) != 0 && errno == EINTR {
        request = remaining
    }
}
