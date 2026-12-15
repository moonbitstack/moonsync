// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
extern "c" fn c_fiber_create(
  id : Int32,
  stack_bytes : Int32,
  entry : FuncRef[(Int32) -> Unit],
) -> Int64 = "moonsync_fiber_create"

///|
extern "c" fn c_fiber_resume(handle : Int64) -> Int32 = "moonsync_fiber_resume"

///|
extern "c" fn c_fiber_yield() -> Unit = "moonsync_fiber_yield"

///|
extern "c" fn c_fiber_transfer(target_handle : Int64) -> Unit = "moonsync_fiber_transfer"

///|
extern "c" fn c_fiber_is_done(handle : Int64) -> Int32 = "moonsync_fiber_is_done"

///|
extern "c" fn c_fiber_destroy(handle : Int64) -> Unit = "moonsync_fiber_destroy"

///|
priv struct FiberIdState {
  mut next_id : Int32
}

///|
let fiber_id_state : FiberIdState = { next_id: 1, }

///|
let fiber_bodies : Map[Int32, () -> Unit] = Map([])

///|
fn dispatch_fiber_body(id : Int32) -> Unit {
  match fiber_bodies.get(id) {
    Some(body) => {
      body()
      fiber_bodies.remove(id)
    }
    None => ()
  }
}

///|
/// OS-stackful fiber backed by Win32 Fibers (`_WIN32`) or `mmap` red-zone +
/// `ucontext` (POSIX). Supports asymmetric `resume`/`yield_now` and symmetric
/// `transfer_to` across arbitrary non-async call stacks.
pub struct StackfulFiber {
  priv id : Int32
  priv mut handle : Int64
}

///|
pub fn is_native_stackful() -> Bool {
  true
}

///|
pub fn StackfulFiber::spawn(
  body : () -> Unit,
  stack_bytes~ : Int32 = 65536,
) -> StackfulFiber {
  let id = fiber_id_state.next_id
  fiber_id_state.next_id += 1
  fiber_bodies.set(id, body)
  let cb : FuncRef[(Int32) -> Unit] = fn(fid) { dispatch_fiber_body(fid) }
  let handle = c_fiber_create(id, stack_bytes, cb)
  { id, handle, }
}

///|
pub fn StackfulFiber::resume_(self : StackfulFiber) -> Bool {
  if self.handle == 0L {
    return false
  }
  c_fiber_resume(self.handle) != 0
}

///|
pub fn StackfulFiber::yield_now() -> Unit {
  c_fiber_yield()
}

///|
pub fn StackfulFiber::transfer_to(target : StackfulFiber) -> Unit {
  if target.handle != 0L {
    c_fiber_transfer(target.handle)
  }
}

///|
pub fn StackfulFiber::is_done(self : StackfulFiber) -> Bool {
  if self.handle == 0L {
    true
  } else {
    c_fiber_is_done(self.handle) != 0
  }
}

///|
pub fn StackfulFiber::destroy(self : StackfulFiber) -> Unit {
  if self.handle != 0L {
    c_fiber_destroy(self.handle)
    self.handle = 0L
  }
  fiber_bodies.remove(self.id)
}
