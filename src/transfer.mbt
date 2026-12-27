// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Zero-RC cross-thread / cross-process ownership transfer contract.
pub(open) trait Transfer {
  fn byte_len(Self) -> Int32
  fn encode_bytes(Self) -> Bytes
  fn decode_bytes(BytesView) -> Self raise SyncError
}

///|
/// Writes `val` into `dst` starting at `at`, returning bytes written.
pub fn[T : Transfer] encode_into(
  val : T,
  dst : @slice.MutByteSlice,
  at~ : Int32 = 0,
) -> Int32 raise SyncError {
  let encoded = val.encode_bytes()
  dst.copy_from(encoded[:], at~) catch {
    err => raise SyncError::IpcFault(Show::to_string(err))
  }
  encoded.length()
}

///|
/// Reads a `Transfer` value from a `@slice.MutByteSlice` window `[at, at + len)`.
pub fn[T : Transfer] decode_from(
  src : @slice.MutByteSlice,
  at~ : Int32 = 0,
  len~ : Int32,
) -> T raise SyncError {
  if len < 0 || at < 0 || at + len > src.length() {
    raise SyncError::InvalidArg("slice window out of bounds")
  }
  let arr : FixedArray[Byte] = FixedArray::make(len, b'\x00')
  for i in 0..<len {
    arr[i] = src.get(at + i) catch {
      err => raise SyncError::IpcFault(Show::to_string(err))
    }
  }
  let b = Bytes::from_array(arr[:])
  T::decode_bytes(b[:])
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
pub impl Transfer for Bytes with fn decode_bytes(view) {
  view.to_owned()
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
pub impl Transfer for Int32 with fn decode_bytes(view) {
  if view.length() < 4 {
    raise SyncError::InvalidArg("need 4 bytes for Int32")
  }
  let buf = @slice.MutByteSlice::alloc(4) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
  buf.copy_from(view[0:4], at=0) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
  buf.get_i32(0) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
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
pub impl Transfer for Int64 with fn decode_bytes(view) {
  if view.length() < 8 {
    raise SyncError::InvalidArg("need 8 bytes for Int64")
  }
  let buf = @slice.MutByteSlice::alloc(8) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
  buf.copy_from(view[0:8], at=0) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
  buf.get_i64(0) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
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
pub impl Transfer for Double with fn decode_bytes(view) {
  if view.length() < 8 {
    raise SyncError::InvalidArg("need 8 bytes for Double")
  }
  let buf = @slice.MutByteSlice::alloc(8) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
  buf.copy_from(view[0:8], at=0) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
  buf.get_f64(0) catch {
    e => raise SyncError::IpcFault(Show::to_string(e))
  }
}

///|
/// Single-owner move-only byte buffer (`take()` invalidates the source handle).
struct OwnedBytes {
  mut data : Bytes?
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
pub impl Transfer for OwnedBytes with fn decode_bytes(view) {
  OwnedBytes::new(view.to_owned())
}

///|
/// Immutable zero-copy published sample (`iceoryx2` model).
struct Sample[T] {
  value : T
}

///|
pub fn[T] Sample::read(self : Sample[T]) -> T {
  self.value
}

///|
/// Exclusive mutable loan handle: writing after `publish()` raises `SyncError::Closed`.
struct Loan[T] {
  mut value : T
  mut published : Bool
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
