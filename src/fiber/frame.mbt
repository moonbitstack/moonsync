// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async fn[T] fiber_suspend(cb : ((T) -> Unit) -> Unit) -> T noraise + nocancel = "%async.suspend"

///|
fn fiber_run(f : async () -> Unit noraise + nocancel) = "%async.run"

///|
async fn[X] fiber_capture_cancel(
  f : async () -> X noraise,
  handler~ : async () -> X noraise + nocancel,
) -> X noraise + nocancel = "%async.capture_cancellation"

///|
/// Custom stack allocator protocol for stackful fibers.
pub(open) trait StackAllocator {
  fn alloc_stack(Self, Int32) -> Int64
  fn free_stack(Self, Int64, Int32) -> Unit
  fn page_size(Self) -> Int32
}

///|
/// Default 4 KiB-aligned stack allocator descriptor.
pub struct DefaultStackAllocator {
  page_bytes : Int32
}

///|
pub fn DefaultStackAllocator::new(
  page_bytes~ : Int32 = 4096,
) -> DefaultStackAllocator {
  { page_bytes: if page_bytes < 4096 { 4096 } else { page_bytes }, }
}

///|
pub impl StackAllocator for DefaultStackAllocator with fn alloc_stack(
  _self,
  size_bytes,
) {
  let _ = size_bytes
  0L
}

///|
pub impl StackAllocator for DefaultStackAllocator with fn free_stack(
  _self,
  ptr,
  size_bytes,
) {
  let _ = ptr
  let _ = size_bytes
}

///|
pub impl StackAllocator for DefaultStackAllocator with fn page_size(self) {
  self.page_bytes
}

///|
/// Yield handle for 4-target asymmetric cooperative fibers (`CoroFiber`).
pub struct FiberYielder[T] {
  priv mut resume_cb : ((Unit) -> Unit)?
  priv mut next_val : T?
  priv mut finished : Bool
}

///|
pub async fn[T] FiberYielder::yield_(
  self : FiberYielder[T],
  value : T,
) -> Unit noraise + nocancel {
  self.next_val = Some(value)
  fiber_suspend(fn(resume_fn) { self.resume_cb = Some(resume_fn) })
}

///|
/// 4-target stackless cooperative fiber (`CoroFiber`) supporting asymmetric
/// `resume`/`yield_`.
pub struct CoroFiber[T] {
  priv state : FiberYielder[T]
  priv body : async (FiberYielder[T]) -> Unit
  priv mut started : Bool
}

///|
pub fn[T] CoroFiber::new(
  body : async (FiberYielder[T]) -> Unit,
) -> CoroFiber[T] {
  {
    state: { resume_cb: None, next_val: None, finished: false, },
    body,
    started: false,
  }
}

///|
pub fn[T] CoroFiber::is_done(self : CoroFiber[T]) -> Bool {
  self.state.finished
}

///|
pub fn[T] CoroFiber::resume_(self : CoroFiber[T]) -> T? {
  if self.state.finished {
    return None
  }
  if !self.started {
    self.started = true
    let body = self.body
    let state = self.state
    fiber_run(async fn() noraise + nocancel {
      fiber_capture_cancel(
        async fn() noraise { body(state) catch { _ => () } },
        handler=fn() { () },
      )
      state.finished = true
      state.resume_cb = None
    })
  } else {
    match self.state.resume_cb {
      Some(cb) => {
        self.state.resume_cb = None
        cb(())
      }
      None => {
        self.state.finished = true
        return None
      }
    }
  }
  let v = self.state.next_val
  self.state.next_val = None
  v
}

///|
/// Symmetric coroutine transfer group (`FiberGroup`), allowing arbitrary
/// `transfer_to(target_id)` handoffs across all 4 targets.
priv struct SymEntry {
  body : async (SymCtx) -> Unit
  mut started : Bool
  mut done : Bool
  mut resume_cb : ((Unit) -> Unit)?
}

///|
pub struct FiberGroup {
  priv entries : Map[String, SymEntry]
  priv mut current_id : String?
  priv mut next_target : String?
}

///|
pub struct SymCtx {
  priv group : FiberGroup
}

///|
pub fn FiberGroup::new() -> FiberGroup {
  { entries: Map([]), current_id: None, next_target: None, }
}

///|
pub fn FiberGroup::spawn(
  self : FiberGroup,
  id : String,
  body : async (SymCtx) -> Unit,
) -> Unit {
  self.entries.set(id, { body, started: false, done: false, resume_cb: None, })
}

///|
pub async fn SymCtx::transfer_to(
  self : SymCtx,
  target_id : String,
) -> Unit noraise + nocancel {
  self.group.next_target = Some(target_id)
  let cur_id = self.group.current_id
  fiber_suspend(fn(resume_fn) {
    match cur_id {
      Some(id) =>
        match self.group.entries.get(id) {
          Some(e) => e.resume_cb = Some(resume_fn)
          None => ()
        }
      None => ()
    }
  })
}

