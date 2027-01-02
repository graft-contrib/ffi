///|
/// Checks that `[offset, offset + len)` lies within `[0, cap)` without `Int32`
/// overflow.
///
/// Raises `FfiError::OutOfBounds` if any argument is negative or the range
/// exceeds `cap`.
pub fn check_range(
  offset : Int32,
  len : Int32,
  cap : Int32,
) -> Unit raise FfiError {
  if offset < 0 || len < 0 || cap < 0 {
    raise OutOfBounds(offset~, len~, cap~)
  }
  if offset.to_int64() + len.to_int64() > cap.to_int64() {
    raise OutOfBounds(offset~, len~, cap~)
  }
}

///|
/// Checks that `count` elements of `elem_bytes` bytes starting at `offset` fit
/// within `cap_bytes`, returning `count * elem_bytes`.
///
/// Raises `FfiError::OutOfBounds` if `offset < 0`, `count < 0`,
/// `elem_bytes <= 0`, `cap_bytes < 0`, the total overflows `Int32`, or the end
/// offset exceeds `cap_bytes`.
pub fn check_elem_range(
  offset : Int32,
  count : Int32,
  elem_bytes : Int32,
  cap_bytes : Int32,
) -> Int32 raise FfiError {
  if offset < 0 || count < 0 || elem_bytes <= 0 || cap_bytes < 0 {
    raise OutOfBounds(offset~, len=count, cap=cap_bytes)
  }
  let total_64 = count.to_int64() * elem_bytes.to_int64()
  if total_64 > 0x7FFF_FFFFL {
    raise OutOfBounds(offset~, len=0x7FFF_FFFF, cap=cap_bytes)
  }
  let total = total_64.to_int()
  check_range(offset, total, cap_bytes)
  total
}
