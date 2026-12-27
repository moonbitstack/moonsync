// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Ebr delays reclamation while pinned and reclaims after leave" {
  let ebr = @conc.Ebr::new()
  let mut reclaimed = 0
  let g = @conc.Reclaimer::enter(ebr)
  @conc.Reclaimer::retire(ebr, fn() { reclaimed += 1 })
  @test.assert_eq(@conc.Reclaimer::try_reclaim(ebr), 0)
  @test.assert_eq(reclaimed, 0)
  @conc.Reclaimer::leave(ebr, g)
  @test.assert_eq(@conc.Reclaimer::try_reclaim(ebr), 1)
  @test.assert_eq(reclaimed, 1)
}

///|
test "HazardPtr protects active pointer token" {
  let hp = @conc.HazardPtr::new(max_slots=4)
  let mut dropped = 0
  hp.protect(0, 0xABCDUL)
  hp.retire_ptr(0xABCDUL, fn() { dropped += 1 })
  @test.assert_eq(@conc.Reclaimer::try_reclaim(hp), 0)
  @test.assert_eq(dropped, 0)
  hp.clear(0)
  @test.assert_eq(@conc.Reclaimer::try_reclaim(hp), 1)
  @test.assert_eq(dropped, 1)
}

///|
test "TreiberStack LIFO and WorkStealingDeque bottom/steal" {
  let st : @conc.TreiberStack[Int32] = @conc.TreiberStack::new()
  st.push(1)
  st.push(2)
  @test.assert_eq(st.peek(), Some(2))
  @test.assert_eq(st.pop(), Some(2))
  @test.assert_eq(st.pop(), Some(1))
  @test.assert_eq(st.pop(), None)

  let dq : @conc.WorkStealingDeque[Int32] = @conc.WorkStealingDeque::new(
    capacity=4,
  )
  for i in 1..<=10 {
    dq.push_bottom(i)
  }
  @test.assert_eq(dq.len(), 10)
  @test.assert_eq(dq.steal_top(), Some(1))
  @test.assert_eq(dq.pop_bottom(), Some(10))
  @test.assert_eq(dq.len(), 8)
}

///|
test "ConcMap CRUD and sharding" {
  let m : @conc.ConcMap[String, Int32] = @conc.ConcMap::new(shards=8)
  @test.assert_eq(m.shard_count(), 8)
  @test.assert_eq(m.insert("a", 1), None)
  @test.assert_eq(m.insert("a", 2), Some(1))
  @test.assert_eq(m.get("a"), Some(2))
  @test.assert_eq(m.get_or_insert_with("b", fn() { 9 }), 9)
  @test.assert_eq(m.len(), 2)
  @test.assert_eq(m.remove("a"), Some(2))
  @test.assert_eq(m.len(), 1)
}

///|
test "ConcArt ordered prefix_scan and range_scan" {
  let art : @conc.ConcArt[Int32] = @conc.ConcArt::new()
  let _ = art.insert("car", 1)
  let _ = art.insert("cat", 2)
  let _ = art.insert("apple", 3)
  let _ = art.insert("cart", 4)
  @test.assert_eq(art.get("cat"), Some(2))
  let p = art.prefix_scan("car")
  @test.assert_eq(p, [("car", 1), ("cart", 4)])
  let r = art.range_scan("car", "cat")
  @test.assert_eq(r, [("car", 1), ("cart", 4), ("cat", 2)])
  @test.assert_eq(art.remove("car"), Some(1))
  @test.assert_eq(art.len(), 3)
}

///|
test "ConcQueue FIFO Sink/Source and ConcSkipMap ordered range_scan" {
  let q : @conc.ConcQueue[Int32] = @conc.ConcQueue::new()
  let sink = q.as_sink()
  let src = q.as_source()
  @test.assert_eq(sink.try_send(10), true)
  @test.assert_eq(sink.try_send(20), true)
  @test.assert_eq(src.try_recv(), Some(10))
  @test.assert_eq(src.try_recv(), Some(20))
  @test.assert_eq(src.try_recv(), None)

  let m : @conc.ConcMap[String, Int32] = @conc.ConcMap::new(shards=4)
  let _ = m.alter("k", fn(_) { Some(5) })
  @test.assert_eq(m["k"], Some(5))
  let _ = m.alter("k", fn(old) { old.map(fn(v) { v * 2 }) })
  @test.assert_eq(m["k"], Some(10))
  let mut seen = 0
  for _k, _v in m.iter2() {
    seen += 1
  }
  @test.assert_eq(seen, 1)

  let sm : @conc.ConcSkipMap[Int32, String] = @conc.ConcSkipMap::new()
  let _ = sm.insert(3, "c")
  let _ = sm.insert(1, "a")
  let _ = sm.insert(2, "b")
  let _ = sm.insert(4, "d")
  @test.assert_eq(sm[2], Some("b"))
  @test.assert_eq(sm.range_scan(2, 3), [(2, "b"), (3, "c")])
  @test.assert_eq(sm.remove(2), Some("b"))
  @test.assert_eq(sm.len(), 3)
}
