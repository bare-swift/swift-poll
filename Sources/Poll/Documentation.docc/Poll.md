# ``Poll``

Portable readiness notification over epoll and kqueue, translated from the Rust `polling` crate.

## Overview

`Poll` tells you when file descriptors are ready to read or write, without blocking on any one
of them. It is the lowest layer of the bare-swift I/O stack described in RFC-0047. It has no
knowledge of Swift concurrency: ``Poller/wait(_:timeout:)`` blocks the calling thread, and a
higher layer such as `swift-net` runs it on a dedicated thread.

```swift
import Poll

let poller = try Poller()
try poller.add(socket, .readable(1))

var events = Events()
while true {
    events.clear()
    try poller.wait(&events, timeout: nil)
    for event in events {
        // Handle event.key, then re-arm it (the default mode is oneshot).
        try poller.modify(socket, .readable(event.key))
    }
}
```

### Ownership

The poller does not own the file descriptors you register. Call ``Poller/delete(_:)`` before you
close a descriptor. Closing a registered descriptor first is a bug: on kqueue the registration
disappears silently, and on epoll it can outlive the number if the descriptor was duplicated.

### Modes

The default ``PollMode/oneshot`` mode reports one event and then disables the source until you
call ``Poller/modify(_:_:mode:)``. It is the most portable mode and the one that avoids stale
wakeups when several threads share a poller. ``PollMode/level``, ``PollMode/edge`` and
``PollMode/edgeOneshot`` are available on both backends.

## Topics

### Polling

- ``Poller``
- ``Events``

### Interest and readiness

- ``Event``
- ``PollMode``

### Errors

- ``PollError``
