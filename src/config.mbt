// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Runtime configuration limits resolved via `@moonknob` (`Preset < Config < Flat`).
#derive(Eq, Debug)
pub struct SyncConfig {
  coop_budget : Int32
  default_stack_bytes : Int32
  max_concurrency : Int32
  default_chan_cap : Int32
  fair_select : Bool
}

///|
pub extend SyncConfig with Eq::{equal, not_equal}

///|
pub extend SyncConfig with Debug::{to_repr}

///|
pub let sync_config : SyncConfig = {
  coop_budget: 64,
  default_stack_bytes: 65536,
  max_concurrency: 256,
  default_chan_cap: 64,
  fair_select: true,
}

///|
pub fn SyncConfig::new(
  coop_budget~ : Int32 = 64,
  default_stack_bytes~ : Int32 = 65536,
  max_concurrency~ : Int32 = 256,
  default_chan_cap~ : Int32 = 64,
  fair_select~ : Bool = true,
) -> SyncConfig {
  {
    coop_budget: if coop_budget < 1 {
      1
    } else {
      coop_budget
    },
    default_stack_bytes: if default_stack_bytes < 16384 {
      16384
    } else {
      default_stack_bytes
    },
    max_concurrency: if max_concurrency < 1 {
      1
    } else {
      max_concurrency
    },
    default_chan_cap: if default_chan_cap < 0 {
      0
    } else {
      default_chan_cap
    },
    fair_select,
  }
}

///|
/// Resolve `SyncConfig` against flat overrides using `@moonknob.Merge`.
#callsite(autofill(loc))
pub fn SyncConfig::resolve(
  config~ : SyncConfig = sync_config,
  coop_budget? : Int32,
  default_stack_bytes? : Int32,
  max_concurrency? : Int32,
  default_chan_cap? : Int32,
  fair_select? : Bool,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[SyncConfig] = Ignore,
  loc~ : SourceLoc,
) -> SyncConfig {
  let merge = @moonknob.Merge::new(wins)
  let merged : SyncConfig = {
    coop_budget: merge.pick("coop_budget", config.coop_budget, coop_budget),
    default_stack_bytes: merge.pick(
      "default_stack_bytes",
      config.default_stack_bytes,
      default_stack_bytes,
    ),
    max_concurrency: merge.pick(
      "max_concurrency",
      config.max_concurrency,
      max_concurrency,
    ),
    default_chan_cap: merge.pick(
      "default_chan_cap",
      config.default_chan_cap,
      default_chan_cap,
    ),
    fair_select: merge.pick("fair_select", config.fair_select, fair_select),
  }
  merge.settle(
    clash,
    config,
    merged,
    "SyncConfig::resolve: config and arguments",
    loc~,
  )
}
