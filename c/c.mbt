///|
/// Keeps `buf` alive across a preceding `#borrow` C call.
pub fn keep_alive_bytes(buf : Bytes) -> Unit {
  raw_keep_alive_bytes(buf)
}

///|
/// Keeps `buf` alive across a preceding `#borrow` C call.
pub fn keep_alive_fixed_bytes(buf : FixedArray[Byte]) -> Unit {
  raw_keep_alive_fixed_bytes(buf)
}

///|
/// Keeps `s` alive across a preceding `#borrow` C call.
pub fn keep_alive_string(s : String) -> Unit {
  raw_keep_alive_string(s)
}

///|
/// Keeps any managed `value` alive until this call returns.
#inline(never)
pub fn[T] keep_alive(value : T) -> Unit {
  raw_compiler_fence()
  ignore(value)
}

///|
/// Reads the current thread-local C `errno` value.
pub fn read_errno() -> Int32 {
  raw_read_errno()
}

///|
/// Sets the current thread-local C `errno` value.
pub fn set_errno(code : Int32) -> Unit {
  raw_set_errno(code)
}

///|
/// Returns `true` if `ptr` is `NULL` (`0`).
pub fn is_null(ptr : UInt64) -> Bool {
  ptr == 0UL
}

///|
fn read_bounded_cstr(ptr : UInt64, max_len : Int32) -> Bytes? {
  if ptr == 0UL {
    return None
  }
  let bound = if max_len < 0 { 0 } else { max_len }
  let out : Ref[Bytes] = Ref(b"")
  if raw_cstr_to_bytes(ptr, bound, out) == 0 {
    Some(out.val)
  } else {
    None
  }
}

///|
/// Copies a NUL-terminated C string at `ptr` (up to `max_len` bytes).
///
/// Returns `None` if `ptr == 0`. Negative `max_len` is clamped to `0`.
pub fn cstr_to_bytes(ptr : UInt64, max_len~ : Int32 = 65536) -> Bytes? {
  read_bounded_cstr(ptr, max_len)
}

///|
/// Copies a NUL-terminated C string at `ptr` (up to `max_len` bytes) and
/// decodes it as UTF-8.
///
/// Returns `None` if `ptr == 0`, or raises `@ffi.FfiError::InvalidUtf8`.
pub fn cstr_to_string(
  ptr : UInt64,
  max_len~ : Int32 = 65536,
) -> String? raise @ffi.FfiError {
  match read_bounded_cstr(ptr, max_len) {
    None => None
    Some(raw) => {
      let decoded = @utf8.decode(raw[:]) catch { _ => raise @ffi.InvalidUtf8 }
      Some(decoded)
    }
  }
}

///|
/// Copies a NUL-terminated C string at `ptr` (up to `max_len` bytes) and
/// decodes it as UTF-8, replacing invalid sequences with U+FFFD.
///
/// Returns `None` if `ptr == 0`.
pub fn cstr_to_string_lossy(ptr : UInt64, max_len~ : Int32 = 65536) -> String? {
  match read_bounded_cstr(ptr, max_len) {
    None => None
    Some(raw) => Some(@utf8.decode_lossy(raw[:]))
  }
}

///|
/// Returns the raw C `const char *` address of `s`'s NUL-terminated buffer.
///
/// The caller must keep `s` (or `s.as_bytes()`) alive via `keep_alive_bytes`
/// while C reads the pointer. Prefer `with_cstr_ptr` when possible.
pub fn cstr_ptr_of(s : @ffi.CString) -> UInt64 {
  raw_cstr_ptr(s.as_bytes())
}

///|
/// Passes `s`'s raw C `const char *` pointer to `f` and keeps the underlying
/// buffer alive until `f` returns or raises.
pub fn[R] with_cstr_ptr(s : @ffi.CString, f : (UInt64) -> R raise?) -> R raise? {
  let bytes = s.as_bytes()
  defer keep_alive_bytes(bytes)
  f(raw_cstr_ptr(bytes))
}
