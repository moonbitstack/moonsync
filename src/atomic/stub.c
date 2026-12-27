#ifndef _WIN32
#ifndef _GNU_SOURCE
#define _GNU_SOURCE 1
#endif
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

static int bucket_of(uint64_t addr) {
  return (int)((addr ^ (addr >> 8)) & 255ULL);
}

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

static volatile LONG g_futex_words[256];

typedef BOOL (WINAPI *WaitOnAddressFn)(volatile VOID*, PVOID, SIZE_T, DWORD);
typedef VOID (WINAPI *WakeByAddressSingleFn)(PVOID);
typedef VOID (WINAPI *WakeByAddressAllFn)(PVOID);

static WaitOnAddressFn g_wait_on_addr = NULL;
static WakeByAddressSingleFn g_wake_one_addr = NULL;
static WakeByAddressAllFn g_wake_all_addr = NULL;
static INIT_ONCE g_win_synch_once = INIT_ONCE_STATIC_INIT;

static BOOL CALLBACK init_win_synch(PINIT_ONCE once, PVOID param, PVOID *ctx) {
  (void)once; (void)param; (void)ctx;
  HMODULE mod = GetModuleHandleW(L"api-ms-win-core-synch-l1-2-0.dll");
  if (!mod) mod = LoadLibraryW(L"api-ms-win-core-synch-l1-2-0.dll");
  if (mod) {
    g_wait_on_addr = (WaitOnAddressFn)GetProcAddress(mod, "WaitOnAddress");
    g_wake_one_addr = (WakeByAddressSingleFn)GetProcAddress(mod, "WakeByAddressSingle");
    g_wake_all_addr = (WakeByAddressAllFn)GetProcAddress(mod, "WakeByAddressAll");
  }
  return TRUE;
}

void moonsync_futex_slot_store(uint64_t key, int32_t val) {
  InterlockedExchange(&g_futex_words[bucket_of(key)], (LONG)val);
}

void moonsync_fence(int32_t ord) {
  if (ord != 0) MemoryBarrier();
}

int32_t moonsync_atomic_load_i32(int32_t *ptr, int32_t ord) {
  LONG v = InterlockedCompareExchange((volatile LONG *)ptr, 0, 0);
  if (ord != 0) MemoryBarrier();
  return (int32_t)v;
}

void moonsync_atomic_store_i32(int32_t *ptr, int32_t val, int32_t ord) {
  if (ord != 0) MemoryBarrier();
  InterlockedExchange((volatile LONG *)ptr, (LONG)val);
}

int32_t moonsync_atomic_fetch_add_i32(int32_t *ptr, int32_t delta, int32_t ord) {
  (void)ord;
  return (int32_t)InterlockedExchangeAdd((volatile LONG *)ptr, (LONG)delta);
}

int32_t moonsync_atomic_cas_i32(int32_t *ptr, int32_t expected, int32_t desired, int32_t succ, int32_t fail) {
  (void)succ; (void)fail;
  return InterlockedCompareExchange((volatile LONG *)ptr, (LONG)desired, (LONG)expected) == (LONG)expected ? 1 : 0;
}

int32_t moonsync_cpu_count(void) {
  DWORD n = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
  return n > 0 ? (int32_t)n : 1;
}

void moonsync_spin_hint(void) {
  YieldProcessor();
}

int32_t moonsync_futex_wait_key(uint64_t key, int32_t expected, int64_t timeout_ms) {
  InitOnceExecuteOnce(&g_win_synch_once, init_win_synch, NULL, NULL);
  int b = bucket_of(key);
  if (InterlockedCompareExchange(&g_futex_words[b], 0, 0) != (LONG)expected) {
    return 1;
  }
  if (g_wait_on_addr) {
    DWORD ms = timeout_ms < 0 ? INFINITE : (DWORD)timeout_ms;
    LONG exp = (LONG)expected;
    BOOL ok = g_wait_on_addr((volatile VOID *)&g_futex_words[b], &exp, sizeof(LONG), ms);
    return ok ? 0 : -1;
  }
  if (timeout_ms > 0) Sleep((DWORD)timeout_ms);
  return (InterlockedCompareExchange(&g_futex_words[b], 0, 0) != (LONG)expected) ? 1 : -1;
}

void moonsync_futex_wake_one(uint64_t key) {
  InitOnceExecuteOnce(&g_win_synch_once, init_win_synch, NULL, NULL);
  if (g_wake_one_addr) g_wake_one_addr((PVOID)&g_futex_words[bucket_of(key)]);
}

void moonsync_futex_wake_all(uint64_t key) {
  InitOnceExecuteOnce(&g_win_synch_once, init_win_synch, NULL, NULL);
  if (g_wake_all_addr) g_wake_all_addr((PVOID)&g_futex_words[bucket_of(key)]);
}

