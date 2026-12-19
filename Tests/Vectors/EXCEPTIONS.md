# Test-parity exceptions

Per [RFC-0002](https://github.com/bare-swift/bare-swift/blob/main/rfcs/0002-test-parity-policy.md), this file records how the tests differ from upstream.

## Source: `polling` 3.11.0 (smol-rs/polling)

Ported, one Swift suite per file: `notify.rs`, `timeout.rs`, `precision.rs`, `io.rs`, `many_connections.rs`, `concurrent_modification.rs`, `other_modes.rs` and `multiple_pollers.rs`. Every `#[test]` in those files is ported, with the same assertions.

Not ported:
- **`windows_post.rs` and `windows_waitable.rs`.** They test the IOCP backend, which is out of scope for 0.1 (RFC-0047).
- **The `poll(2)` and illumos `port` backends.** Upstream runs its suite against them with `cfg(polling_test_poll_backend)` and on Solaris. This package only has epoll and kqueue.
- **`os::kqueue` and `os::iocp` extension APIs** (process, signal and timer filters; `PollerKqueueExt`). They have no tests in `tests/` and aren't part of 0.1.
- **Doc tests in `src/lib.rs`.** They're covered by the README and DocC examples.

Other differences:
- Upstream's `add` takes an `AsRawSource` and is `unsafe`. Here it takes a raw `Int32`, and the rule that a descriptor must be deleted before it is closed is a documented precondition.
- Upstream's `tcp_pair` uses `std::net`. Here `Tests/PollTests/Support.swift` builds the same blocking loopback pair from raw socket calls, and `TestThread` (pthreads) replaces `easy_parallel`.
- `insert_twice` checks `io::ErrorKind::AlreadyExists`. Here it checks `PollError.alreadyRegistered(fd:)`. On epoll this is `EEXIST`, and on kqueue it comes from the registered-source set, as upstream does.
- The `polling_test_epoll_pipe` cfg, which forces the pipe notifier, is an internal `Poller(forcePipeNotifier:)` initializer used by an added test.
- All suites run serially, because several tests block a thread or measure timeouts.

## Added tests

`AddedTests.swift`:
- `reservedKeyIsRejected`: `add` and `modify` with `Poller.reservedKey` throw.
- `unregisteredDescriptor`: `modify` and `delete` on an unknown descriptor throw `notRegistered`.
- `fullEventsList`: a full `Events` list receives nothing more.
- `writableAndLargeKeys`: writable interest, with a key near `Int.max`.
- `pipeNotifier` (Linux): the pipe fallback notifier wakes `wait`.
