// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Auto-negotiated IPC transport (`"shm"` on native OS targets, `"memory-ring"`
/// fallback on wasm/js targets), adapting `ShmRing` and `@chan.Mpmc`.
pub struct AutoIpc {
  priv kind : String
  priv ring : ShmRing
  priv fallback : @chan.Mpmc[Bytes]
  priv use_shm : Bool
}

///|
pub fn AutoIpc::new(
  capacity~ : Int32 = 32,
  slot_bytes~ : Int32 = 4096,
) -> AutoIpc raise @sync.SyncError {
  let native_shm = is_os_shm()
  {
    kind: if native_shm {
      "shm"
    } else {
      "memory-ring"
    },
    ring: ShmRing::new(capacity~, slot_bytes~),
    fallback: @chan.Mpmc::new(capacity~),
    use_shm: native_shm,
  }
}

///|
pub impl IpcTransport for AutoIpc with fn name(self) {
  self.kind
}

///|
pub impl IpcTransport for AutoIpc with fn send_bytes(self, data) {
  if self.use_shm {
    self.ring.try_push(data)
  } else {
    self.fallback.try_send(data.to_owned())
  }
}

///|
pub impl IpcTransport for AutoIpc with fn recv_bytes(self) {
  if self.use_shm {
    self.ring.try_pop()
  } else {
    self.fallback.try_recv()
  }
}

///|
pub impl IpcTransport for AutoIpc with fn close_transport(self) {
  self.ring.close()
  self.fallback.close()
}

///|
pub fn AutoIpc::as_sink(self : AutoIpc) -> @sync.Sink[Bytes] {
  if self.use_shm {
    self.ring.as_sink()
  } else {
    self.fallback.as_sink()
  }
}

///|
pub fn AutoIpc::as_source(self : AutoIpc) -> @sync.Source[Bytes] {
  if self.use_shm {
    self.ring.as_source()
  } else {
    self.fallback.as_source()
  }
}
