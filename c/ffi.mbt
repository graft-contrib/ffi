///|
#borrow(buf)
extern "c" fn raw_keep_alive_bytes(buf : Bytes) -> Unit = "mbt_ffi_keep_alive_bytes"

///|
#borrow(buf)
extern "c" fn raw_keep_alive_fixed_bytes(buf : FixedArray[Byte]) -> Unit = "mbt_ffi_keep_alive_fixed_bytes"

///|
#borrow(s)
extern "c" fn raw_keep_alive_string(s : String) -> Unit = "mbt_ffi_keep_alive_string"

///|
extern "c" fn raw_compiler_fence() -> Unit = "mbt_ffi_compiler_fence"

///|
extern "c" fn raw_read_errno() -> Int32 = "mbt_ffi_read_errno"

///|
extern "c" fn raw_set_errno(code : Int32) -> Unit = "mbt_ffi_set_errno"

///|
#borrow(out)
extern "c" fn raw_cstr_to_bytes(
  ptr : UInt64,
  max_len : Int32,
  out : Ref[Bytes],
) -> Int32 = "mbt_ffi_cstr_to_bytes"

///|
#borrow(buf)
extern "c" fn raw_cstr_ptr(buf : Bytes) -> UInt64 = "mbt_ffi_cstr_ptr"
