// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Zero-RC cross-thread / cross-process ownership transfer contract.
pub(open) trait Transfer {
  fn byte_len(Self) -> Int32
  fn encode_bytes(Self) -> Bytes
}

///|
pub impl Transfer for Bytes with fn byte_len(self) {
  self.length()
}

///|
pub impl Transfer for Bytes with fn encode_bytes(self) {
  self
}

///|
pub impl Transfer for Int32 with fn byte_len(_) {
  4
}

///|
pub impl Transfer for Int32 with fn encode_bytes(self) {
  let buf = @slice.MutByteSlice::alloc(4) catch { _ => abort("alloc") }
  buf.put_i32(0, self) catch {
    _ => abort("put_i32")
  }
  buf.to_bytes()
}

///|
pub impl Transfer for Int64 with fn byte_len(_) {
  8
}

///|
pub impl Transfer for Int64 with fn encode_bytes(self) {
  let buf = @slice.MutByteSlice::alloc(8) catch { _ => abort("alloc") }
  buf.put_i64(0, self) catch {
    _ => abort("put_i64")
  }
  buf.to_bytes()
}

///|
pub impl Transfer for Double with fn byte_len(_) {
  8
}

///|
pub impl Transfer for Double with fn encode_bytes(self) {
  let buf = @slice.MutByteSlice::alloc(8) catch { _ => abort("alloc") }
  buf.put_f64(0, self) catch {
    _ => abort("put_f64")
  }
  buf.to_bytes()
}

///|
/// Single-owner move-only byte buffer (`take()` invalidates the source handle).
pub struct OwnedBytes {
  priv mut data : Bytes?
}

///|
pub fn OwnedBytes::new(bytes : Bytes) -> OwnedBytes {
  { data: Some(bytes), }
}

///|
pub fn OwnedBytes::is_consumed(self : OwnedBytes) -> Bool {
  self.data is None
}

///|
pub fn OwnedBytes::take(self : OwnedBytes) -> Bytes raise SyncError {
  match self.data {
    Some(b) => {
      self.data = None
      b
    }
    None => raise SyncError::Closed
  }
}

///|
pub impl Transfer for OwnedBytes with fn byte_len(self) {
  match self.data {
    Some(b) => b.length()
    None => 0
  }
}

///|
pub impl Transfer for OwnedBytes with fn encode_bytes(self) {
  match self.data {
    Some(b) => b
    None => b""
  }
}

///|
/// Immutable zero-copy published sample (`iceoryx2` model).
pub struct Sample[T] {
  priv value : T
}

///|
pub fn[T] Sample::read(self : Sample[T]) -> T {
  self.value
}

///|
/// Exclusive mutable loan handle: writing after `publish()` raises `SyncError::Closed`.
pub struct Loan[T] {
  priv mut value : T
  priv mut published : Bool
}

///|
pub fn[T] Loan::new(init : T) -> Loan[T] {
  { value: init, published: false, }
}

///|
pub fn[T] Loan::write(self : Loan[T], next : T) -> Unit raise SyncError {
  if self.published {
    raise SyncError::Closed
  }
  self.value = next
}

///|
pub fn[T] Loan::is_published(self : Loan[T]) -> Bool {
  self.published
}

///|
pub fn[T] Loan::publish(self : Loan[T]) -> Sample[T] raise SyncError {
  if self.published {
    raise SyncError::Closed
  }
  self.published = true
  { value: self.value, }
}
