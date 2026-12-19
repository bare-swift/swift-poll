# Changelog

All notable changes to this package are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the package uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-19

### Added

- `Poller`: `add`, `modify`, `delete`, `wait(_:timeout:)`, `wait(_:deadline:)` and `notify()`, ported from `polling` 3.11.0.
- epoll backend (Linux) with an eventfd notifier, a pipe fallback, and timerfd for sub-millisecond timeouts.
- kqueue backend (macOS) with an `EVFILT_USER` notifier.
- `Event`, `Events` and `PollMode` (oneshot, level, edge, edge-oneshot).
- `PollError`, a non-frozen error enum.
