// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Spsc ring wrap, batches, Sink/Source, and Event" {
  let ch : @chan.Spsc[Int32] = @chan.Spsc::new(capacity=4)
  @test.assert_eq(ch.send_batch([10, 20, 30, 40, 50][:]), 4)
  @test.assert_eq(ch.len(), 4)
  @test.assert_eq(ch.recv_batch(2), [10, 20])
  @test.assert_eq(ch.try_send(50), true)
  @test.assert_eq(ch.recv_batch(4), [30, 40, 50])
  let sink = ch.as_sink()
  let src = ch.as_source()
  sink.send_sync(77)
  @test.assert_eq(src.recv_sync(), 77)
}

///|
test "Mpmc bounded, rendezvous, byte-weighted, and Event select" {
  let rdv : @chan.Mpmc[String] = @chan.Mpmc::new(capacity=0)
  @test.assert_eq(rdv.try_send("ping"), true)
  @test.assert_eq(rdv.try_send("full"), false)
  @test.assert_eq(rdv.try_recv(), Some("ping"))

  let bch : @chan.Mpmc[Bytes] = @chan.Mpmc::bounded_bytes(5, fn(b) {
    b.length()
  })
  @test.assert_eq(bch.try_send(b"abc"), true)
  @test.assert_eq(bch.try_send(b"xyz"), false)
  @test.assert_eq(bch.buffered_bytes(), 3)
  @test.assert_eq(bch.try_recv(), Some(b"abc"))
  @test.assert_eq(bch.buffered_bytes(), 0)

  let c1 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=2)
  let c2 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=2)
  c2.send_sync(99)
  let sel = c1.recv_event() | c2.recv_event()
  @test.assert_eq(sel.try_wait(), Some(99))
}

///|
test "Oneshot, Watch, and Broadcast with replay" {
  let (tx, rx) = @chan.oneshot()
  @test.assert_eq(tx.send("hello"), true)
  @test.assert_eq(tx.send("twice"), false)
  @test.assert_eq(rx.recv_sync(), "hello")

  let w = @chan.Watch::new(1)
  let wrx = w.subscribe()
  @test.assert_eq(wrx.has_changed(), false)
  w.send(42)
  @test.assert_eq(wrx.has_changed(), true)
  @test.assert_eq(wrx.changed(), Some(42))
  @test.assert_eq(wrx.changed(), None)

  let bus : @chan.Broadcast[Int32] = @chan.Broadcast::new(4, replay=2)
  let _ = bus.send(1)
  let _ = bus.send(2)
  let _ = bus.send(3)
  let sub = bus.subscribe()
  @test.assert_eq(sub.try_recv(), Some(2))
  @test.assert_eq(sub.try_recv(), Some(3))
  @test.assert_eq(sub.try_recv(), None)
}

///|
test "BytePipe advance_to(consumed, examined)" {
  let (w, r) = @chan.byte_pipe(capacity=32)
  @test.assert_eq(w.write_bytes(b"hello\nworld"[:]), 11)
  @test.assert_eq(r.buffered_len(), 11)
  // Examine 5 bytes without consuming:
  r.advance_to(consumed=0, examined=5)
  @test.assert_eq(r.buffered_len(), 11)
  @test.assert_eq(r.examined_len(), 5)
  // Now consume "hello\n" (6 bytes):
  r.advance_to(consumed=6, examined=6)
  @test.assert_eq(r.buffered_len(), 5)
  @test.assert_eq(r.read_bytes(), b"world")
  w.close()
  @test.assert_eq(r.is_closed(), true)
}
