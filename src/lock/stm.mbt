// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub suberror StmAbort {
  Retry
  Conflict
}

///|
priv struct TxIdGen {
  mut next_id : Int64
}

///|
let tx_id_gen : TxIdGen = { next_id: 1L, }

///|
let tvar_id_gen : TxIdGen = { next_id: 1L, }

///|
/// Transactional memory variable versioned for optimistic TL2 validation.
pub struct TVar[T] {
  priv id : Int64
  priv mut val : T
  priv mut ver : Int64
  priv mut staged_tx : Int64
  priv mut staged_val : T?
}

///|
pub fn[T] TVar::new(value : T) -> TVar[T] {
  let id = tvar_id_gen.next_id
  tvar_id_gen.next_id += 1L
  { id, val: value, ver: 0L, staged_tx: 0L, staged_val: None, }
}

///|
pub fn[T] TVar::id(self : TVar[T]) -> Int64 {
  self.id
}

///|
pub fn[T] TVar::version(self : TVar[T]) -> Int64 {
  self.ver
}

///|
/// Active Software Transactional Memory (STM) transaction context.
pub struct Tx {
  priv id : Int64
  priv validators : Array[() -> Bool]
  priv commits : Array[() -> Unit]
  priv rollbacks : Array[() -> Unit]
}

///|
fn Tx::new() -> Tx {
  let id = tx_id_gen.next_id
  tx_id_gen.next_id += 1L
  { id, validators: [], commits: [], rollbacks: [], }
}

///|
pub fn[T] Tx::read(self : Tx, tv : TVar[T]) -> T {
  if tv.staged_tx == self.id {
    match tv.staged_val {
      Some(v) => return v
      None => ()
    }
  }
  let expected_ver = tv.ver
  self.validators.push(fn() { tv.ver == expected_ver })
  tv.val
}

///|
pub fn[T] Tx::write(self : Tx, tv : TVar[T], value : T) -> Unit {
  let prev_tx = tv.staged_tx
  let prev_val = tv.staged_val
  tv.staged_tx = self.id
  tv.staged_val = Some(value)
  self.commits.push(fn() {
    tv.val = value
    tv.ver += 1L
    tv.staged_val = None
    tv.staged_tx = 0L
  })
  self.rollbacks.push(fn() {
    if tv.staged_tx == self.id {
      tv.staged_val = prev_val
      tv.staged_tx = prev_tx
    }
  })
}

///|
pub fn Tx::bump_version(self : Tx, tv : TVar[Int32]) -> Unit {
  let _ = self
  tv.ver += 1L
}

///|
pub fn[T] Tx::retry(_self : Tx) -> T raise StmAbort {
  raise StmAbort::Retry
}

///|
pub fn[T] Tx::abort_conflict(_self : Tx) -> T raise StmAbort {
  raise StmAbort::Conflict
}

///|
fn Tx::rollback_from(self : Tx, start : Int32) -> Unit {
  let mut i = self.rollbacks.length() - 1
  while i >= start {
    self.rollbacks[i]()
    i -= 1
  }
}

///|
fn truncate_to(len : Int32, arr : Array[() -> Unit]) -> Unit {
  while arr.length() > len {
    let _ = arr.pop()
  }
}

///|
fn truncate_bools_to(len : Int32, arr : Array[() -> Bool]) -> Unit {
  while arr.length() > len {
    let _ = arr.pop()
  }
}

///|
/// Composes two STM sub-transactions: if `left` calls `retry()`, rolls back
/// `left`'s staged writes and executes `right`.
pub fn[R] or_else(
  tx : Tx,
  left : (Tx) -> R raise StmAbort,
  right : (Tx) -> R raise StmAbort,
) -> R raise StmAbort {
  let v_mark = tx.validators.length()
  let c_mark = tx.commits.length()
  let r_mark = tx.rollbacks.length()
  left(tx) catch {
    StmAbort::Retry => {
      tx.rollback_from(r_mark)
      truncate_bools_to(v_mark, tx.validators)
      truncate_to(c_mark, tx.commits)
      truncate_to(r_mark, tx.rollbacks)
      right(tx)
    }
    err => {
      tx.rollback_from(r_mark)
      raise err
    }
  }
}

///|
/// Executes `f` atomically with optimistic read-set validation and conflict
/// retry up to `max_retries`.
pub fn[R] atomically(
  f : (Tx) -> R raise StmAbort,
  max_retries~ : Int32 = 32,
) -> R raise @sync.SyncError {
  for _ in 0..<max_retries {
    let tx = Tx::new()
    let res = f(tx) catch {
      StmAbort::Conflict => {
        tx.rollback_from(0)
        continue
      }
      StmAbort::Retry => {
        tx.rollback_from(0)
        raise @sync.SyncError::Timeout
      }
    }
    let mut valid = true
    for check in tx.validators {
      if !check() {
        valid = false
        break
      }
    }
    if valid {
      for c in tx.commits {
        c()
      }
      return res
    }
    tx.rollback_from(0)
  }
  raise @sync.SyncError::Deadlock("STM max_retries exceeded")
}
