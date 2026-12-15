// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Intrusive-freelist slab allocator returning dense integer slot handles.
pub struct Slab[T] {
  priv items : Array[T?]
  priv free_head : Array[Int32]
  priv mut count : Int32
}

///|
pub fn[T] Slab::new(capacity~ : Int32 = 64) -> Slab[T] {
  { items: Array(capacity~), free_head: [], count: 0, }
}

///|
pub fn[T] Slab::len(self : Slab[T]) -> Int32 {
  self.count
}

///|
pub fn[T] Slab::alloc(self : Slab[T], value : T) -> Int32 {
  self.count += 1
  match self.free_head.pop() {
    Some(idx) => {
      self.items[idx] = Some(value)
      idx
    }
    None => {
      let idx = self.items.length()
      self.items.push(Some(value))
      idx
    }
  }
}

///|
pub fn[T] Slab::get(self : Slab[T], idx : Int32) -> T? {
  if idx < 0 || idx >= self.items.length() {
    None
  } else {
    self.items[idx]
  }
}

///|
pub fn[T] Slab::free(self : Slab[T], idx : Int32) -> T? {
  if idx < 0 || idx >= self.items.length() {
    return None
  }
  let old = self.items[idx]
  if old is Some(_) {
    self.items[idx] = None
    self.free_head.push(idx)
    self.count -= 1
  }
  old
}

///|
/// Cooperative single-shard scheduler with Go-style `runnext` 1-slot LIFO fast
/// path, 61-step anti-starvation fairness, and Tokio-style coop budget.
pub struct Runtime {
  priv mut runnext : (() -> Unit)?
  priv queue : Array[() -> Unit]
  priv mut head : Int32
  priv mut ticks : Int64
  priv coop_budget : Int32
  priv mut completed : Int64
  priv mut hook : &@sync.TraceHook?
  priv mut next_task_id : Int32
}

///|
pub fn Runtime::new(coop_budget~ : Int32 = 128) -> Runtime {
  {
    runnext: None,
    queue: [],
    head: 0,
    ticks: 0L,
    coop_budget,
    completed: 0L,
    hook: None,
    next_task_id: 1,
  }
}

///|
pub fn Runtime::set_trace_hook(self : Runtime, hook : &@sync.TraceHook) -> Unit {
  self.hook = Some(hook)
}

///|
pub fn Runtime::pending_count(self : Runtime) -> Int32 {
  let q_len = self.queue.length() - self.head
  let rn = match self.runnext {
    Some(_) => 1
    None => 0
  }
  q_len + rn
}

///|
pub fn Runtime::completed_count(self : Runtime) -> Int64 {
  self.completed
}

///|
pub fn Runtime::spawn(self : Runtime, job : () -> Unit) -> Unit {
  let tid = self.next_task_id
  self.next_task_id += 1
  match self.hook {
    Some(h) => h.on_spawn(tid)
    None => ()
  }
  match self.runnext {
    None => self.runnext = Some(job)
    Some(prev) => {
      self.queue.push(prev)
      self.runnext = Some(job)
    }
  }
}

///|
pub fn Runtime::spawn_fifo(self : Runtime, job : () -> Unit) -> Unit {
  let tid = self.next_task_id
  self.next_task_id += 1
  match self.hook {
    Some(h) => h.on_spawn(tid)
    None => ()
  }
  self.queue.push(job)
}

///|
fn Runtime::pop_next(self : Runtime) -> (() -> Unit)? {
  self.ticks += 1L
  // Go 61-step fairness rule: periodically pull from FIFO before `runnext`.
  if self.ticks % 61L == 0L && self.head < self.queue.length() {
    let job = self.queue[self.head]
    self.head += 1
    if self.head > 256 && self.head * 2 >= self.queue.length() {
      self.compact()
    }
    return Some(job)
  }
  match self.runnext {
    Some(job) => {
      self.runnext = None
      Some(job)
    }
    None =>
      if self.head < self.queue.length() {
        let job = self.queue[self.head]
        self.head += 1
        if self.head > 256 && self.head * 2 >= self.queue.length() {
          self.compact()
        }
        Some(job)
      } else {
        None
      }
  }
}

///|
fn Runtime::compact(self : Runtime) -> Unit {
  let remaining : Array[() -> Unit] = Array(
    capacity=self.queue.length() - self.head,
  )
  for i in self.head..<self.queue.length() {
    remaining.push(self.queue[i])
  }
  self.queue.clear()
  for j in remaining {
    self.queue.push(j)
  }
  self.head = 0
}

///|
/// Runs up to `coop_budget` tasks in one scheduler tick, returning executed count.
pub fn Runtime::tick(self : Runtime) -> Int32 {
  let mut ran = 0
  while ran < self.coop_budget {
    match self.pop_next() {
      Some(job) => {
        job()
        self.completed += 1L
        ran += 1
      }
      None => break
    }
  }
  if self.head >= self.queue.length() && self.queue.length() > 0 {
    self.queue.clear()
    self.head = 0
  }
  ran
}

///|
/// Drains all ready tasks until the queue and `runnext` are empty.
pub fn Runtime::run_until_idle(self : Runtime) -> Int64 {
  let mut total = 0L
  while self.pending_count() > 0 {
    total += self.tick().to_int64()
  }
  total
}

///|
pub impl @sync.Executor for Runtime with fn submit(self, job) {
  self.spawn(job)
}

///|
pub impl @sync.Executor for Runtime with fn concurrency(_self) {
  @atomic.cpu_count()
}
