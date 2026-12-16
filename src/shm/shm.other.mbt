// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
let shm_registry : Map[String, @slice.MutByteSlice] = Map([])

///|
pub fn is_os_shm() -> Bool {
  false
}

///|
pub fn current_pid() -> Int32 {
  1
}

///|
pub fn is_pid_alive(pid : Int32) -> Bool {
  pid == 1
}

///|
/// Shared in-memory region fallback for wasm/wasm-gc/js targets.
pub struct OsShmRegion {
  priv mut slice : @slice.MutByteSlice?
  priv size_bytes : Int32
}

///|
pub fn OsShmRegion::open(
  name : String,
  size_bytes : Int32,
) -> OsShmRegion raise @sync.SyncError {
  if size_bytes <= 0 {
    raise @sync.SyncError::InvalidArg("size_bytes must be positive")
  }
  let s = match shm_registry.get(name) {
    Some(existing) => existing
    None => {
      let created = @slice.MutByteSlice::alloc(size_bytes) catch {
        err => raise @sync.SyncError::IpcFault(Show::to_string(err))
      }
      shm_registry.set(name, created)
      created
    }
  }
  { slice: Some(s), size_bytes, }
}

///|
pub fn OsShmRegion::size(self : OsShmRegion) -> Int32 {
  self.size_bytes
}

///|
pub fn OsShmRegion::write_at(
  self : OsShmRegion,
  offset : Int32,
  data : BytesView,
) -> Int32 raise @sync.SyncError {
  match self.slice {
    None => raise @sync.SyncError::Closed
    Some(s) => {
      if offset < 0 || offset + data.length() > self.size_bytes {
        raise @sync.SyncError::IpcFault("shm write out of bounds")
      }
      s.copy_from(data, at=offset) catch {
        err => raise @sync.SyncError::IpcFault(Show::to_string(err))
      }
      data.length()
    }
  }
}

///|
pub fn OsShmRegion::read_at(
  self : OsShmRegion,
  offset : Int32,
  len : Int32,
) -> Bytes raise @sync.SyncError {
  match self.slice {
    None => raise @sync.SyncError::Closed
    Some(s) => {
      if len < 0 || offset < 0 || offset + len > self.size_bytes {
        raise @sync.SyncError::IpcFault("shm read out of bounds")
      }
      if len == 0 {
        return b""
      }
      let arr : FixedArray[Byte] = FixedArray::make(len, b'\x00')
      for i in 0..<len {
        arr[i] = s.get(offset + i) catch {
          err => raise @sync.SyncError::IpcFault(Show::to_string(err))
        }
      }
      Bytes::from_array(arr[:])
    }
  }
}

///|
pub fn OsShmRegion::close(self : OsShmRegion) -> Unit {
  self.slice = None
}

///|
pub impl @sync.Closable for OsShmRegion with fn close_sync(self) {
  self.close()
}
