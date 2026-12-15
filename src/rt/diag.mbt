// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Diagnostic counter splitting I/O vs compute costs across tasks.
pub struct IoSplit {
  mut io_ops : Int64
  mut io_bytes : Int64
  mut compute_ns : Int64
}

///|
pub fn IoSplit::new() -> IoSplit {
  { io_ops: 0L, io_bytes: 0L, compute_ns: 0L, }
}

///|
pub fn IoSplit::record_io(self : IoSplit, bytes : Int64) -> Unit {
  self.io_ops += 1L
  self.io_bytes += bytes
}

///|
pub fn IoSplit::record_compute(self : IoSplit, ns : Int64) -> Unit {
  self.compute_ns += ns
}

///|
/// Wait-for dependency graph with DFS cycle detection for deadlock diagnosis.
pub struct WaitGraph {
  priv edges : Map[Int32, Array[Int32]]
}

///|
pub fn WaitGraph::new() -> WaitGraph {
  { edges: Map([]), }
}

///|
pub fn WaitGraph::add_edge(
  self : WaitGraph,
  waiter : Int32,
  holder : Int32,
) -> Unit {
  match self.edges.get(waiter) {
    Some(list) => list.push(holder)
    None => self.edges.set(waiter, [holder])
  }
}

///|
pub fn WaitGraph::remove_waiter(self : WaitGraph, waiter : Int32) -> Unit {
  self.edges.remove(waiter)
}

///|
/// Returns the cycle path if a wait cycle exists, or `None`.
pub fn WaitGraph::detect_cycle(self : WaitGraph) -> Array[Int32]? {
  // 0 = unvisited, 1 = visiting, 2 = done
  let state : Map[Int32, Int32] = Map([])
  let stack : Array[Int32] = []
  fn dfs(node : Int32) -> Array[Int32]? {
    state.set(node, 1)
    stack.push(node)
    match self.edges.get(node) {
      Some(neighbors) =>
        for next in neighbors {
          match state.get(next) {
            Some(1) => {
              let cycle : Array[Int32] = []
              let mut capture = false
              for s in stack {
                if s == next {
                  capture = true
                }
                if capture {
                  cycle.push(s)
                }
              }
              cycle.push(next)
              return Some(cycle)
            }
            Some(2) => ()
            _ =>
              match dfs(next) {
                Some(c) => return Some(c)
                None => ()
              }
          }
        }
      None => ()
    }
    let _ = stack.pop()
    state.set(node, 2)
    None
  }

  for entry in self.edges {
    let node = entry.0
    if state.get(node) is None {
      match dfs(node) {
        Some(c) => return Some(c)
        None => ()
      }
    }
  }
  None
}
