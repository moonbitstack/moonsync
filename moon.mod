name = "moonbitstack/moonsync"

version = "0.3.1"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonsync"

license = "Apache-2.0"

keywords = [
  "async",
  "concurrency",
  "parallelism",
  "channels",
  "atomics",
  "futex",
  "fiber",
  "coroutine",
  "shm",
  "ipc",
  "actor",
  "stm",
  "loom",
  "tokio",
  "crossbeam",
  "rayon",
]

description = "Unified async, concurrency, parallelism, and zero-copy IPC foundation for MoonBit."

source = "src"

import {
  "moonbitstack/moondate@0.3.0",
  "moonbitstack/moonknob@0.4.0",
  "moonbitstack/moonvar@0.4.0",
  "moonbitstack/moonward@0.4.1",
  "moonbitstack/moonstl@0.7.1",
  "moonbitstack/moonast@0.4.0",
  "moonbitlang/async@0.22.11",
}
