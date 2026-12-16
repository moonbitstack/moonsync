// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct TestAsyncRes {
  async_log : Array[String]
  tag : String
}

///|
impl @moonsync.AsyncClosable for TestAsyncRes with fn close_async(self) {
  self.async_log.push("close_async:" + self.tag)
}

///|
test "DropGuard is idempotent and supports disarm" {
  let mut drops = 0
  let g = @moonsync.DropGuard::new(fn() { drops = drops + 1 })
  assert_eq(g.is_armed(), true)
  @moonsync.with_resource(g, fn(_guard) { () })
  assert_eq(g.is_armed(), false)
  assert_eq(drops, 1)
  @moonsync.Closable::close_sync(g)
  assert_eq(drops, 1)

  let g2 = @moonsync.DropGuard::new(fn() { drops = drops + 10 })
  g2.disarm()
  @moonsync.Closable::close_sync(g2)
  assert_eq(drops, 1)
}

///|
test "with_resource closes resource on both normal exit and raised error" {
  let mut closed = 0
  let g = @moonsync.DropGuard::new(fn() { closed = closed + 1 })
  let mut caught = false
  ignore(
    @moonsync.with_resource(g, fn(_g) -> Int32 raise {
      raise @moonsync.SyncError::Timeout
    }),
  ) catch {
    @moonsync.SyncError::Timeout => caught = true
    _ => ()
  }
  assert_eq(caught, true)
  assert_eq(closed, 1)
}

///|
test "Scope::defer_fn runs in LIFO order before managed resources" {
  let order : Array[String] = []
  let out = @moonsync.run_sync(fn(scope) {
    scope.manage(@moonsync.DropGuard::new(fn() { order.push("res1") }))
    scope.defer_fn(fn() { order.push("defer1") })
    scope.defer_fn(fn() { order.push("defer2") })
    42
  })
  assert_eq(out, 42)
  assert_eq(order, ["defer2", "defer1", "res1"])
}

///|
test "with_resource_async and Scope::manage_async close in LIFO order" {
  let async_log : Array[String] = []
  let r1 : TestAsyncRes = { async_log, tag: "a", }
  let scope = @moonsync.Scope::new()
  let t = scope.go(async fn() {
    let val = @moonsync.with_resource_async(r1, async fn(_r) {
      let s2 = @moonsync.Scope::new()
      let r_first : TestAsyncRes = { async_log, tag: "first", }
      let r_second : TestAsyncRes = { async_log, tag: "second", }
      s2.manage_async(r_first)
      s2.manage_async(r_second)
      s2.close_all_async()
      7
    })
    assert_eq(val, 7)
    val
  })
  assert_eq(t.try_join(), Some(7))
  assert_eq(async_log, [
    "close_async:second", "close_async:first", "close_async:a",
  ])
}
