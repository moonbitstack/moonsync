// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
extern "c" fn c_cpu_count() -> Int32 = "moonsync_cpu_count"

///|
extern "c" fn c_spin_hint() -> Unit = "moonsync_spin_hint"

///|
extern "c" fn c_futex_slot_store(key : UInt64, val : Int32) -> Unit = "moonsync_futex_slot_store"

///|
extern "c" fn c_futex_wait_key(
  key : UInt64,
  expected : Int32,
  timeout_ms : Int64,
) -> Int32 = "moonsync_futex_wait_key"

///|
extern "c" fn c_futex_wake_one(key : UInt64) -> Unit = "moonsync_futex_wake_one"

///|
extern "c" fn c_futex_wake_all(key : UInt64) -> Unit = "moonsync_futex_wake_all"

///|
extern "c" fn c_fence(ord : Int32) -> Unit = "moonsync_fence"

///|
/// Number of online logical CPUs detected from the host OS.
pub fn cpu_count() -> Int32 {
  c_cpu_count()
}

///|
/// Architecture-specific CPU pause/yield hint for spin loops.
pub fn spin_hint() -> Unit {
  c_spin_hint()
}

///|
fn native_slot_store(key : UInt64, val : Int32) -> Unit {
  c_futex_slot_store(key, val)
}

///|
fn native_futex_wait(
  key : UInt64,
  expected : Int32,
  timeout_ms : Int64,
) -> Int32 {
  c_futex_wait_key(key, expected, timeout_ms)
}

///|
fn native_wake_one(key : UInt64) -> Unit {
  c_futex_wake_one(key)
}

///|
fn native_wake_all(key : UInt64) -> Unit {
  c_futex_wake_all(key)
}

///|
fn native_fence(ord : Int32) -> Unit {
  c_fence(ord)
}
