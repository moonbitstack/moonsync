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
#include <string.h>
#include <stdio.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

typedef struct moonsync_shm_s {
  HANDLE hmap;
  uint8_t *view;
  int32_t size;
} moonsync_shm_t;

int64_t moonsync_shm_open(const char *name, int32_t size) {
  if (!name || size <= 0) return 0;
  char full_name[256];
  snprintf(full_name, sizeof(full_name), "Local\\moonsync_%s", name);
  HANDLE h = CreateFileMappingA(
      INVALID_HANDLE_VALUE, NULL, PAGE_READWRITE, 0, (DWORD)size, full_name);
  if (!h) return 0;
  uint8_t *view = (uint8_t *)MapViewOfFile(h, FILE_MAP_ALL_ACCESS, 0, 0, (SIZE_T)size);
  if (!view) {
    CloseHandle(h);
    return 0;
  }
  moonsync_shm_t *reg = (moonsync_shm_t *)malloc(sizeof(moonsync_shm_t));
  if (!reg) {
    UnmapViewOfFile(view);
    CloseHandle(h);
    return 0;
  }
  reg->hmap = h;
  reg->view = view;
  reg->size = size;
  return (int64_t)(uintptr_t)reg;
}

void moonsync_shm_close(int64_t handle) {
  moonsync_shm_t *reg = (moonsync_shm_t *)(uintptr_t)handle;
  if (!reg) return;
  if (reg->view) UnmapViewOfFile(reg->view);
  if (reg->hmap) CloseHandle(reg->hmap);
  free(reg);
}

int32_t moonsync_shm_write(int64_t handle, int32_t offset, const uint8_t *src, int32_t len) {
  moonsync_shm_t *reg = (moonsync_shm_t *)(uintptr_t)handle;
  if (!reg || !reg->view || !src || offset < 0 || len < 0 || offset + len > reg->size) {
    return -1;
  }
  if (len > 0) memcpy(reg->view + offset, src, (size_t)len);
  return len;
}

int32_t moonsync_shm_read(int64_t handle, int32_t offset, uint8_t *dst, int32_t len) {
  moonsync_shm_t *reg = (moonsync_shm_t *)(uintptr_t)handle;
  if (!reg || !reg->view || !dst || offset < 0 || len < 0 || offset + len > reg->size) {
    return -1;
  }
  if (len > 0) memcpy(dst, reg->view + offset, (size_t)len);
  return len;
}

int32_t moonsync_pid(void) {
  return (int32_t)GetCurrentProcessId();
}

int32_t moonsync_pid_alive(int32_t pid) {
  if (pid <= 0) return 0;
  if (pid == (int32_t)GetCurrentProcessId()) return 1;
  HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
  if (!h) return 0;
  DWORD code = 0;
  BOOL ok = GetExitCodeProcess(h, &code);
  CloseHandle(h);
  return (ok && code == STILL_ACTIVE) ? 1 : 0;
}

#else
#include <fcntl.h>
#include <signal.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct moonsync_shm_s {
  int fd;
  uint8_t *view;
  int32_t size;
} moonsync_shm_t;

int64_t moonsync_shm_open(const char *name, int32_t size) {
  if (!name || size <= 0) return 0;
  char shm_name[256];
  snprintf(shm_name, sizeof(shm_name), "/moonsync_%s", name);
  int fd = shm_open(shm_name, O_CREAT | O_RDWR, 0600);
  if (fd < 0) {
    char tmp_path[256];
    snprintf(tmp_path, sizeof(tmp_path), "/tmp/moonsync_shm_%s", name);
    fd = open(tmp_path, O_CREAT | O_RDWR, 0600);
    if (fd < 0) return 0;
  }
  struct stat st;
  if (fstat(fd, &st) == 0 && st.st_size < (off_t)size) {
    if (ftruncate(fd, (off_t)size) != 0) {
      close(fd);
      return 0;
    }
  }
  uint8_t *view = (uint8_t *)mmap(NULL, (size_t)size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  if (view == MAP_FAILED) {
    close(fd);
    return 0;
  }
  moonsync_shm_t *reg = (moonsync_shm_t *)malloc(sizeof(moonsync_shm_t));
  if (!reg) {
    munmap(view, (size_t)size);
    close(fd);
    return 0;
  }
  reg->fd = fd;
  reg->view = view;
  reg->size = size;
  return (int64_t)(uintptr_t)reg;
}

void moonsync_shm_close(int64_t handle) {
  moonsync_shm_t *reg = (moonsync_shm_t *)(uintptr_t)handle;
  if (!reg) return;
  if (reg->view) munmap(reg->view, (size_t)reg->size);
  if (reg->fd >= 0) close(reg->fd);
  free(reg);
}

int32_t moonsync_shm_write(int64_t handle, int32_t offset, const uint8_t *src, int32_t len) {
  moonsync_shm_t *reg = (moonsync_shm_t *)(uintptr_t)handle;
  if (!reg || !reg->view || !src || offset < 0 || len < 0 || offset + len > reg->size) {
    return -1;
  }
  if (len > 0) memcpy(reg->view + offset, src, (size_t)len);
  return len;
}

int32_t moonsync_shm_read(int64_t handle, int32_t offset, uint8_t *dst, int32_t len) {
  moonsync_shm_t *reg = (moonsync_shm_t *)(uintptr_t)handle;
  if (!reg || !reg->view || !dst || offset < 0 || len < 0 || offset + len > reg->size) {
    return -1;
  }
  if (len > 0) memcpy(dst, reg->view + offset, (size_t)len);
  return len;
}

int32_t moonsync_pid(void) {
  return (int32_t)getpid();
}

int32_t moonsync_pid_alive(int32_t pid) {
  if (pid <= 0) return 0;
  return kill((pid_t)pid, 0) == 0 ? 1 : 0;
}
#endif