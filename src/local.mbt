// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Lexically-scoped immutable context variable (OCaml `Eio` / Kotlin `CoroutineContext` style).
pub struct LocalKey[T] {
  priv default_val : T
  priv stack : Array[T]
}

///|
pub fn[T] LocalKey::new(default~ : T) -> LocalKey[T] {
  { default_val: default, stack: [], }
}

///|
pub fn[T] LocalKey::get(self : LocalKey[T]) -> T {
  match self.stack.last() {
    Some(v) => v
    None => self.default_val
  }
}

///|
/// Binds `value` for the dynamic extent of `body`, restoring the prior value
/// even if `body` raises.
pub fn[T, R] LocalKey::with_val(
  self : LocalKey[T],
  value : T,
  body : () -> R raise,
) -> R raise {
  self.stack.push(value)
  errdefer {
    let _ = self.stack.pop()
  }
  let out = body()
  let _ = self.stack.pop()
  out
}
