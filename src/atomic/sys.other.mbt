// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Single-threaded / browser-worker fallback CPU count.
pub fn cpu_count() -> Int32 {
  1
}

///|
/// No-op spin hint on wasm/js targets.
pub fn spin_hint() -> Unit {
  ()
}

///|
fn native_wake_one(_key : UInt64) -> Unit {
  ()
}

///|
fn native_wake_all(_key : UInt64) -> Unit {
  ()
}

///|
fn native_fence(_ord : Int32) -> Unit {
  ()
}
