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
