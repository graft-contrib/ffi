///|
/// NUL-terminated byte string with no interior NUL bytes.
///
/// `as_bytes()` always includes a trailing `0x00` byte; `byte_length()`
/// returns the payload length excluding that terminator.
#derive(Eq, Debug)
struct CString {
  bytes : Bytes
  byte_len : Int32
}

///|
fn validate_no_unpaired_surrogates(s : String) -> Unit raise FfiError {
  let len = s.length()
  let mut i : Int32 = 0
  while i < len {
    let cu = s.code_unit_at(i).to_int()
    if cu >= 0xD800 && cu <= 0xDBFF {
      if i + 1 >= len {
        raise InvalidUtf8
      }
      let lo = s.code_unit_at(i + 1).to_int()
      if lo < 0xDC00 || lo > 0xDFFF {
        raise InvalidUtf8
      }
      i += 2
    } else if cu >= 0xDC00 && cu <= 0xDFFF {
      raise InvalidUtf8
    } else {
      i += 1
    }
  }
}

///|
fn find_nul_byte(bytes : Bytes) -> Int32? {
  for i in 0..<bytes.length() {
    if bytes[i] == b'\x00' {
      return Some(i)
    }
  }
  None
}

///|
fn append_nul_terminator(src : Bytes) -> Bytes {
  let len = src.length()
  let buf = FixedArray::make(len + 1, b'\x00')
  for i in 0..<len {
    buf[i] = src[i]
  }
  buf.unsafe_reinterpret_as_bytes()
}

///|
/// Encodes `s` as UTF-8 and wraps it as a NUL-terminated `CString`.
///
/// Raises `FfiError::InvalidUtf8` on unpaired UTF-16 surrogates, and
/// `FfiError::InteriorNul(pos)` if `s` contains `\u{0}`.
pub fn CString::from_string(s : String) -> CString raise FfiError {
  validate_no_unpaired_surrogates(s)
  let encoded = @utf8.encode(s)
  if find_nul_byte(encoded) is Some(pos) {
    raise InteriorNul(pos)
  }
  { bytes: append_nul_terminator(encoded), byte_len: encoded.length(), }
}

///|
/// Wraps raw payload bytes (without trailing NUL) into a NUL-terminated
/// `CString`.
///
/// Raises `FfiError::InteriorNul(pos)` if any byte in `bytes` is `0x00`.
/// Non-UTF-8 byte sequences (such as raw POSIX paths) are accepted and can be
/// decoded with `to_string()` or `to_string_lossy()`.
pub fn CString::from_bytes(bytes : Bytes) -> CString raise FfiError {
  if find_nul_byte(bytes) is Some(pos) {
    raise InteriorNul(pos)
  }
  { bytes: append_nul_terminator(bytes), byte_len: bytes.length(), }
}

///|
/// Returns the underlying NUL-terminated `Bytes` buffer (`byte_length() + 1`
/// bytes, ending in `0x00`).
pub fn CString::as_bytes(self : CString) -> Bytes {
  self.bytes
}

///|
/// Returns the payload byte length excluding the trailing NUL byte.
pub fn CString::byte_length(self : CString) -> Int32 {
  self.byte_len
}

///|
/// Decodes the payload as UTF-8, raising `FfiError::InvalidUtf8` if invalid.
pub fn CString::to_string(self : CString) -> String raise FfiError {
  @utf8.decode(self.bytes[0:self.byte_len]) catch {
    _ => raise InvalidUtf8
  }
}

///|
/// Decodes the payload as UTF-8, replacing invalid sequences with U+FFFD.
pub fn CString::to_string_lossy(self : CString) -> String {
  @utf8.decode_lossy(self.bytes[0:self.byte_len])
}
