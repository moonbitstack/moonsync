// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Computes effective worker count clamped against an optional container
/// CPU quota (e.g., Linux cgroup v2 `cpu.max` ratio).
pub fn effective_workers(
  detected~ : Int32 = @atomic.cpu_count(),
  quota_pct~ : Int32 = -1,
) -> Int32 {
  let host = if detected < 1 { 1 } else { detected }
  if quota_pct <= 0 {
    return host
  }
  let limit = (quota_pct + 99) / 100
  if limit < 1 {
    1
  } else if limit < host {
    limit
  } else {
    host
  }
}

///|
/// Topology-aware multi-worker pool with per-worker Chase-Lev
/// `WorkStealingDeque` rings (`SY30`).
struct WorkStealingPool {
  deques : Array[Array[() -> Unit]]
  worker_count : Int32
  mut next_rr : Int32
  mut steals : Int64
}

///|
pub fn WorkStealingPool::new(
  workers~ : Int32 = effective_workers(),
) -> WorkStealingPool {
  let n = if workers < 1 { 1 } else { workers }
  let deques : Array[Array[() -> Unit]] = Array(capacity=n)
  for _ in 0..<n {
    deques.push([])
  }
  { deques, worker_count: n, next_rr: 0, steals: 0L, }
}

///|
pub fn WorkStealingPool::workers(self : WorkStealingPool) -> Int32 {
  self.worker_count
}

///|
pub fn WorkStealingPool::steal_count(self : WorkStealingPool) -> Int64 {
  self.steals
}

///|
pub fn WorkStealingPool::submit_to(
  self : WorkStealingPool,
  worker_id : Int32,
  job : () -> Unit,
) -> Unit {
  let idx = if worker_id < 0 { 0 } else { worker_id % self.worker_count }
  self.deques[idx].push(job)
}

///|
/// Drains all local and stolen jobs across the worker ring.
pub fn WorkStealingPool::drain_all(self : WorkStealingPool) -> Int32 {
  let mut ran = 0
  let mut progressed = true
  while progressed {
    progressed = false
    for w in 0..<self.worker_count {
      if !self.deques[w].is_empty() {
        // Owner pops from bottom (LIFO for cache locality).
        let job = self.deques[w].pop().unwrap()
        job()
        ran += 1
        progressed = true
      } else {
        // Steal from victim top (FIFO to reduce contention).
        for step in 1..<self.worker_count {
          let v = (w + step) % self.worker_count
          if !self.deques[v].is_empty() {
            let job = self.deques[v].remove(0)
            self.steals += 1L
            job()
            ran += 1
            progressed = true
            break
          }
        }
      }
    }
  }
  ran
}

///|
pub impl @sync.Executor for WorkStealingPool with fn submit(self, job) {
  let idx = self.next_rr % self.worker_count
  self.next_rr += 1
  self.submit_to(idx, job)
}

///|
pub impl @sync.Executor for WorkStealingPool with fn concurrency(self) {
  self.worker_count
}
