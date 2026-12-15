// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct DagNode {
  work : () -> Unit
  deps : Array[Int32]
  mut indegree : Int32
}

///|
/// Atomic-indegree dependency task graph (`Taskflow` pattern).
pub struct TaskGraph {
  priv nodes : Array[DagNode]
}

///|
pub fn TaskGraph::new() -> TaskGraph {
  { nodes: [], }
}

///|
pub fn TaskGraph::add_node(
  self : TaskGraph,
  _name : String,
  work : () -> Unit,
) -> Int32 {
  let id = self.nodes.length()
  self.nodes.push({ work, deps: [], indegree: 0, })
  id
}

///|
pub fn TaskGraph::add_edge(self : TaskGraph, from : Int32, to : Int32) -> Unit {
  if from >= 0 &&
    from < self.nodes.length() &&
    to >= 0 &&
    to < self.nodes.length() {
    self.nodes[from].deps.push(to)
    self.nodes[to].indegree += 1
  }
}

///|
pub fn TaskGraph::validate_acyclic(self : TaskGraph) -> Bool {
  let indeg : Array[Int32] = Array(capacity=self.nodes.length())
  let ready : Array[Int32] = []
  for i in 0..<self.nodes.length() {
    let d = self.nodes[i].indegree
    indeg.push(d)
    if d == 0 {
      ready.push(i)
    }
  }
  let mut visited = 0
  let mut head = 0
  while head < ready.length() {
    let u = ready[head]
    head += 1
    visited += 1
    for v in self.nodes[u].deps {
      indeg[v] -= 1
      if indeg[v] == 0 {
        ready.push(v)
      }
    }
  }
  visited == self.nodes.length()
}

///|
/// Executes all DAG nodes in topological dependency order, returning executed
/// node IDs or raising `SyncError::Deadlock` if the graph has a cycle.
pub fn TaskGraph::execute(
  self : TaskGraph,
) -> Array[Int32] raise @sync.SyncError {
  if !self.validate_acyclic() {
    raise @sync.SyncError::Deadlock("TaskGraph contains a dependency cycle")
  }
  let indeg : Array[Int32] = Array(capacity=self.nodes.length())
  let ready : Array[Int32] = []
  for i in 0..<self.nodes.length() {
    let d = self.nodes[i].indegree
    indeg.push(d)
    if d == 0 {
      ready.push(i)
    }
  }
  let order : Array[Int32] = []
  let mut head = 0
  while head < ready.length() {
    let u = ready[head]
    head += 1
    (self.nodes[u].work)()
    order.push(u)
    for v in self.nodes[u].deps {
      indeg[v] -= 1
      if indeg[v] == 0 {
        ready.push(v)
      }
    }
  }
  order
}

///|
/// Dedicated CPU-bound compute pool (`Bevy ComputeTaskPool` pattern).
pub struct ComputePool {
  priv rt : @rt.Runtime
  priv workers : Int32
}

///|
pub fn ComputePool::new(workers~ : Int32 = @atomic.cpu_count()) -> ComputePool {
  { rt: @rt.Runtime::new(), workers: if workers < 1 { 1 } else { workers }, }
}

///|
pub fn ComputePool::drain(self : ComputePool) -> Int64 {
  self.rt.run_until_idle()
}

///|
pub impl @sync.Executor for ComputePool with fn submit(self, job) {
  self.rt.spawn(job)
}

///|
pub impl @sync.Executor for ComputePool with fn concurrency(self) {
  self.workers
}

///|
/// Dedicated I/O pool (`Bevy IoTaskPool` pattern).
pub struct IoPool {
  priv rt : @rt.Runtime
  priv workers : Int32
}

///|
pub fn IoPool::new(workers~ : Int32 = 4) -> IoPool {
  { rt: @rt.Runtime::new(), workers: if workers < 1 { 1 } else { workers }, }
}

///|
pub fn IoPool::drain(self : IoPool) -> Int64 {
  self.rt.run_until_idle()
}

///|
pub impl @sync.Executor for IoPool with fn submit(self, job) {
  self.rt.spawn(job)
}

///|
pub impl @sync.Executor for IoPool with fn concurrency(self) {
  self.workers
}

///|
/// Dedicated background async-compute pool (`Bevy AsyncComputeTaskPool` pattern).
pub struct AsyncComputePool {
  priv rt : @rt.Runtime
  priv workers : Int32
}

///|
pub fn AsyncComputePool::new(
  workers~ : Int32 = @atomic.cpu_count(),
) -> AsyncComputePool {
  { rt: @rt.Runtime::new(), workers: if workers < 1 { 1 } else { workers }, }
}

///|
pub fn AsyncComputePool::drain(self : AsyncComputePool) -> Int64 {
  self.rt.run_until_idle()
}

///|
pub impl @sync.Executor for AsyncComputePool with fn submit(self, job) {
  self.rt.spawn(job)
}

///|
pub impl @sync.Executor for AsyncComputePool with fn concurrency(self) {
  self.workers
}
