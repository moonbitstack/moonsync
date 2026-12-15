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

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

static SRWLOCK g_futex_locks[64];
static CONDITION_VARIABLE g_futex_conds[64];
static INIT_ONCE g_futex_once = INIT_ONCE_STATIC_INIT;

static BOOL CALLBACK init_futex_buckets(PINIT_ONCE once, PVOID param, PVOID *ctx) {
  (void)once; (void)param; (void)ctx;
  for (int i = 0; i < 64; i++) {
    InitializeSRWLock(&g_futex_locks[i]);
    InitializeConditionVariable(&g_futex_conds[i]);
  }
  return TRUE;
}

static int bucket_of(uint64_t addr) {
  return (int)((addr ^ (addr >> 6)) & 63ULL);
}

int32_t moonsync_cpu_count(void) {
  DWORD n = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
  return n > 0 ? (int32_t)n : 1;
}

void moonsync_spin_hint(void) {
  YieldProcessor();
}

int32_t moonsync_futex_wait(uint64_t key, int32_t expected, int64_t timeout_ms, volatile int32_t *slot) {
  InitOnceExecuteOnce(&g_futex_once, init_futex_buckets, NULL, NULL);
  int b = bucket_of(key);
  AcquireSRWLockExclusive(&g_futex_locks[b]);
  if (*slot != expected) {
    ReleaseSRWLockExclusive(&g_futex_locks[b]);
    return 1;
  }
  DWORD ms = timeout_ms < 0 ? INFINITE : (DWORD)timeout_ms;
  BOOL ok = SleepConditionVariableSRW(&g_futex_conds[b], &g_futex_locks[b], ms, 0);
  ReleaseSRWLockExclusive(&g_futex_locks[b]);
  return ok ? 0 : -1;
}

void moonsync_futex_wake_one(uint64_t key) {
  InitOnceExecuteOnce(&g_futex_once, init_futex_buckets, NULL, NULL);
  int b = bucket_of(key);
  AcquireSRWLockExclusive(&g_futex_locks[b]);
  WakeConditionVariable(&g_futex_conds[b]);
  ReleaseSRWLockExclusive(&g_futex_locks[b]);
}

void moonsync_futex_wake_all(uint64_t key) {
  InitOnceExecuteOnce(&g_futex_once, init_futex_buckets, NULL, NULL);
  int b = bucket_of(key);
  AcquireSRWLockExclusive(&g_futex_locks[b]);
  WakeAllConditionVariable(&g_futex_conds[b]);
  ReleaseSRWLockExclusive(&g_futex_locks[b]);
}

void moonsync_fence(int32_t ord) {
  if (ord != 0) {
    MemoryBarrier();
  }
}

#else
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#include <errno.h>

static pthread_mutex_t g_futex_locks[64];
static pthread_cond_t g_futex_conds[64];
static pthread_once_t g_futex_once = PTHREAD_ONCE_INIT;

static void init_futex_buckets(void) {
  for (int i = 0; i < 64; i++) {
    pthread_mutex_init(&g_futex_locks[i], NULL);
    pthread_cond_init(&g_futex_conds[i], NULL);
  }
}

static int bucket_of(uint64_t addr) {
  return (int)((addr ^ (addr >> 6)) & 63ULL);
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

int32_t moonsync_futex_wait(uint64_t key, int32_t expected, int64_t timeout_ms, volatile int32_t *slot) {
  pthread_once(&g_futex_once, init_futex_buckets);
  int b = bucket_of(key);
  pthread_mutex_lock(&g_futex_locks[b]);
  if (*slot != expected) {
    pthread_mutex_unlock(&g_futex_locks[b]);
    return 1;
  }
  int rc = 0;
  if (timeout_ms < 0) {
    pthread_cond_wait(&g_futex_conds[b], &g_futex_locks[b]);
  } else {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    ts.tv_sec += timeout_ms / 1000;
    ts.tv_nsec += (timeout_ms % 1000) * 1000000LL;
    if (ts.tv_nsec >= 1000000000LL) {
      ts.tv_sec += 1;
      ts.tv_nsec -= 1000000000LL;
    }
    rc = pthread_cond_timedwait(&g_futex_conds[b], &g_futex_locks[b], &ts);
  }
  pthread_mutex_unlock(&g_futex_locks[b]);
  return (rc == ETIMEDOUT) ? -1 : 0;
}

void moonsync_futex_wake_one(uint64_t key) {
  pthread_once(&g_futex_once, init_futex_buckets);
  int b = bucket_of(key);
  pthread_mutex_lock(&g_futex_locks[b]);
  pthread_cond_signal(&g_futex_conds[b]);
  pthread_mutex_unlock(&g_futex_locks[b]);
}

void moonsync_futex_wake_all(uint64_t key) {
  pthread_once(&g_futex_once, init_futex_buckets);
  int b = bucket_of(key);
  pthread_mutex_lock(&g_futex_locks[b]);
  pthread_cond_broadcast(&g_futex_conds[b]);
  pthread_mutex_unlock(&g_futex_locks[b]);
}

void moonsync_fence(int32_t ord) {
  switch (ord) {
    case 1: __atomic_thread_fence(__ATOMIC_ACQUIRE); break;
    case 2: __atomic_thread_fence(__ATOMIC_RELEASE); break;
    case 3: __atomic_thread_fence(__ATOMIC_ACQ_REL); break;
    case 4: __atomic_thread_fence(__ATOMIC_SEQ_CST); break;
    default: break;
  }
}
#endif