#else
#include <stdatomic.h>
#include <errno.h>
#include <time.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/syscall.h>
#include <linux/futex.h>
#elif defined(__APPLE__)
#define UL_COMPARE_AND_WAIT 1
#define ULF_WAKE_ALL 0x00000100
extern int __ulock_wait(uint32_t op, void *addr, uint64_t value, uint32_t timeout_us);
extern int __ulock_wake(uint32_t op, void *addr, uint64_t wake_value);
#endif

static _Atomic int32_t g_futex_words[256];

static memory_order map_ord(int32_t ord) {
  switch (ord) {
    case 0: return memory_order_relaxed;
    case 1: return memory_order_acquire;
    case 2: return memory_order_release;
    case 3: return memory_order_acq_rel;
    default: return memory_order_seq_cst;
  }
}

void moonsync_futex_slot_store(uint64_t key, int32_t val) {
  atomic_store_explicit(&g_futex_words[bucket_of(key)], val, memory_order_release);
}

void moonsync_fence(int32_t ord) {
  if (ord != 0) atomic_thread_fence(map_ord(ord));
}

int32_t moonsync_atomic_load_i32(int32_t *ptr, int32_t ord) {
  return atomic_load_explicit((_Atomic int32_t *)ptr, map_ord(ord));
}

void moonsync_atomic_store_i32(int32_t *ptr, int32_t val, int32_t ord) {
  atomic_store_explicit((_Atomic int32_t *)ptr, val, map_ord(ord));
}

int32_t moonsync_atomic_fetch_add_i32(int32_t *ptr, int32_t delta, int32_t ord) {
  return atomic_fetch_add_explicit((_Atomic int32_t *)ptr, delta, map_ord(ord));
}

int32_t moonsync_atomic_cas_i32(int32_t *ptr, int32_t expected, int32_t desired, int32_t succ, int32_t fail) {
  int32_t exp = expected;
  return atomic_compare_exchange_strong_explicit(
    (_Atomic int32_t *)ptr, &exp, desired, map_ord(succ), map_ord(fail)) ? 1 : 0;
}

int32_t moonsync_cpu_count(void) {
  long n = sysconf(_SC_NPROCESSORS_ONLN);
  return n > 0 ? (int32_t)n : 1;
}

void moonsync_spin_hint(void) {
#if defined(__x86_64__) || defined(_M_X64)
  __asm__ volatile("pause" ::: "memory");
#elif defined(__aarch64__)
  __asm__ volatile("yield" ::: "memory");
#elif defined(__riscv)
  __asm__ volatile(".insn i 0x0F, 0, x0, x0, 0x010" ::: "memory");
#elif defined(__loongarch__)
  __asm__ volatile("dbar 0" ::: "memory");
#endif
}

int32_t moonsync_futex_wait_key(uint64_t key, int32_t expected, int64_t timeout_ms) {
  int b = bucket_of(key);
  if (atomic_load_explicit(&g_futex_words[b], memory_order_acquire) != expected) {
    return 1;
  }
#ifdef __linux__
  struct timespec ts;
  struct timespec *pts = NULL;
  if (timeout_ms >= 0) {
    ts.tv_sec = timeout_ms / 1000;
    ts.tv_nsec = (timeout_ms % 1000) * 1000000LL;
    pts = &ts;
  }
  long rc = syscall(SYS_futex, (int32_t *)&g_futex_words[b], FUTEX_WAIT_PRIVATE, expected, pts, NULL, 0);
  if (rc == 0) return 0;
  if (errno == EAGAIN) return 1;
  return -1;
#elif defined(__APPLE__)
  uint32_t us = timeout_ms < 0 ? 0 : (uint32_t)(timeout_ms * 1000LL);
  int rc = __ulock_wait(UL_COMPARE_AND_WAIT, (void *)&g_futex_words[b], (uint64_t)(uint32_t)expected, us);
  return rc >= 0 ? 0 : -1;
#else
  (void)timeout_ms;
  return -1;
#endif
}

void moonsync_futex_wake_one(uint64_t key) {
  int b = bucket_of(key);
#ifdef __linux__
  syscall(SYS_futex, (int32_t *)&g_futex_words[b], FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
#elif defined(__APPLE__)
  __ulock_wake(UL_COMPARE_AND_WAIT, (void *)&g_futex_words[b], 0);
#else
  (void)b;
#endif
}

void moonsync_futex_wake_all(uint64_t key) {
  int b = bucket_of(key);
#ifdef __linux__
  syscall(SYS_futex, (int32_t *)&g_futex_words[b], FUTEX_WAKE_PRIVATE, 0x7fffffff, NULL, NULL, 0);
#elif defined(__APPLE__)
  __ulock_wake(UL_COMPARE_AND_WAIT | ULF_WAKE_ALL, (void *)&g_futex_words[b], 0);
#else
  (void)b;
#endif
}
#endif
