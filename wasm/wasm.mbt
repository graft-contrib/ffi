///|
/// Opaque guest-side reference to a host-owned Wasm handle or table slot.
///
/// Uses `0` as the null sentinel.
#valtype
#derive(Eq, Hash, Debug)
struct HostRef {
  id : Int32
}

///|
/// Returns the null host reference (`0`).
pub fn HostRef::null() -> HostRef {
  { id: 0, }
}

///|
/// Wraps a raw host table index into a `HostRef`.
pub fn HostRef::from_raw(id : Int32) -> HostRef {
  { id, }
}

///|
/// Returns the raw integer host handle identifier.
pub fn HostRef::raw(self : HostRef) -> Int32 {
  self.id
}

///|
/// Returns `true` if `self` is the null host reference (`id == 0`).
pub fn HostRef::is_null(self : HostRef) -> Bool {
  self.id == 0
}

///|
/// Bounds-checked Wasm binary frame buffer supporting length-prefixed
/// byte/UTF-8 framing and `@repr.Fixed` records.
struct WasmBuf {
  data : Array[Byte]
  mut cursor : Int32
}

///|
fn WasmBuf::advance_read(
  self : WasmBuf,
  len : Int32,
) -> Int32 raise @ffi.FfiError {
  @ffi.check_range(self.cursor, len, self.data.length())
  let start = self.cursor
  self.cursor = start + len
  start
}

///|
/// Creates an empty growable `WasmBuf` with optional initial capacity hint.
pub fn WasmBuf::new(cap~ : Int32 = 256) -> WasmBuf {
  let initial = if cap < 0 { 0 } else { cap }
  { data: Array(capacity=initial), cursor: 0, }
}

///|
/// Creates a `WasmBuf` initialized from existing frame bytes with read cursor at `0`.
pub fn WasmBuf::from_bytes(bytes : Bytes) -> WasmBuf {
  let n = bytes.length()
  let arr : Array[Byte] = Array(capacity=n)
  for i in 0..<n {
    arr.push(bytes[i])
  }
  { data: arr, cursor: 0, }
}

///|
/// Returns the total byte length currently stored in `self`.
pub fn WasmBuf::length(self : WasmBuf) -> Int32 {
  self.data.length()
}

///|
/// Returns the current read cursor offset in bytes.
pub fn WasmBuf::pos(self : WasmBuf) -> Int32 {
  self.cursor
}

///|
/// Returns the number of unread bytes remaining from `pos()` to `length()`.
pub fn WasmBuf::remaining(self : WasmBuf) -> Int32 {
  self.data.length() - self.cursor
}

///|
/// Resets the read cursor back to byte offset `0`.
pub fn WasmBuf::reset_pos(self : WasmBuf) -> Unit {
  self.cursor = 0
}

///|
/// Copies the full buffer contents into an immutable `Bytes`.
pub fn WasmBuf::to_bytes(self : WasmBuf) -> Bytes {
  let n = self.data.length()
  let arr = FixedArray::make(n, b'\x00')
  for i in 0..<n {
    arr[i] = self.data[i]
  }
  arr.unsafe_reinterpret_as_bytes()
}

///|
fn WasmBuf::push_raw_bytes(self : WasmBuf, src : Bytes) -> Unit {
  for i in 0..<src.length() {
    self.data.push(src[i])
  }
}

