# swift-poll

Portable readiness notification over epoll (Linux) and kqueue (macOS), translated from the Rust [`polling`](https://crates.io/crates/polling) crate. It's Sendable and Foundation-free, and it doesn't use Dispatch.

Part of the [bare-swift](https://github.com/bare-swift) ecosystem. It's the lowest layer of the I/O stack in [RFC-0047](https://github.com/bare-swift/bare-swift/blob/main/rfcs/0047-io-reactor-design.md). `swift-net` builds async TCP on top of it.

## Install

```swift
.package(url: "https://github.com/bare-swift/swift-poll.git", from: "0.1.0")
```

```swift
.product(name: "Poll", package: "swift-poll")
```

## Usage

```swift
import Poll

let poller = try Poller()
try poller.add(socket, .readable(7))          // oneshot by default

var events = Events()
try poller.wait(&events, timeout: .seconds(1)) // blocks this thread
for event in events where event.key == 7 {
    // `socket` is readable. Re-arm it for the next event:
    try poller.modify(socket, .readable(7))
}

try poller.delete(socket)                      // always before close(socket)
```

- `wait` appends to `events`; call `events.clear()` between waits.
- `notify()` wakes a thread blocked in `wait` from any other thread.
- Modes: `.oneshot` (default), `.level`, `.edge`, `.edgeOneshot`.
- Every method is safe to call from any thread, including while another thread waits.

## Platforms

| Platform | Backend | Notify | Sub-millisecond timeouts |
|---|---|---|---|
| Linux (Glibc) | epoll | eventfd, or a pipe where eventfd is unavailable | timerfd |
| macOS 15+ | kqueue | `EVFILT_USER` | `kevent` timespec |

Windows, illumos `port` and the `poll(2)` fallback are not ported. See `Tests/Vectors/EXCEPTIONS.md`.

The package has one small C target, `CPoll`, which only includes `<sys/epoll.h>`, `<sys/eventfd.h>` and `<sys/timerfd.h>` because the `Glibc` module doesn't export them. It contains no code.

## License

Apache 2.0 with LLVM exception. See [NOTICE](NOTICE) for the upstream crate's license.
