#include <errno.h>
#include <moonbit.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "stub_abi.h"

MOONBIT_NOINLINE MOONBIT_FFI_EXPORT
void mbt_ffi_keep_alive_bytes(mbt_borrowed_bytes_t buf) {
  void *volatile sink = (void *)buf;
  (void)sink;
  atomic_signal_fence(memory_order_seq_cst);
}

MOONBIT_NOINLINE MOONBIT_FFI_EXPORT
void mbt_ffi_keep_alive_fixed_bytes(uint8_t *buf) {
  void *volatile sink = (void *)buf;
  (void)sink;
  atomic_signal_fence(memory_order_seq_cst);
}

MOONBIT_NOINLINE MOONBIT_FFI_EXPORT
void mbt_ffi_keep_alive_string(mbt_borrowed_string_t s) {
  void *volatile sink = (void *)s;
  (void)sink;
  atomic_signal_fence(memory_order_seq_cst);
}

MOONBIT_NOINLINE MOONBIT_FFI_EXPORT
void mbt_ffi_compiler_fence(void) {
  atomic_signal_fence(memory_order_seq_cst);
}

MOONBIT_FFI_EXPORT
int32_t mbt_ffi_read_errno(void) {
  return (int32_t)errno;
}

MOONBIT_FFI_EXPORT
void mbt_ffi_set_errno(int32_t code) {
  errno = (int)code;
}

MOONBIT_FFI_EXPORT
int32_t mbt_ffi_cstr_to_bytes(
  uint64_t ptr,
  int32_t max_len,
  moonbit_bytes_t *out
) {
  if (ptr == 0u) {
    return 1;
  }
  if (max_len < 0) {
    return -1;
  }
  const uint8_t *src = (const uint8_t *)(uintptr_t)ptr;
  size_t limit = (size_t)max_len;
  const void *nul = (limit > 0u) ? memchr(src, 0, limit) : NULL;
  size_t len = (nul != NULL) ? (size_t)((const uint8_t *)nul - src) : limit;
  moonbit_bytes_t bytes = moonbit_make_bytes_raw((int32_t)len);
  if (len > 0u) {
    memcpy(bytes, src, len);
  }
  moonbit_decref(*out);
  *out = bytes;
  return 0;
}

MOONBIT_FFI_EXPORT
uint64_t mbt_ffi_cstr_ptr(mbt_borrowed_bytes_t buf) {
  return (uint64_t)(uintptr_t)buf;
}
