// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#borrow(name)
extern "c" fn c_shm_open(name : Bytes, size : Int32) -> Int64 = "moonsync_shm_open"

///|
extern "c" fn c_shm_close(handle : Int64) -> Unit = "moonsync_shm_close"

///|
#borrow(src)
extern "c" fn c_shm_write(
  handle : Int64,
  offset : Int32,
  src : Bytes,
  len : Int32,
) -> Int32 = "moonsync_shm_write"

///|
#borrow(dst)
extern "c" fn c_shm_read(
  handle : Int64,
  offset : Int32,
  dst : FixedArray[Byte],
  len : Int32,
) -> Int32 = "moonsync_shm_read"

///|
extern "c" fn c_pid() -> Int32 = "moonsync_pid"

///|
extern "c" fn c_pid_alive(pid : Int32) -> Int32 = "moonsync_pid_alive"

///|
fn c_string_bytes(s : String) -> Bytes {
  let arr : Array[Byte] = Array(capacity=s.length() + 1)
  for i in 0..<s.length() {
    let ch = s[i].to_int() & 0x7F
    arr.push(ch.to_byte())
  }
  arr.push(b'\x00')
  Bytes::from_array(arr[:])
}

///|
pub fn is_os_shm() -> Bool {
  true
}

///|
pub fn current_pid() -> Int32 {
  c_pid()
}

///|
pub fn is_pid_alive(pid : Int32) -> Bool {
  c_pid_alive(pid) != 0
}

///|
/// OS-backed shared memory mapping (`CreateFileMapping` / `shm_open` + `mmap`).
pub struct OsShmRegion {
  priv mut handle : Int64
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
  let h = c_shm_open(c_string_bytes(name), size_bytes)
  if h == 0L {
    raise @sync.SyncError::IpcFault("failed to open OS shared memory: " + name)
  }
  { handle: h, size_bytes, }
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
  if self.handle == 0L {
    raise @sync.SyncError::Closed
  }
  let raw = data.to_owned()
  let n = c_shm_write(self.handle, offset, raw, raw.length())
  if n < 0 {
    raise @sync.SyncError::IpcFault("shm write out of bounds")
  }
  n
}

///|
pub fn OsShmRegion::read_at(
  self : OsShmRegion,
  offset : Int32,
  len : Int32,
) -> Bytes raise @sync.SyncError {
  if self.handle == 0L {
    raise @sync.SyncError::Closed
  }
  if len < 0 {
    raise @sync.SyncError::InvalidArg("negative read length")
  }
  if len == 0 {
    return b""
  }
  let buf : FixedArray[Byte] = FixedArray::make(len, b'\x00')
  let n = c_shm_read(self.handle, offset, buf, len)
  if n < 0 {
    raise @sync.SyncError::IpcFault("shm read out of bounds")
  }
  Bytes::from_array(buf[:])
}

///|
pub fn OsShmRegion::close(self : OsShmRegion) -> Unit {
  if self.handle != 0L {
    c_shm_close(self.handle)
    self.handle = 0L
  }
}

///|
pub impl @sync.Closable for OsShmRegion with fn close_sync(self) {
  self.close()
}
