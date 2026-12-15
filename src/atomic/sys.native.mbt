// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
extern "c" fn c_cpu_count() -> Int32 = "moonsync_cpu_count"

///|
extern "c" fn c_spin_hint() -> Unit = "moonsync_spin_hint"

///|
extern "c" fn c_futex_wake_one(key : UInt64) -> Unit = "moonsync_futex_wake_one"

///|
extern "c" fn c_futex_wake_all(key : UInt64) -> Unit = "moonsync_futex_wake_all"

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
fn native_wake_one(key : UInt64) -> Unit {
  c_futex_wake_one(key)
}

///|
extern "c" fn c_fence(ord : Int32) -> Unit = "moonsync_fence"

///|
fn native_wake_all(key : UInt64) -> Unit {
  c_futex_wake_all(key)
}

///|
fn native_fence(ord : Int32) -> Unit {
  c_fence(ord)
}