///|
/// Runs symmetric coroutine trampoline starting at `start_id` until a
/// coroutine finishes without transferring.
pub fn FiberGroup::run(self : FiberGroup, start_id : String) -> Unit {
  let mut current : String? = Some(start_id)
  while true {
    match current {
      None => break
      Some(id) => {
        current = None
        self.current_id = Some(id)
        self.next_target = None
        match self.entries.get(id) {
          None => break
          Some(entry) => {
            if entry.done {
              break
            }
            if !entry.started {
              entry.started = true
              let ctx : SymCtx = { group: self, }
              fiber_run(async fn() noraise + nocancel {
                fiber_capture_cancel(
                  async fn() noraise { (entry.body)(ctx) catch { _ => () } },
                  handler=fn() { () },
                )
                entry.done = true
                entry.resume_cb = None
              })
            } else {
              match entry.resume_cb {
                Some(cb) => {
                  entry.resume_cb = None
                  cb(())
                }
                None => entry.done = true
              }
            }
            current = self.next_target
          }
        }
      }
    }
  }
}

///|
/// Frame-engine signal (`Godot` / `Unity` style) with persistent and one-shot
/// listeners.
pub struct Signal[T] {
  priv listeners : Array[(Bool, (T) -> Unit)]
}

///|
pub fn[T] Signal::new() -> Signal[T] {
  { listeners: [], }
}

///|
pub fn[T] Signal::listener_count(self : Signal[T]) -> Int32 {
  self.listeners.length()
}

///|
pub fn[T] Signal::connect(self : Signal[T], cb : (T) -> Unit) -> Unit {
  self.listeners.push((false, cb))
}

///|
pub fn[T] Signal::connect_once(self : Signal[T], cb : (T) -> Unit) -> Unit {
  self.listeners.push((true, cb))
}

///|
pub fn[T] Signal::clear(self : Signal[T]) -> Unit {
  self.listeners.clear()
}

///|
pub fn[T] Signal::emit(self : Signal[T], value : T) -> Unit {
  let snapshot : Array[(Bool, (T) -> Unit)] = []
  let kept : Array[(Bool, (T) -> Unit)] = []
  for pair in self.listeners {
    snapshot.push(pair)
    if !pair.0 {
      kept.push(pair)
    }
  }
  self.listeners.clear()
  for k in kept {
    self.listeners.push(k)
  }
  for pair in snapshot {
    (pair.1)(value)
  }
}

///|
/// Game/UI frame scheduler supporting frame-count waits and time waits.
pub struct FrameScheduler {
  driver : @rt.FrameDriver
  priv frame_waits : Array[(Int64, () -> Unit)]
  priv mut frame_no : Int64
}

///|
pub fn FrameScheduler::new() -> FrameScheduler {
  { driver: @rt.FrameDriver::new(), frame_waits: [], frame_no: 0L, }
}

///|
pub fn FrameScheduler::frame(self : FrameScheduler) -> Int64 {
  self.frame_no
}

///|
pub fn FrameScheduler::spawn(self : FrameScheduler, job : () -> Unit) -> Unit {
  self.driver.rt.spawn(job)
}

///|
pub fn FrameScheduler::wait_frames(
  self : FrameScheduler,
  frames : Int32,
  cb : () -> Unit,
) -> Unit {
  let n = if frames < 1 { 1L } else { frames.to_int64() }
  self.frame_waits.push((self.frame_no + n, cb))
}

///|
pub fn FrameScheduler::wait_seconds(
  self : FrameScheduler,
  seconds : Double,
  cb : () -> Unit,
) -> Unit {
  let ns = (seconds * 1_000_000_000.0).to_int64()
  let _ = self.driver.timers.schedule_after(ns, cb)
}

///|
pub fn FrameScheduler::step_frame(
  self : FrameScheduler,
  dt_ns : Int64,
) -> Int32 {
  self.frame_no += 1L
  let due : Array[() -> Unit] = []
  let kept : Array[(Int64, () -> Unit)] = []
  for w in self.frame_waits {
    if w.0 <= self.frame_no {
      due.push(w.1)
    } else {
      kept.push(w)
    }
  }
  self.frame_waits.clear()
  for k in kept {
    self.frame_waits.push(k)
  }
  for cb in due {
    cb()
  }
  due.length() + self.driver.step_frame(dt_ns)
}

///|
pub fn FrameScheduler::active_count(self : FrameScheduler) -> Int32 {
  self.frame_waits.length() +
  self.driver.timers.pending_count() +
  self.driver.rt.pending_count()
}

///|
/// Ensures `@sync.Clock` import is exercised on non-native and native targets.
pub fn FrameScheduler::now_ns(self : FrameScheduler) -> Int64 {
  @sync.Driver::now_ns(self.driver)
}
