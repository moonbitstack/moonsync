// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "bench Spsc 1000 send+recv" (b : @bench.T) {
  let ch : @chan.Spsc[Int32] = @chan.Spsc::new(capacity=64)
  b.bench(fn() {
    let mut sum = 0
    for i in 0..<1000 {
      let _ = ch.try_send(i)
      match ch.try_recv() {
        Some(v) => sum += v
        None => ()
      }
    }
    b.keep(sum)
  })
}

///|
test "bench Mpmc batch 256 send+recv" (b : @bench.T) {
  let ch : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=256)
  let batch : Array[Int32] = Array::makei(64, fn(i) { i })
  b.bench(fn() {
    let mut count = 0
    for _ in 0..<4 {
      count += ch.send_batch(batch[:])
      count += ch.recv_batch(64).length()
    }
    b.keep(count)
  })
}

///|
test "bench SeqLock + TripleBuffer 1000 ops" (b : @bench.T) {
  let sl = @lock.SeqLock::new(0)
  let tb = @lock.TripleBuffer::new(0)
  b.bench(fn() {
    let mut acc = 0
    for i in 0..<1000 {
      sl.write(i)
      acc += sl.read_consistent()
      tb.publish(i)
      acc += tb.read()
    }
    b.keep(acc)
  })
}

///|
test "bench Runtime 1000 spawn+drain" (b : @bench.T) {
  let rt = @rt.Runtime::new()
  b.bench(fn() {
    for _ in 0..<1000 {
      rt.spawn(fn() { () })
    }
    b.keep(rt.run_until_idle())
  })
}

///|
test "bench ShmArena loan+write(1024B)+publish+read+release" (b : @bench.T) {
  let arena = @shm.ShmArena::new(slot_count=4, slot_bytes=1024) catch {
    _ => abort("shm init")
  }
  let payload = Bytes::make(1024, b'\x42')
  b.bench(fn() {
    let loan = arena.loan() catch { _ => abort("loan") }
    loan.write_bytes(payload[:]) catch {
      _ => abort("write")
    }
    let sample = arena.publish(loan) catch { _ => abort("pub") }
    let got = sample.read_bytes() catch { _ => abort("read") }
    sample.release()
    b.keep(got.length())
  })
}

///|
test "bench ConcArt insert+prefix+range" (b : @bench.T) {
  let art : @conc.ConcArt[Int32] = @conc.ConcArt::new()
  let keys = ["alpha", "beta", "car", "cart", "cat", "delta", "epsilon", "zeta"]
  b.bench(fn() {
    for i in 0..<keys.length() {
      let _ = art.insert(keys[i], i)
    }
    let p = art.prefix_scan("ca")
    let r = art.range_scan("car", "cat")
    b.keep(p.length() + r.length())
  })
}

///|
test "bench par_reduce_det 1024 doubles" (b : @bench.T) {
  let xs : Array[Double] = Array::makei(1024, fn(i) {
    (i.to_double() + 0.5) * 0.125
  })
  b.bench(fn() { b.keep(@par.par_reduce_det(xs[:], workers=4)) })
}
