///|
/// Errors raised by FFI boundary checks, string conversion, handle lifecycle,
/// and foreign calls.
#derive(Eq, Debug)
pub(all) suberror FfiError {
  InteriorNul(Int32)
  OutOfBounds(offset~ : Int32, len~ : Int32, cap~ : Int32)
  NullPointer(String)
  OsError(Int32)
  InvalidUtf8
  ClosedHandle(String)
  TypeMismatch(String)
  InvalidData(String)
}
