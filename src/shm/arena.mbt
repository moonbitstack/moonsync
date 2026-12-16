// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pluggable IPC byte transport protocol.
pub(open) trait IpcTransport {
  fn name(Self) -> String
  fn send_bytes(Self, BytesView) -> Bool
  fn recv_bytes(Self) -> Bytes?
  fn close_transport(Self) -> Unit
}

///|
#derive(Eq)
priv enum SlotState {
  Free
  Loaned
  Published
}

///|
priv struct ArenaSlot {
  mut state : SlotState
  mut owner_pid : Int32
  ref_count : @atomic.AtomicInt
  mut payload_len : Int32
  data : @slice.MutByteSlice
}

///|
/// Brokerless `iceoryx2`-style zero-copy shared memory arena with `loan ->
/// publish -> Sample -> release` ownership handoff and crash-sentinel cleanup.
pub struct ShmArena {
  priv slots : Array[ArenaSlot]
  priv slot_bytes : Int32
  priv region : OsShmRegion?
}

///|
/// Exclusive mutable loan handle; invalidated once published.
pub struct ShmLoan {
  priv arena : ShmArena
  priv slot_idx : Int32
  priv mut consumed : Bool
}

///|
/// Immutable shared sample handle with reference-counted slot release.
pub struct ShmSample {
  priv arena : ShmArena
  priv slot_idx : Int32
  priv mut released : Bool
}

///|
pub fn ShmArena::new(
  slot_count~ : Int32,
  slot_bytes~ : Int32,
  backing_name? : String,
) -> ShmArena raise @sync.SyncError {
  let n = if slot_count < 1 { 1 } else { slot_count }
  let sz = if slot_bytes < 16 { 16 } else { slot_bytes }
  let region = match backing_name {
    Some(name) => Some(OsShmRegion::open(name, n * sz))
    None => None
  }
  let slots : Array[ArenaSlot] = Array(capacity=n)
  for _ in 0..<n {
    let data = @slice.MutByteSlice::alloc(sz) catch {
      err => raise @sync.SyncError::IpcFault(Show::to_string(err))
    }
    slots.push({
      state: Free,
      owner_pid: 0,
      ref_count: @atomic.AtomicInt::new(0),
      payload_len: 0,
      data,
    })
  }
  { slots, slot_bytes: sz, region, }
}

///|
pub fn ShmArena::slot_count(self : ShmArena) -> Int32 {
  self.slots.length()
}

///|
pub fn ShmArena::slot_bytes(self : ShmArena) -> Int32 {
  self.slot_bytes
}

///|
pub fn ShmArena::free_slots(self : ShmArena) -> Int32 {
  let mut free = 0
  for s in self.slots {
    if s.state == Free {
      free += 1
    }
  }
  free
}

///|
pub fn ShmArena::loan(
  self : ShmArena,
  owner_pid~ : Int32 = current_pid(),
) -> ShmLoan raise @sync.SyncError {
  for i in 0..<self.slots.length() {
    let s = self.slots[i]
    if s.state == Free {
      s.state = Loaned
      s.owner_pid = owner_pid
      s.payload_len = 0
      s.ref_count.store(0)
      return { arena: self, slot_idx: i, consumed: false, }
    }
  }
  raise @sync.SyncError::Full
}

///|
pub fn ShmLoan::slot_index(self : ShmLoan) -> Int32 {
  self.slot_idx
}

///|
pub fn ShmLoan::is_consumed(self : ShmLoan) -> Bool {
  self.consumed
}

///|
pub fn ShmLoan::write_bytes(
  self : ShmLoan,
  data : BytesView,
) -> Unit raise @sync.SyncError {
  if self.consumed {
    raise @sync.SyncError::InvalidArg("loan already published")
  }
  let s = self.arena.slots[self.slot_idx]
  if data.length() > self.arena.slot_bytes {
    raise @sync.SyncError::InvalidArg("payload exceeds slot_bytes")
  }
  s.data.copy_from(data, at=0) catch {
    err => raise @sync.SyncError::IpcFault(Show::to_string(err))
  }
  s.payload_len = data.length()
  match self.arena.region {
    Some(reg) => {
      let _ = reg.write_at(self.slot_idx * self.arena.slot_bytes, data)
    }
    None => ()
  }
}

///|
pub fn ShmArena::publish(
  self : ShmArena,
  loan : ShmLoan,
) -> ShmSample raise @sync.SyncError {
  if loan.consumed {
    raise @sync.SyncError::InvalidArg("loan already published")
  }
  if loan.slot_idx < 0 || loan.slot_idx >= self.slots.length() {
    raise @sync.SyncError::IpcFault("invalid slot index")
  }
  loan.consumed = true
  let s = self.slots[loan.slot_idx]
  s.state = Published
  s.ref_count.store(1)
  { arena: self, slot_idx: loan.slot_idx, released: false, }
}

///|
pub fn ShmSample::read_bytes(self : ShmSample) -> Bytes raise @sync.SyncError {
  if self.released {
    raise @sync.SyncError::Closed
  }
  let s = self.arena.slots[self.slot_idx]
  let len = s.payload_len
  if len <= 0 {
    return b""
  }
  match self.arena.region {
    Some(reg) => reg.read_at(self.slot_idx * self.arena.slot_bytes, len)
    None => {
      let arr : FixedArray[Byte] = FixedArray::make(len, b'\x00')
      for i in 0..<len {
        arr[i] = s.data.get(i) catch {
          err => raise @sync.SyncError::IpcFault(Show::to_string(err))
        }
      }
      Bytes::from_array(arr[:])
    }
  }
}

///|
pub fn ShmSample::clone_ref(self : ShmSample) -> ShmSample {
  if self.released {
    return { arena: self.arena, slot_idx: self.slot_idx, released: true, }
  }
  let s = self.arena.slots[self.slot_idx]
  let _ = s.ref_count.fetch_add(1)
  { arena: self.arena, slot_idx: self.slot_idx, released: false, }
}

///|
pub fn ShmSample::release(self : ShmSample) -> Unit {
  if self.released {
    return ()
  }
  self.released = true
  let s = self.arena.slots[self.slot_idx]
  let prev = s.ref_count.fetch_sub(1)
  if prev <= 1 {
    s.state = Free
    s.owner_pid = 0
    s.payload_len = 0
    s.ref_count.store(0)
  }
}

///|
/// Reclaims any `Loaned` slots owned by dead PIDs (crash-sentinel recovery).
pub fn ShmArena::reclaim_dead_owners(
  self : ShmArena,
  is_alive~ : (Int32) -> Bool = is_pid_alive,
) -> Int32 {
  let mut reclaimed = 0
  for s in self.slots {
    if s.state == Loaned && !is_alive(s.owner_pid) {
      s.state = Free
      s.owner_pid = 0
      s.payload_len = 0
      s.ref_count.store(0)
      reclaimed += 1
    }
  }
  reclaimed
}

///|
pub fn ShmArena::close(self : ShmArena) -> Unit {
  match self.region {
    Some(reg) => reg.close()
    None => ()
  }
}

///|
pub impl @sync.Closable for ShmArena with fn close_sync(self) {
  self.close()
}

///|
pub impl @sync.Closable for ShmSample with fn close_sync(self) {
  self.release()
}
