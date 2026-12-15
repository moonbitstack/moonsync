// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "par_for, par_map, par_reduce, par_scan, par_sort, par_transduce" {
  let mapped = @par.par_map([1, 2, 3, 4][:], fn(x) { x * x })
  @test.assert_eq(mapped, [1, 4, 9, 16])

  let sum = @par.par_reduce_monoid([1, 2, 3, 4, 5][:])
  @test.assert_eq(sum, 15)

  let scanned = @par.par_scan([1, 2, 3, 4][:], 0, fn(a, b) { a + b })
  @test.assert_eq(scanned, [1, 3, 6, 10])

  let arr = [5, 1, 4, 2, 8, 3]
  @par.par_sort(arr)
  @test.assert_eq(arr, [1, 2, 3, 4, 5, 8])

  let xf = @spec.Transducer::filtering(fn(x : Int32) { x % 2 == 1 }).and_then(
    @spec.Transducer::mapping(fn(x) { x * 10 }),
  )
  @test.assert_eq(@par.par_transduce([1, 2, 3, 4][:], xf), [10, 30])
}

///|
test "par_reduce_det bit-for-bit IEEE-754 invariance across worker counts" {
  let xs : Array[Double] = [
    1.0e16, 1.0, -1.0e16, 0.3, 0.7, 1.0e-9, 2.5, -0.25, 3.141592653589793,
  ]
  let ref_bits = @par.par_reduce_det(xs[:], workers=1).reinterpret_as_uint64()
  for p in [2, 3, 4, 7, 8, 16] {
    let bits = @par.par_reduce_det(xs[:], workers=p).reinterpret_as_uint64()
    @test.assert_eq(bits, ref_bits)
  }
}

///|
test "TaskGraph diamond DAG, cycle Deadlock, and 3-tier Executor pools" {
  let g = @par.TaskGraph::new()
  let trace : Array[String] = []
  let n0 = g.add_node("root", fn() { trace.push("root") })
  let n1 = g.add_node("left", fn() { trace.push("left") })
  let n2 = g.add_node("right", fn() { trace.push("right") })
  let n3 = g.add_node("join", fn() { trace.push("join") })
  g.add_edge(n0, n1)
  g.add_edge(n0, n2)
  g.add_edge(n1, n3)
  g.add_edge(n2, n3)
  let order = g.execute()
  @test.assert_eq(order, [n0, n1, n2, n3])
  @test.assert_eq(trace, ["root", "left", "right", "join"])

  // Cycle must raise SyncError::Deadlock
  g.add_edge(n3, n0)
  let deadlocked = try {
    let _ = g.execute()
    false
  } catch {
    @sync.SyncError::Deadlock(_) => true
    _ => false
  }
  @test.assert_eq(deadlocked, true)

  let cp = @par.ComputePool::new(workers=4)
  let mut ran = false
  @sync.Executor::submit(cp, fn() { ran = true })
  let _ = cp.drain()
  @test.assert_eq(ran, true)
  @test.assert_eq(@sync.Executor::concurrency(cp), 4)
}
