// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "OsShmRegion cross-handle shared read/write" {
  let name = "t_reg1"
  let r1 = @shm.OsShmRegion::open(name, 64)
  let r2 = @shm.OsShmRegion::open(name, 64)
  @test.assert_eq(r1.write_at(4, b"moonsync"[:]), 8)
  @test.assert_eq(r2.read_at(4, 8), b"moonsync")
  @test.assert_eq(@shm.is_pid_alive(@shm.current_pid()), true)
  r1.close()
  r2.close()
}

///|
test "ShmArena loan/publish single-ownership, clone_ref, and crash-sentinel" {
  let arena = @shm.ShmArena::new(slot_count=2, slot_bytes=64)
  @test.assert_eq(arena.free_slots(), 2)
  let loan = arena.loan()
  loan.write_bytes(b"payload-42"[:])
  let sample = arena.publish(loan)
  @test.assert_eq(loan.is_consumed(), true)

  // Double publish must be rejected
  let double_pub = try {
    let _ = arena.publish(loan)
    false
  } catch {
    @sync.SyncError::InvalidArg(_) => true
    _ => false
  }
  @test.assert_eq(double_pub, true)

  let s2 = sample.clone_ref()
  @test.assert_eq(sample.read_bytes(), b"payload-42")
  sample.release()
  @test.assert_eq(arena.free_slots(), 1)
  s2.release()
  @test.assert_eq(arena.free_slots(), 2)

  // Crash sentinel reclaims orphaned loan from dead PID
  let _orphan = arena.loan(owner_pid=999999)
  @test.assert_eq(arena.free_slots(), 1)
  @test.assert_eq(arena.reclaim_dead_owners(is_alive=pid => pid != 999999), 1)
  @test.assert_eq(arena.free_slots(), 2)
  arena.close()
}

///|
test "ShmRing, Blackboard, and AutoIpc" {
  let ring = @shm.ShmRing::new(capacity=4, slot_bytes=64)
  let sink = ring.as_sink()
  let src = ring.as_source()
  sink.send_sync(b"msg-1")
  @test.assert_eq(src.recv_sync(), b"msg-1")

  let bb = @shm.Blackboard::new("v0")
  @test.assert_eq(bb.write("v1"), 1L)
  @test.assert_eq(bb.read(), "v1")

  let ipc = @shm.AutoIpc::new()
  @test.assert_eq(@shm.IpcTransport::send_bytes(ipc, b"ipc"[:]), true)
  @test.assert_eq(@shm.IpcTransport::recv_bytes(ipc), Some(b"ipc"))
  @shm.IpcTransport::close_transport(ipc)
}
