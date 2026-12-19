// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import PackageDescription

let package = Package(
    name: "swift-poll",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Poll", targets: ["Poll"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-docc-plugin.git", from: "1.4.0")
    ],
    targets: [
        // Exposes the Linux headers (epoll, eventfd, timerfd) that the Glibc
        // module does not import. Empty on Darwin, where kqueue is in Darwin.
        .target(name: "CPoll"),
        .target(name: "Poll", dependencies: ["CPoll"]),
        .testTarget(
            name: "PollTests",
            dependencies: ["Poll"]
        )
    ]
)
