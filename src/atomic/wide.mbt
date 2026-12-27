// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Atomic 64-bit signed integer.
struct AtomicInt64 {
  mut val : Int64
}

///|
pub fn AtomicInt64::new(init : Int64) -> AtomicInt64 {
  { val: init, }
}

///|
pub fn AtomicInt64::load(self : AtomicInt64, ord~ : Ordering = SeqCst) -> Int64 {
  let v = self.val
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  v
}

///|
pub fn AtomicInt64::store(
  self : AtomicInt64,
  v : Int64,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  self.val = v
  if ord == SeqCst {
    native_fence(4)
  }
}

///|
pub fn AtomicInt64::fetch_add(
  self : AtomicInt64,
  delta : Int64,
  ord~ : Ordering = SeqCst,
) -> Int64 {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  let old = self.val
  self.val = old + delta
  if code != 0 {
    native_fence(code)
  }
  old
}

///|
pub fn AtomicInt64::compare_exchange(
  self : AtomicInt64,
  expected : Int64,
  desired : Int64,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[Int64, Int64] {
  let code = ord_code(succ)
  if code != 0 {
    native_fence(code)
  }
  if self.val == expected {
    self.val = desired
    if code != 0 {
      native_fence(code)
    }
    Ok(expected)
  } else {
    let fcode = ord_code(fail)
    if fcode != 0 {
      native_fence(fcode)
    }
    Err(self.val)
  }
}

///|
/// Atomic 64-bit unsigned integer.
struct AtomicUInt64 {
  mut val : UInt64
}

///|
pub fn AtomicUInt64::new(init : UInt64) -> AtomicUInt64 {
  { val: init, }
}

///|
pub fn AtomicUInt64::load(
  self : AtomicUInt64,
  ord~ : Ordering = SeqCst,
) -> UInt64 {
  let v = self.val
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  v
}

///|
pub fn AtomicUInt64::store(
  self : AtomicUInt64,
  v : UInt64,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  self.val = v
  if ord == SeqCst {
    native_fence(4)
  }
}

///|
pub fn AtomicUInt64::fetch_add(
  self : AtomicUInt64,
  delta : UInt64,
  ord~ : Ordering = SeqCst,
) -> UInt64 {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  let old = self.val
  self.val = old + delta
  if code != 0 {
    native_fence(code)
  }
  old
}

///|
pub fn AtomicUInt64::compare_exchange(
  self : AtomicUInt64,
  expected : UInt64,
  desired : UInt64,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[UInt64, UInt64] {
  let code = ord_code(succ)
  if code != 0 {
    native_fence(code)
  }
  if self.val == expected {
    self.val = desired
    if code != 0 {
      native_fence(code)
    }
    Ok(expected)
  } else {
    let fcode = ord_code(fail)
    if fcode != 0 {
      native_fence(fcode)
    }
    Err(self.val)
  }
}
