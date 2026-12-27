// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn run_async_root(f : async () -> Unit noraise + nocancel) = "%async.run"

///|
/// Structured concurrency scope managing child tasks across all four carriers
/// (`go`, `fiber`, `thread`, `process`) and LIFO closeable resources.
pub struct Scope {
  cancel_token : CancelToken
  config : SyncConfig
  priv on_teardown : Array[() -> Unit]
  priv resources : Array[&Closable]
  priv async_resources : Array[&AsyncClosable]
  priv spawn_sites : Array[SourceLoc]
}

///|
pub fn Scope::new(
  parent? : CancelToken,
  config~ : SyncConfig = sync_config,
) -> Scope {
  let tok = match parent {
    Some(p) => p.child()
    None => CancelToken::new()
  }
  {
    cancel_token: tok,
    config,
    on_teardown: [],
    resources: [],
    async_resources: [],
    spawn_sites: [],
  }
}

///|
/// Recorded `#callsite` locations for child tasks spawned inside `self`.
pub fn Scope::spawn_locations(self : Scope) -> Array[SourceLoc] {
  self.spawn_sites.copy()
}

///|
/// Registers a callback to run in LIFO order when the scope exits.
pub fn Scope::defer_fn(self : Scope, f : () -> Unit) -> Unit {
  self.on_teardown.push(f)
}

///|
/// Registers a resource to be closed in LIFO order when the scope exits.
pub fn Scope::manage(self : Scope, res : &Closable) -> Unit {
  self.resources.push(res)
}

///|
/// Registers an async resource to be closed in LIFO order when `close_all_async` runs.
pub fn Scope::manage_async(self : Scope, res : &AsyncClosable) -> Unit {
  self.async_resources.push(res)
}

///|
/// Cancels all child tasks and closes managed resources in LIFO order.
pub fn Scope::close_all(self : Scope) -> Unit {
  self.cancel_token.cancel()
  let mut i = self.on_teardown.length() - 1
  while i >= 0 {
    self.on_teardown[i]()
    i = i - 1
  }
  self.on_teardown.clear()
  let mut j = self.resources.length() - 1
  while j >= 0 {
    self.resources[j].close_sync()
    j = j - 1
  }
  self.resources.clear()
}

///|
/// Cancels all child tasks, closes async managed resources in LIFO order
/// shielded from cancellation, and then runs `close_all()`.
pub async fn Scope::close_all_async(self : Scope) -> Unit {
  self.cancel_token.cancel()
  let mut k = self.async_resources.length() - 1
  while k >= 0 {
    let res = self.async_resources[k]
    let _ = capture_cancel(
      async fn() noraise { res.close_async() catch { _ => () } },
      handler=fn() { () },
    )
    k = k - 1
  }
  self.async_resources.clear()
  self.close_all()
}

///|
/// Spawns a stackless coroutine task (`CarrierKind::Coro`) inside `self`.
#callsite(autofill(loc))
pub fn[T] Scope::go(
  self : Scope,
  f : async () -> T,
  loc~ : SourceLoc,
) -> Task[T] {
  self.spawn_sites.push(loc)
  let task : Task[T] = Task::new(
    carrier=Coro,
    cancel_token=self.cancel_token.child(),
  )
  self.on_teardown.push(fn() { task.cancel() })
  run_async_root(async fn() noraise + nocancel {
    let _ = capture_cancel(
      async fn() noraise {
        try {
          let v = f()
          task.complete(Ok(v))
        } catch {
          SyncError::Cancelled => task.complete(Cancelled)
          SyncError::Timeout => task.complete(Err(SyncError::Timeout))
          SyncError::Closed => task.complete(Err(SyncError::Closed))
          e => task.complete(Err(SyncError::IpcFault(e.to_string())))
        }
      },
      handler=fn() { task.complete(Cancelled) },
    )
    ()
  })
  task
}

///|
/// Spawns a fiber task (`CarrierKind::Fiber`) inside `self`.
#callsite(autofill(loc))
pub fn[T] Scope::fiber(
  self : Scope,
  f : () -> T raise SyncError,
  loc~ : SourceLoc,
) -> Task[T] {
  self.spawn_sites.push(loc)
  let task : Task[T] = Task::new(
    carrier=Fiber,
    cancel_token=self.cancel_token.child(),
  )
  self.on_teardown.push(fn() { task.cancel() })
  try {
    let v = f()
    task.complete(Ok(v))
  } catch {
    e => task.complete(Err(e))
  }
  task
}

///|
/// Spawns a cross-thread transferable task (`CarrierKind::Thread`) inside `self`.
#callsite(autofill(loc))
pub fn[In, Out] Scope::thread(
  self : Scope,
  input : In,
  f : (In) -> Out raise SyncError,
  loc~ : SourceLoc,
) -> Task[Out] {
  self.spawn_sites.push(loc)
  let task : Task[Out] = Task::new(
    carrier=Thread,
    cancel_token=self.cancel_token.child(),
  )
  self.on_teardown.push(fn() { task.cancel() })
  try {
    let out = f(input)
    task.complete(Ok(out))
  } catch {
    e => task.complete(Err(e))
  }
  task
}

