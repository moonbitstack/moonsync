// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Zero-copy framing byte pipe inspired by `.NET System.IO.Pipelines`.
priv struct PipeState {
  buf : @slice.MutByteSlice
  mut read_pos : Int32
  mut write_pos : Int32
  mut examined_pos : Int32
  mut closed : Bool
}

///|
pub struct PipeWriter {
  priv state : PipeState
}

///|
pub struct PipeReader {
  priv state : PipeState
}

///|
pub fn byte_pipe(
  capacity~ : Int32 = 4096,
) -> (PipeWriter, PipeReader) raise @sync.SyncError {
  let cap = if capacity < 16 { 16 } else { capacity }
  let buf = @slice.MutByteSlice::alloc(cap) catch {
    err => raise @sync.SyncError::IpcFault(Show::to_string(err))
  }
  let state : PipeState = {
    buf,
    read_pos: 0,
    write_pos: 0,
    examined_pos: 0,
    closed: false,
  }
  ({ state, }, { state, })
}

///|
pub fn PipeWriter::write_bytes(
  self : PipeWriter,
  data : BytesView,
) -> Int32 raise @sync.SyncError {
  if self.state.closed {
    raise @sync.SyncError::Closed
  }
  let avail = self.state.buf.length() - self.state.write_pos
  if data.length() > avail {
    // Compact unread bytes to front if possible.
    let unread = self.state.write_pos - self.state.read_pos
    if self.state.read_pos > 0 {
      for i in 0..<unread {
        let b = self.state.buf.get(self.state.read_pos + i) catch {
          _ => b'\x00'
        }
        self.state.buf.copy_from(Bytes::from_array([b][:])[:], at=i) catch {
          _ => ()
        }
      }
      self.state.examined_pos -= self.state.read_pos
      if self.state.examined_pos < 0 {
        self.state.examined_pos = 0
      }
      self.state.read_pos = 0
      self.state.write_pos = unread
    }
  }
  let free = self.state.buf.length() - self.state.write_pos
  let to_write = if data.length() < free { data.length() } else { free }
  if to_write == 0 && data.length() > 0 {
    raise @sync.SyncError::Full
  }
  self.state.buf.copy_from(data[0:to_write], at=self.state.write_pos) catch {
    err => raise @sync.SyncError::IpcFault(Show::to_string(err))
  }
  self.state.write_pos += to_write
  to_write
}

///|
pub fn PipeWriter::close(self : PipeWriter) -> Unit {
  self.state.closed = true
}

///|
pub impl @sync.Closable for PipeWriter with fn close_sync(self) {
  self.close()
}

///|
pub fn PipeReader::buffered_len(self : PipeReader) -> Int32 {
  self.state.write_pos - self.state.read_pos
}

///|
pub fn PipeReader::examined_len(self : PipeReader) -> Int32 {
  self.state.examined_pos - self.state.read_pos
}

///|
pub fn PipeReader::is_closed(self : PipeReader) -> Bool {
  self.state.closed
}

///|
pub fn PipeReader::read_bytes(self : PipeReader) -> Bytes raise @sync.SyncError {
  let n = self.buffered_len()
  if n <= 0 {
    return b""
  }
  let arr : FixedArray[Byte] = FixedArray::make(n, b'\x00')
  for i in 0..<n {
    arr[i] = self.state.buf.get(self.state.read_pos + i) catch {
      err => raise @sync.SyncError::IpcFault(Show::to_string(err))
    }
  }
  Bytes::from_array(arr[:])
}

///|
/// Advances `read_pos` by `consumed` and `examined_pos` by `examined`
/// (relative to current `read_pos`).
pub fn PipeReader::advance_to(
  self : PipeReader,
  consumed~ : Int32,
  examined~ : Int32,
) -> Unit {
  let unread = self.buffered_len()
  let c = if consumed < 0 {
    0
  } else if consumed > unread {
    unread
  } else {
    consumed
  }
  let e = if examined < c {
    c
  } else if examined > unread {
    unread
  } else {
    examined
  }
  self.state.examined_pos = self.state.read_pos + e
  self.state.read_pos += c
}
