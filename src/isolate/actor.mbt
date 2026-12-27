// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pluggable actor mailbox byte transport.
pub(open) trait MailboxTransport {
  fn enqueue_raw(Self, BytesView) -> Bool
  fn dequeue_raw(Self) -> Bytes?
  fn mailbox_len(Self) -> Int32
}

///|
/// OTP supervision directive returned on actor failure.
#derive(Eq, Debug)
pub(all) enum SupervisionAction {
  Restart
  Stop
  Escalate
  RestartAll
  RestartRest
}

///|
pub extend SupervisionAction with Eq::{equal, not_equal}

///|
pub extend SupervisionAction with Debug::{to_repr}

///|
/// Supervision strategy consulted when a child actor fails.
pub(open) trait SupervisionPolicy {
  fn on_failure(Self, Int32, String) -> SupervisionAction
}

///|
/// OTP `one_for_one` policy: restarts only the failing actor up to `max_restarts`.
pub struct OneForOne {
  max_restarts : Int32
}

///|
pub fn OneForOne::new(max_restarts~ : Int32 = 3) -> OneForOne {
  { max_restarts, }
}

///|
pub impl SupervisionPolicy for OneForOne with fn on_failure(
  self,
  restarts,
  _reason,
) {
  if restarts < self.max_restarts {
    Restart
  } else {
    Stop
  }
}

///|
/// OTP `rest_for_one` policy: restarts failing actor and subsequent siblings.
pub struct RestForOne {
  max_restarts : Int32
}

///|
pub fn RestForOne::new(max_restarts~ : Int32 = 3) -> RestForOne {
  { max_restarts, }
}

///|
pub impl SupervisionPolicy for RestForOne with fn on_failure(
  self,
  restarts,
  _reason,
) {
  if restarts < self.max_restarts {
    RestartRest
  } else {
    Stop
  }
}

///|
/// OTP `one_for_all` policy: restarts all actors in the supervision group.
pub struct OneForAll {
  max_restarts : Int32
}

///|
pub fn OneForAll::new(max_restarts~ : Int32 = 3) -> OneForAll {
  { max_restarts, }
}

///|
pub impl SupervisionPolicy for OneForAll with fn on_failure(
  self,
  restarts,
  _reason,
) {
  if restarts < self.max_restarts {
    RestartAll
  } else {
    Stop
  }
}

///|
/// Strongly typed actor handle with bounded mailbox, `ask_sync`, `ask`,
/// `watch`/`link` death notifications, and dead-letter accounting.
struct ActorRef[Msg] {
  actor_name : String
  mailbox : @chan.Mpmc[Msg]
  handler : (Msg) -> Unit raise
  dead_letter : ((Msg) -> Unit)?
  watchers : Array[(String) -> Unit]
  policy : &SupervisionPolicy
  mut stopped : Bool
  mut restarts : Int32
  mut dead_letters : Int32
  backoff : @moonward.ScheduleRunner[Unit, Int32]
}

///|
pub fn[Msg] ActorRef::name(self : ActorRef[Msg]) -> String {
  self.actor_name
}

///|
pub fn[Msg] ActorRef::is_stopped(self : ActorRef[Msg]) -> Bool {
  self.stopped
}

///|
pub fn[Msg] ActorRef::restart_count(self : ActorRef[Msg]) -> Int32 {
  self.restarts
}

///|
pub fn[Msg] ActorRef::dead_letter_count(self : ActorRef[Msg]) -> Int32 {
  self.dead_letters
}

///|
pub fn[Msg] ActorRef::watch(
  self : ActorRef[Msg],
  on_down : (String) -> Unit,
) -> Unit {
  if self.stopped {
    on_down(self.actor_name)
  } else {
    self.watchers.push(on_down)
  }
}

///|
pub fn[Msg] ActorRef::stop(self : ActorRef[Msg]) -> Unit {
  if self.stopped {
    return
  }
  self.stopped = true
  self.mailbox.close()
  let ws = self.watchers.copy()
  self.watchers.clear()
  for w in ws {
    w(self.actor_name)
  }
}

///|
pub async fn[Msg] ActorRef::tell(
  self : ActorRef[Msg],
  msg : Msg,
) -> Unit raise @sync.SyncError {
  self.mailbox.send(msg)
}

///|
pub async fn[Msg, Res] ActorRef::ask(
  self : ActorRef[Msg],
  make : (@chan.OneshotTx[Res]) -> Msg,
) -> Res raise @sync.SyncError {
  let (tx, rx) = @chan.oneshot()
  self.tell(make(tx))
  let _ = self.drain()
  rx.to_event().wait()
}

///|
pub fn[Msg] ActorRef::try_tell(self : ActorRef[Msg], msg : Msg) -> Bool {
  if self.stopped {
    self.dead_letters += 1
    match self.dead_letter {
      Some(cb) => cb(msg)
      None => ()
    }
    return false
  }
  if self.mailbox.try_send(msg) {
    true
  } else {
    self.dead_letters += 1
    match self.dead_letter {
      Some(cb) => cb(msg)
      None => ()
    }
    false
  }
}

///|
pub fn[Msg] ActorRef::tell_sync(
  self : ActorRef[Msg],
  msg : Msg,
) -> Unit raise @sync.SyncError {
  if self.stopped {
    self.dead_letters += 1
    raise @sync.SyncError::Closed
  }
  if !self.mailbox.try_send(msg) {
    self.dead_letters += 1
    raise @sync.SyncError::Full
  }
}

///|
pub fn[Msg] ActorRef::step_one(self : ActorRef[Msg]) -> Bool {
  if self.stopped {
    return false
  }
  match self.mailbox.try_recv() {
    None => false
    Some(msg) => {
      (self.handler)(msg) catch {
        err => {
          let action = self.policy.on_failure(self.restarts, err.to_string())
          match action {
            Restart | RestartAll | RestartRest => {
              self.restarts += 1
              let _ = self.backoff.next(())
            }
            Stop | Escalate => self.stop()
          }
        }
      }
      true
    }
  }
}

///|
pub fn[Msg] ActorRef::drain(self : ActorRef[Msg]) -> Int32 {
  let mut n = 0
  while self.step_one() {
    n += 1
  }
  n
}

///|
/// Request-response `ask_sync` over a oneshot reply channel.
pub fn[Msg, Res] ActorRef::ask_sync(
  self : ActorRef[Msg],
  make : (@chan.OneshotTx[Res]) -> Msg,
) -> Res raise @sync.SyncError {
  let (tx, rx) = @chan.oneshot()
  self.tell_sync(make(tx))
  let _ = self.drain()
  rx.recv_sync()
}

///|
/// Actor supervision system hosting actors under a `SupervisionPolicy`.
struct ActorSystem {
  policy : &SupervisionPolicy
}

///|
pub fn ActorSystem::new(
  policy~ : &SupervisionPolicy = OneForOne::new(),
) -> ActorSystem {
  { policy, }
}

///|
pub fn[Msg] ActorSystem::spawn(
  self : ActorSystem,
  name : String,
  capacity~ : Int32 = 64,
  dead_letter? : (Msg) -> Unit,
  handler : (Msg) -> Unit raise,
) -> ActorRef[Msg] {
  let sched : @moonward.Schedule[Unit, Int32] = @moonward.Schedule::recurs(16)
  {
    actor_name: name,
    mailbox: @chan.Mpmc::new(capacity~),
    handler,
    dead_letter,
    watchers: [],
    policy: self.policy,
    stopped: false,
    restarts: 0,
    dead_letters: 0,
    backoff: sched.start(),
  }
}
