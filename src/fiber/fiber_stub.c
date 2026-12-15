#ifndef _WIN32
#ifndef _XOPEN_SOURCE
#define _XOPEN_SOURCE 700
#endif
#ifdef __APPLE__
#ifndef _DARWIN_C_SOURCE
#define _DARWIN_C_SOURCE 1
#endif
#endif
#endif

#include <stdint.h>
#include <stdlib.h>

typedef void (*moonsync_fiber_fn)(int32_t);

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

typedef struct moonsync_fiber_s {
  LPVOID os_fiber;
  LPVOID caller_fiber;
  int32_t id;
  int32_t done;
  moonsync_fiber_fn entry;
} moonsync_fiber_t;

static __declspec(thread) LPVOID g_main_fiber = NULL;
static __declspec(thread) moonsync_fiber_t *g_current_fiber = NULL;

static LPVOID ensure_thread_fiber(void) {
  if (!IsThreadAFiber()) {
    g_main_fiber = ConvertThreadToFiberEx(NULL, FIBER_FLAG_FLOAT_SWITCH);
  } else if (g_main_fiber == NULL) {
    g_main_fiber = GetCurrentFiber();
  }
  return GetCurrentFiber();
}

static VOID CALLBACK win_fiber_trampoline(PVOID arg) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)arg;
  f->entry(f->id);
  f->done = 1;
  LPVOID ret = f->caller_fiber != NULL ? f->caller_fiber : g_main_fiber;
  g_current_fiber = NULL;
  SwitchToFiber(ret);
}

int64_t moonsync_fiber_create(int32_t id, int32_t stack_bytes, moonsync_fiber_fn entry) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(moonsync_fiber_t));
  if (!f) return 0;
  f->id = id;
  f->done = 0;
  f->entry = entry;
  SIZE_T sz = stack_bytes < 16384 ? 65536 : (SIZE_T)stack_bytes;
  f->os_fiber = CreateFiber(sz, win_fiber_trampoline, f);
  if (!f->os_fiber) {
    HeapFree(GetProcessHeap(), 0, f);
    return 0;
  }
  return (int64_t)(uintptr_t)f;
}

int32_t moonsync_fiber_resume(int64_t handle) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)(uintptr_t)handle;
  if (!f || f->done) return 0;
  LPVOID caller = ensure_thread_fiber();
  f->caller_fiber = caller;
  moonsync_fiber_t *prev = g_current_fiber;
  g_current_fiber = f;
  SwitchToFiber(f->os_fiber);
  g_current_fiber = prev;
  return f->done ? 0 : 1;
}

void moonsync_fiber_yield(void) {
  moonsync_fiber_t *cur = g_current_fiber;
  if (!cur) return;
  LPVOID ret = cur->caller_fiber != NULL ? cur->caller_fiber : g_main_fiber;
  g_current_fiber = NULL;
  SwitchToFiber(ret);
}

void moonsync_fiber_transfer(int64_t target_handle) {
  moonsync_fiber_t *target = (moonsync_fiber_t *)(uintptr_t)target_handle;
  if (!target || target->done) return;
  LPVOID root_caller = g_current_fiber ? g_current_fiber->caller_fiber : ensure_thread_fiber();
  target->caller_fiber = root_caller;
  g_current_fiber = target;
  SwitchToFiber(target->os_fiber);
}

int32_t moonsync_fiber_is_done(int64_t handle) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)(uintptr_t)handle;
  return (!f || f->done) ? 1 : 0;
}

void moonsync_fiber_destroy(int64_t handle) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)(uintptr_t)handle;
  if (!f) return;
  if (f->os_fiber) DeleteFiber(f->os_fiber);
  HeapFree(GetProcessHeap(), 0, f);
}

#else
#include <sys/mman.h>
#ifndef MAP_ANONYMOUS
#ifdef MAP_ANON
#define MAP_ANONYMOUS MAP_ANON
#endif
#endif
#ifdef __clang__
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#endif
#include <ucontext.h>
#include <unistd.h>

typedef struct moonsync_fiber_s {
  ucontext_t ctx;
  ucontext_t caller_ctx;
  void *mmap_base;
  size_t mmap_size;
  int32_t id;
  int32_t done;
  int slot;
  moonsync_fiber_fn entry;
} moonsync_fiber_t;