///|
fn WasmBuf::read_raw_slice(
  self : WasmBuf,
  len : Int32,
) -> Bytes raise @ffi.FfiError {
  let start = self.advance_read(len)
  let out = FixedArray::make(len, b'\x00')
  for i in 0..<len {
    out[i] = self.data[start + i]
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// Appends a little-endian `UInt32`.
pub fn WasmBuf::write_u32(self : WasmBuf, v : UInt32) -> Unit {
  self.data.push((v & 0xFFU).to_byte())
  self.data.push(((v >> 8) & 0xFFU).to_byte())
  self.data.push(((v >> 16) & 0xFFU).to_byte())
  self.data.push(((v >> 24) & 0xFFU).to_byte())
}

///|
/// Reads a little-endian `UInt32` at the current cursor.
pub fn WasmBuf::read_u32(self : WasmBuf) -> UInt32 raise @ffi.FfiError {
  let i = self.advance_read(4)
  let b0 = self.data[i].to_uint()
  let b1 = self.data[i + 1].to_uint()
  let b2 = self.data[i + 2].to_uint()
  let b3 = self.data[i + 3].to_uint()
  b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

///|
/// Appends a little-endian `Int32`.
pub fn WasmBuf::write_i32(self : WasmBuf, v : Int32) -> Unit {
  self.write_u32(v.reinterpret_as_uint())
}

///|
/// Reads a little-endian `Int32` at the current cursor.
pub fn WasmBuf::read_i32(self : WasmBuf) -> Int32 raise @ffi.FfiError {
  self.read_u32().reinterpret_as_int()
}

///|
/// Appends a little-endian `UInt64`.
pub fn WasmBuf::write_u64(self : WasmBuf, v : UInt64) -> Unit {
  self.write_u32((v & 0xFFFF_FFFFUL).to_uint())
  self.write_u32(((v >> 32) & 0xFFFF_FFFFUL).to_uint())
}

///|
/// Reads a little-endian `UInt64` at the current cursor.
pub fn WasmBuf::read_u64(self : WasmBuf) -> UInt64 raise @ffi.FfiError {
  let lo = self.read_u32().to_uint64()
  let hi = self.read_u32().to_uint64()
  lo | (hi << 32)
}

///|
/// Appends a little-endian IEEE-754 `Double`.
pub fn WasmBuf::write_f64(self : WasmBuf, v : Double) -> Unit {
  self.write_u64(v.reinterpret_as_uint64())
}

///|
/// Reads a little-endian IEEE-754 `Double` at the current cursor.
pub fn WasmBuf::read_f64(self : WasmBuf) -> Double raise @ffi.FfiError {
  self.read_u64().reinterpret_as_double()
}

///|
/// Appends a `@repr.Fixed` value in its fixed binary layout.
pub fn[T : @repr.Fixed] WasmBuf::write_fixed(
  self : WasmBuf,
  value : T,
) -> Unit raise @ffi.FfiError {
  let encoded = @repr.encode_fixed_bytes(value) catch {
    _ => raise @ffi.InvalidData("failed to encode fixed value")
  }
  self.push_raw_bytes(encoded)
}

///|
/// Reads a `@repr.Fixed` value from the current cursor.
pub fn[T : @repr.Fixed] WasmBuf::read_fixed(
  self : WasmBuf,
) -> T raise @ffi.FfiError {
  let size = (@repr.Type : @repr.Type[T]).layout().size()
  let slice = self.read_raw_slice(size)
  @repr.decode_fixed_bytes_exact(slice) catch {
    _ => raise @ffi.InvalidData("failed to decode fixed value")
  }
}

///|
/// Appends a `u32` little-endian length prefix followed by `bytes`.
pub fn WasmBuf::write_bytes(self : WasmBuf, bytes : Bytes) -> Unit {
  self.write_u32(bytes.length().reinterpret_as_uint())
  self.push_raw_bytes(bytes)
}

///|
/// Reads a `u32` length-prefixed byte slice.
pub fn WasmBuf::read_bytes(self : WasmBuf) -> Bytes raise @ffi.FfiError {
  let raw_len = self.read_u32()
  if raw_len > 0x7FFF_FFFFU {
    raise @ffi.OutOfBounds(
      offset=self.cursor,
      len=0x7FFF_FFFF,
      cap=self.data.length(),
    )
  }
  self.read_raw_slice(raw_len.reinterpret_as_int())
}

///|
fn validate_utf16_scalars(s : String) -> Unit raise @ffi.FfiError {
  let len = s.length()
  let mut i = 0
  while i < len {
    let cu = s.code_unit_at(i).to_int()
    if cu >= 0xD800 && cu <= 0xDBFF {
      if i + 1 >= len {
        raise @ffi.InvalidUtf8
      }
      let lo = s.code_unit_at(i + 1).to_int()
      if lo < 0xDC00 || lo > 0xDFFF {
        raise @ffi.InvalidUtf8
      }
      i += 2
    } else if cu >= 0xDC00 && cu <= 0xDFFF {
      raise @ffi.InvalidUtf8
    } else {
      i += 1
    }
  }
}

///|
/// Appends a `u32` length-prefixed UTF-8 string.
///
/// Raises `@ffi.FfiError::InvalidUtf8` if `s` contains unpaired UTF-16 surrogates.
pub fn WasmBuf::write_string(
  self : WasmBuf,
  s : String,
) -> Unit raise @ffi.FfiError {
  validate_utf16_scalars(s)
  let encoded = @utf8.encode(s)
  self.write_bytes(encoded)
}

///|
/// Reads a `u32` length-prefixed UTF-8 string.
///
/// Raises `@ffi.FfiError::OutOfBounds` on truncation and
/// `@ffi.FfiError::InvalidUtf8` on malformed UTF-8.
pub fn WasmBuf::read_string(self : WasmBuf) -> String raise @ffi.FfiError {
  let raw = self.read_bytes()
  @utf8.decode(raw[:]) catch {
    _ => raise @ffi.InvalidUtf8
  }
}

///|
/// Reads a `u32` length-prefixed string, replacing invalid UTF-8 with U+FFFD.
pub fn WasmBuf::read_string_lossy(self : WasmBuf) -> String raise @ffi.FfiError {
  let raw = self.read_bytes()
  @utf8.decode_lossy(raw[:])
}

///|
/// Wraps `payload` in a 4-byte little-endian length-prefixed frame.
pub fn encode_frame(payload : Bytes) -> Bytes {
  let buf = WasmBuf::new(cap=payload.length() + 4)
  buf.write_bytes(payload)
  buf.to_bytes()
}

///|
/// Unwraps a 4-byte little-endian length-prefixed frame, raising
/// `@ffi.FfiError::OutOfBounds` if truncated or followed by trailing bytes.
pub fn decode_frame(frame : Bytes) -> Bytes raise @ffi.FfiError {
  let buf = WasmBuf::from_bytes(frame)
  let payload = buf.read_bytes()
  if buf.remaining() != 0 {
    raise @ffi.OutOfBounds(
      offset=buf.pos(),
      len=buf.remaining(),
      cap=buf.length(),
    )
  }
  payload
}
