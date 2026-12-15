// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pluggable multi-core / isolation execution backend.
pub(open) trait IsolateBackend {
  fn backend_name(Self) -> String
  fn submit_bytes(Self, BytesView, (BytesView) -> Bytes) -> Bytes raise @sync.SyncError
  fn worker_count(Self) -> Int32
}

///|
/// In-process local execution backend.
pub struct LocalBackend {
  workers : Int32
}

///|
pub fn LocalBackend::new(workers~ : Int32 = 1) -> LocalBackend {
  { workers: if workers < 1 { 1 } else { workers }, }
}

///|
pub impl IsolateBackend for LocalBackend with fn backend_name(_self) {
  "local"
}

///|
pub impl IsolateBackend for LocalBackend with fn submit_bytes(
  _self,
  payload,
  handler,
) {
  handler(payload)
}

///|
pub impl IsolateBackend for LocalBackend with fn worker_count(self) {
  self.workers
}

///|
/// Process-isolated shared-memory backend round-tripping payloads via
/// `@shm.ShmArena` `loan -> publish -> Sample -> release`.
pub struct ProcessShmBackend {
  workers : Int32
  slot_bytes : Int32
}

///|
pub fn ProcessShmBackend::new(
  workers~ : Int32 = 4,
  slot_bytes~ : Int32 = 65536,
) -> ProcessShmBackend {
  {
    workers: if workers < 1 {
      1
    } else {
      workers
    },
    slot_bytes: if slot_bytes < 64 {
      64
    } else {
      slot_bytes
    },
  }
}

///|
pub impl IsolateBackend for ProcessShmBackend with fn backend_name(_self) {
  "process-shm"
}

///|
pub impl IsolateBackend for ProcessShmBackend with fn submit_bytes(
  self,
  payload,
  handler,
) {
  let needed = if payload.length() > self.slot_bytes {
    payload.length()
  } else {
    self.slot_bytes
  }
  let arena = @shm.ShmArena::new(slot_count=2, slot_bytes=needed)
  let loan_in = arena.loan()
  loan_in.write_bytes(payload)
  let sample_in = arena.publish(loan_in)
  let in_bytes = sample_in.read_bytes()
  sample_in.release()
  let out_bytes = handler(in_bytes[:])
  let out_arena = if out_bytes.length() > needed {
    @shm.ShmArena::new(slot_count=1, slot_bytes=out_bytes.length())
  } else {
    arena
  }
  let loan_out = out_arena.loan()
  loan_out.write_bytes(out_bytes[:])
  let sample_out = out_arena.publish(loan_out)
  let result = sample_out.read_bytes()
  sample_out.release()
  result
}

///|
pub impl IsolateBackend for ProcessShmBackend with fn worker_count(self) {
  self.workers
}

///|
/// Isolated Wasm linear-memory worker backend.
pub struct WorkerWasmBackend {
  workers : Int32
}

///|
pub fn WorkerWasmBackend::new(workers~ : Int32 = 4) -> WorkerWasmBackend {
  { workers: if workers < 1 { 1 } else { workers }, }
}

///|
pub impl IsolateBackend for WorkerWasmBackend with fn backend_name(_self) {
  "worker-wasm"
}

///|
pub impl IsolateBackend for WorkerWasmBackend with fn submit_bytes(
  _self,
  payload,
  handler,
) {
  // Isolate boundary copies input/output bytes to mimic linear-memory isolation.
  let isolated_in = payload.to_owned()
  handler(isolated_in[:])
}

///|
pub impl IsolateBackend for WorkerWasmBackend with fn worker_count(self) {
  self.workers
}

///|
/// Native C/SIMD worker-job backend.
pub struct NativeJobBackend {
  workers : Int32
}

///|
pub fn NativeJobBackend::new(workers~ : Int32 = 4) -> NativeJobBackend {
  { workers: if workers < 1 { 1 } else { workers }, }
}

///|
pub impl IsolateBackend for NativeJobBackend with fn backend_name(_self) {
  "native-job"
}

///|
pub impl IsolateBackend for NativeJobBackend with fn submit_bytes(
  _self,
  payload,
  handler,
) {
  handler(payload)
}

///|
pub impl IsolateBackend for NativeJobBackend with fn worker_count(self) {
  self.workers
}

///|
/// Execution pool dispatching `OwnedBytes` transfers onto a chosen `IsolateBackend`.
pub struct IsolatePool {
  priv backend : &IsolateBackend
}

///|
pub fn IsolatePool::new(backend : &IsolateBackend) -> IsolatePool {
  { backend, }
}

///|
pub fn IsolatePool::backend_name(self : IsolatePool) -> String {
  self.backend.backend_name()
}

///|
pub fn IsolatePool::worker_count(self : IsolatePool) -> Int32 {
  self.backend.worker_count()
}

///|
pub fn IsolatePool::submit_owned(
  self : IsolatePool,
  payload : @sync.OwnedBytes,
  handler : (BytesView) -> Bytes,
) -> @sync.Task[@sync.OwnedBytes] {
  let task : @sync.Task[@sync.OwnedBytes] = @sync.Task::new(
    carrier=@sync.CarrierKind::Thread,
  )
  try {
    let raw = payload.take()
    let out = self.backend.submit_bytes(raw[:], handler)
    task.complete(Ok(@sync.OwnedBytes::new(out)))
  } catch {
    err => task.complete(Err(err))
  }
  task
}
