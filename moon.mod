name = "moonbitstack/moonsync"

version = "0.2.0"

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
  "moonbit",
]

description = "Unified async, concurrency, parallelism, and zero-copy IPC foundation for MoonBit."

source = "src"

import {
  "moonbitstack/moondate@0.2.3",
  "moonbitstack/moonknob@0.3.1",
  "moonbitstack/moonvar@0.3.5",
  "moonbitstack/moonward@0.3.5",
  "moonbitstack/moonstl@0.6.0",
  "moonbitstack/moonast@0.3.3",
  "moonbitlang/async@0.22.11",
}
