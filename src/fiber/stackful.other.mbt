// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Non-native target stub for `StackfulFiber` (run-to-completion fallback).
pub struct StackfulFiber {
  priv body : () -> Unit
  priv mut done : Bool
}

///|
pub fn is_native_stackful() -> Bool {
  false
}

///|
pub fn StackfulFiber::spawn(
  body : () -> Unit,
  stack_bytes~ : Int32 = 65536,
) -> StackfulFiber {
  let _ = stack_bytes
  { body, done: false, }
}

///|
pub fn StackfulFiber::resume_(self : StackfulFiber) -> Bool {
  if !self.done {
    (self.body)()
    self.done = true
  }
  false
}

///|
pub fn StackfulFiber::yield_now() -> Unit {
  ()
}

///|
pub fn StackfulFiber::transfer_to(target : StackfulFiber) -> Unit {
  let _ = target.resume_()
}

///|
pub fn StackfulFiber::is_done(self : StackfulFiber) -> Bool {
  self.done
}

///|
pub fn StackfulFiber::destroy(self : StackfulFiber) -> Unit {
  self.done = true
}
