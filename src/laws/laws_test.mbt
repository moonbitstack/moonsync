// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Conservation, algebraic, deterministic, and metamorphic laws" {
  @test.assert_eq(@laws.check_spsc_conservation(8, 100), true)
  @test.assert_eq(@laws.check_shm_slot_conservation(4), true)
  @test.assert_eq(@laws.check_event_and_cancel_laws(), true)
  @test.assert_eq(
    @laws.check_det_reduce_law([1.0e16, 1.0, -1.0e16, 0.5, 0.25][:]),
    true,
  )
  @test.assert_eq(@laws.check_driver_metamorphic(5_000_000L), true)
}