static __thread moonsync_fiber_t *g_current_fiber = NULL;
static __thread ucontext_t *g_root_ctx = NULL;
static moonsync_fiber_t *g_posix_fibers[4096];

static void posix_fiber_trampoline(int slot) {
  if (slot < 0 || slot >= 4096) return;
  moonsync_fiber_t *f = g_posix_fibers[slot];
  if (!f) return;
  f->entry(f->id);
  f->done = 1;
  ucontext_t *ret = g_root_ctx ? g_root_ctx : &f->caller_ctx;
  g_current_fiber = NULL;
  setcontext(ret);
}

int64_t moonsync_fiber_create(int32_t id, int32_t stack_bytes, moonsync_fiber_fn entry) {
  int slot = -1;
  for (int i = 0; i < 4096; i++) {
    if (g_posix_fibers[i] == NULL) {
      slot = i;
      break;
    }
  }
  if (slot < 0) return 0;
  long pg = sysconf(_SC_PAGESIZE);
  size_t page_sz = pg > 0 ? (size_t)pg : 4096;
  size_t usable = stack_bytes < 16384 ? 65536 : (size_t)stack_bytes;
  usable = ((usable + page_sz - 1) / page_sz) * page_sz;
  size_t total = page_sz + usable;
  void *base = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (base == MAP_FAILED) return 0;
  mprotect(base, page_sz, PROT_NONE);
  moonsync_fiber_t *f = (moonsync_fiber_t *)calloc(1, sizeof(moonsync_fiber_t));
  if (!f) {
    munmap(base, total);
    return 0;
  }
  f->mmap_base = base;
  f->mmap_size = total;
  f->id = id;
  f->done = 0;
  f->slot = slot;
  f->entry = entry;
  g_posix_fibers[slot] = f;
  getcontext(&f->ctx);
  f->ctx.uc_stack.ss_sp = (char *)base + page_sz;
  f->ctx.uc_stack.ss_size = usable;
  f->ctx.uc_link = NULL;
  makecontext(&f->ctx, (void (*)(void))posix_fiber_trampoline, 1, slot);
  return (int64_t)(uintptr_t)f;
}

int32_t moonsync_fiber_resume(int64_t handle) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)(uintptr_t)handle;
  if (!f || f->done) return 0;
  ucontext_t *prev_root = g_root_ctx;
  moonsync_fiber_t *prev_cur = g_current_fiber;
  g_root_ctx = &f->caller_ctx;
  g_current_fiber = f;
  swapcontext(&f->caller_ctx, &f->ctx);
  g_current_fiber = prev_cur;
  g_root_ctx = prev_root;
  return f->done ? 0 : 1;
}

void moonsync_fiber_yield(void) {
  moonsync_fiber_t *cur = g_current_fiber;
  if (!cur) return;
  ucontext_t *ret = g_root_ctx ? g_root_ctx : &cur->caller_ctx;
  g_current_fiber = NULL;
  swapcontext(&cur->ctx, ret);
}

void moonsync_fiber_transfer(int64_t target_handle) {
  moonsync_fiber_t *target = (moonsync_fiber_t *)(uintptr_t)target_handle;
  moonsync_fiber_t *cur = g_current_fiber;
  if (!target || target->done || !cur) return;
  g_current_fiber = target;
  swapcontext(&cur->ctx, &target->ctx);
}

int32_t moonsync_fiber_is_done(int64_t handle) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)(uintptr_t)handle;
  return (!f || f->done) ? 1 : 0;
}

void moonsync_fiber_destroy(int64_t handle) {
  moonsync_fiber_t *f = (moonsync_fiber_t *)(uintptr_t)handle;
  if (!f) return;
  if (f->slot >= 0 && f->slot < 4096 && g_posix_fibers[f->slot] == f) {
    g_posix_fibers[f->slot] = NULL;
  }
  if (f->mmap_base) munmap(f->mmap_base, f->mmap_size);
  free(f);
}
#ifdef __clang__
#pragma clang diagnostic pop
#endif
#endif