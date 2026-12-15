// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Unified error surface for `moonsync` async, concurrency, parallelism, and IPC.
#derive(Eq, Debug)
pub(all) suberror SyncError {
  Cancelled
  Timeout
  Closed
  Full
  Empty
  Disconnected
  Poisoned
  InvalidArg(String)
  IpcFault(String)
  Deadlock(String)
}

///|
pub extend SyncError with Eq::{equal, not_equal}

///|
pub extend SyncError with Debug::{to_repr}

///|
pub impl Show for SyncError with fn output(self, logger) {
  match self {
    Cancelled => logger.write_string("cancelled")
    Timeout => logger.write_string("timeout")
    Closed => logger.write_string("closed")
    Full => logger.write_string("full")
    Empty => logger.write_string("empty")
    Disconnected => logger.write_string("disconnected")
    Poisoned => logger.write_string("poisoned")
    InvalidArg(msg) => logger.write_string("invalid argument: \{msg}")
    IpcFault(msg) => logger.write_string("ipc fault: \{msg}")
    Deadlock(msg) => logger.write_string("deadlock: \{msg}")
  }
}

///|
pub extend SyncError with Show::{to_string, output}

///|
pub impl @moonward.ErrorClassified for SyncError with fn error_class(self) {
  match self {
    Cancelled | Timeout | Full | Empty => @moonward.ErrorClass::Exceeded
    InvalidArg(_) => @moonward.ErrorClass::Refused
    Closed | Disconnected | Poisoned | IpcFault(_) | Deadlock(_) =>
      @moonward.ErrorClass::Broken
  }
}
