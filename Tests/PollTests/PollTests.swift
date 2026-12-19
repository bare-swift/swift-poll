// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import Testing

/// Every suite nests under this one so the tests run one at a time. Many of them block
/// an OS thread in `wait` or measure timeouts, which parallel runs would disturb.
@Suite(.serialized) enum PollTests {}