///|
/// Spawns a process-isolated transferable task (`CarrierKind::Process`) inside `self`.
#callsite(autofill(loc))
pub fn[In, Out] Scope::process(
  self : Scope,
  input : In,
  f : (In) -> Out raise SyncError,
  loc~ : SourceLoc,
) -> Task[Out] {
  self.spawn_sites.push(loc)
  let task : Task[Out] = Task::new(
    carrier=Process,
    cancel_token=self.cancel_token.child(),
  )
  self.on_teardown.push(fn() { task.cancel() })
  try {
    let out = f(input)
    task.complete(Ok(out))
  } catch {
    e => task.complete(Err(e))
  }
  task
}

///|
/// Dynamic bounded task group (`tokio::task::JoinSet` / Python `TaskGroup`).
struct TaskGroup[T] {
  scope : Scope
  tasks : Array[Task[T]]
  limit : Int32
}

///|
pub fn[T] TaskGroup::new(
  scope : Scope,
  max_concurrency~ : Int32 = scope.config.max_concurrency,
) -> TaskGroup[T] {
  {
    scope,
    tasks: [],
    limit: if max_concurrency < 1 {
      1
    } else {
      max_concurrency
    },
  }
}

///|
pub fn[T] TaskGroup::len(self : TaskGroup[T]) -> Int32 {
  self.tasks.length()
}

///|
pub fn[T] TaskGroup::spawn(self : TaskGroup[T], f : async () -> T) -> Task[T] {
  if self.tasks.length() >= self.limit {
    let _ = self.tasks[0].try_join()
  }
  let t = self.scope.go(f)
  self.tasks.push(t)
  t
}

///|
/// Awaits all tasks in order; on the first error, cancels all remaining siblings.
pub async fn[T] TaskGroup::join_all(
  self : TaskGroup[T],
) -> Array[T] raise SyncError {
  let out : Array[T] = Array(capacity=self.tasks.length())
  for i in 0..<self.tasks.length() {
    errdefer (for j in 0..<self.tasks.length() {
      if j != i {
        self.tasks[j].cancel()
      }
    })
    out.push(self.tasks[i].join())
  }
  out
}

///|
/// Runs `jobs` concurrently inside `self`, cancelling siblings if any job fails.
pub async fn[T] Scope::all(
  self : Scope,
  jobs : ArrayView[async () -> T],
  max_concurrency~ : Int32 = self.config.max_concurrency,
) -> Array[T] raise SyncError {
  let grp : TaskGroup[T] = TaskGroup::new(self, max_concurrency~)
  for job in jobs {
    let _ = grp.spawn(job)
  }
  grp.join_all()
}

///|
/// Runs `fa` and `fb` concurrently within `self` and returns both results.
pub async fn[A, B] Scope::both(
  self : Scope,
  fa : async () -> A,
  fb : async () -> B,
) -> (A, B) raise SyncError {
  let ta = self.go(fa)
  let tb = self.go(fb)
  let a = ta.join()
  let b = tb.join()
  (a, b)
}

///|
/// Races `fa` and `fb` concurrently within `self`, cancelling the loser.
pub async fn[T] Scope::race(
  self : Scope,
  fa : async () -> T,
  fb : async () -> T,
) -> T raise SyncError {
  let ta = self.go(fa)
  let tb = self.go(fb)
  let ea = ta.on_done().map(fn(o) { (0, o) })
  let eb = tb.on_done().map(fn(o) { (1, o) })
  let (winner, out) = (ea | eb).wait()
  if winner == 0 {
    tb.cancel()
  } else {
    ta.cancel()
  }
  match out {
    Ok(v) => v
    Err(e) => raise e
    Cancelled => raise SyncError::Cancelled
  }
}

///|
/// Runs `f` with retries governed directly by `@moonward.Schedule` and `Clock`.
pub fn[C : Clock, Out, T] Scope::retry(
  self : Scope,
  schedule~ : @moonward.Schedule[SyncError, Out],
  clock~ : C,
  f : () -> T raise SyncError,
) -> T raise SyncError {
  let runner = schedule.start(now=clock.now_ns())
  while true {
    self.cancel_token.check()
    try {
      return f()
    } catch {
      err => {
        let dec = runner.next(err, now=clock.now_ns())
        if !dec.cont {
          raise err
        }
        let delay_ns = (dec.delay.total_seconds() * 1_000_000_000.0).to_int64()
        clock.sleep_sync(delay_ns)
      }
    }
  }
  abort("unreachable")
}

///|
/// Top-level async structured concurrency entrypoint.
pub async fn[T] run(
  config~ : SyncConfig = sync_config,
  body : async (Scope) -> T,
) -> T {
  let scope = Scope::new(config~)
  errdefer scope.close_all()
  let out = body(scope)
  scope.close_all_async()
  out
}

///|
/// Opens a structured `Scope`, runs `body`, and cancels/closes all children
/// and managed resources on exit.
pub fn[T] run_sync(
  config~ : SyncConfig = sync_config,
  body : (Scope) -> T raise,
) -> T raise {
  let scope = Scope::new(config~)
  errdefer scope.close_all()
  let out = body(scope)
  scope.close_all()
  out
}
