///|
/// Opaque wrapper around a JavaScript runtime value.
struct JsVal(RawJsVal)

///|
fn[T] raise_js_mismatch(v : JsVal, expected : String) -> T raise @ffi.FfiError {
  raise @ffi.TypeMismatch("expected \{expected}, got \{v.type_of()}")
}

///|
/// Returns the JS `null` value.
pub fn JsVal::null() -> JsVal {
  JsVal(js_null())
}

///|
/// Returns the JS `undefined` value.
pub fn JsVal::undefined() -> JsVal {
  JsVal(js_undefined())
}

///|
/// Returns `true` if `self === null`.
pub fn JsVal::is_null(self : JsVal) -> Bool {
  js_is_null(self.0)
}

///|
/// Returns `true` if `self === undefined`.
pub fn JsVal::is_undefined(self : JsVal) -> Bool {
  js_is_undefined(self.0)
}

///|
/// Returns `true` if `self === null || self === undefined`.
pub fn JsVal::is_nullish(self : JsVal) -> Bool {
  js_is_nullish(self.0)
}

///|
/// Returns `true` if `self` is a non-null JS object or function.
pub fn JsVal::is_object(self : JsVal) -> Bool {
  js_is_object_like(self.0)
}

///|
/// Returns `true` if `Array.isArray(self)`.
pub fn JsVal::is_array(self : JsVal) -> Bool {
  js_is_array(self.0)
}

///|
/// Returns the JS type tag (`"null"`, `"undefined"`, `"boolean"`, `"number"`,
/// `"string"`, `"object"`, `"function"`, `"symbol"`, `"bigint"`).
pub fn JsVal::type_of(self : JsVal) -> String {
  js_type_of(self.0)
}

///|
/// Returns JavaScript strict equality (`self === other`).
pub fn JsVal::strict_eq(self : JsVal, other : JsVal) -> Bool {
  js_strict_eq(self.0, other.0)
}

///|
/// Boxes a MoonBit `Bool` into a JS boolean.
pub fn JsVal::from_bool(b : Bool) -> JsVal {
  JsVal(js_from_bool(b))
}

///|
/// Extracts a `Bool` if `typeof self === "boolean"`.
pub fn JsVal::as_bool(self : JsVal) -> Bool? {
  if js_is_bool(self.0) {
    Some(js_unsafe_as_bool(self.0))
  } else {
    None
  }
}

///|
/// Boxes a MoonBit `Int32` into a JS number.
pub fn JsVal::from_i32(n : Int32) -> JsVal {
  JsVal(js_from_i32(n))
}

///|
/// Extracts an `Int32` if `self` is an integer JS number in signed 32-bit range.
pub fn JsVal::as_i32(self : JsVal) -> Int32? {
  if js_is_i32(self.0) {
    Some(js_unsafe_as_i32(self.0))
  } else {
    None
  }
}

///|
/// Boxes a MoonBit `Double` into a JS number.
pub fn JsVal::from_f64(n : Double) -> JsVal {
  JsVal(js_from_f64(n))
}

///|
/// Extracts a `Double` if `typeof self === "number"`.
pub fn JsVal::as_f64(self : JsVal) -> Double? {
  if js_is_number(self.0) {
    Some(js_unsafe_as_f64(self.0))
  } else {
    None
  }
}

///|
/// Boxes a MoonBit `String` into a JS string.
pub fn JsVal::from_string(s : String) -> JsVal {
  JsVal(js_from_string(s))
}

///|
/// Extracts a `String` if `typeof self === "string"`.
pub fn JsVal::as_string(self : JsVal) -> String? {
  if js_is_string(self.0) {
    Some(js_unsafe_as_string(self.0))
  } else {
    None
  }
}

///|
/// Allocates an empty plain JS object `{}`.
pub fn JsVal::new_object() -> JsVal {
  JsVal(js_new_object())
}

///|
/// Reads property `key` from `self` (returns `undefined` if `self` is nullish).
pub fn JsVal::get_prop(self : JsVal, key : String) -> JsVal {
  JsVal(js_get_prop(self.0, key))
}

///|
/// Sets property `key` on `self` to `val`.
pub fn JsVal::set_prop(self : JsVal, key : String, val : JsVal) -> Unit {
  js_set_prop(self.0, key, val.0)
}

///|
/// Returns `true` if `self` has own property `key`.
pub fn JsVal::has_prop(self : JsVal, key : String) -> Bool {
  js_has_prop(self.0, key)
}

///|
/// Allocates an empty JS array `[]`.
pub fn JsVal::new_array() -> JsVal {
  JsVal(js_new_array())
}

///|
/// Returns the length of a JS array (`0` if `self` is not an array).
pub fn JsVal::array_len(self : JsVal) -> Int32 {
  js_array_len(self.0)
}

///|
/// Reads element `idx` from a JS array (`undefined` if out of bounds).
pub fn JsVal::array_get(self : JsVal, idx : Int32) -> JsVal {
  JsVal(js_array_get(self.0, idx))
}

///|
/// Appends `val` to a JS array.
pub fn JsVal::array_push(self : JsVal, val : JsVal) -> Unit {
  js_array_push(self.0, val.0)
}

///|
/// Serializes `self` via `JSON.stringify`, raising `@ffi.FfiError::InvalidData`
/// if serialization fails or produces `undefined`.
pub fn JsVal::to_json(self : JsVal) -> String raise @ffi.FfiError {
  let res = JsVal(js_try_to_json(self.0))
  match res.as_string() {
    Some(s) => s
    None => raise @ffi.InvalidData("JSON.stringify failed")
  }
}

///|
/// Parses a JSON string via `JSON.parse`, raising `@ffi.FfiError::InvalidData`
/// on syntax errors.
pub fn JsVal::from_json(json : String) -> JsVal raise @ffi.FfiError {
  let box = JsVal(js_try_from_json(json))
  if box.get_prop("ok").as_bool() is Some(true) {
    box.get_prop("val")
  } else {
    raise @ffi.InvalidData("JSON.parse failed")
  }
}

///|
/// Returns a shallow clone of a JS object (`Object.assign({}, self)`) or array
/// (`self.slice()`), returning primitives and nullish values unchanged.
pub fn JsVal::shallow_clone(self : JsVal) -> JsVal {
  JsVal(js_shallow_clone(self.0))
}

///|
/// Calls `self[name](...args)` on a JS object.
///
/// Raises `@ffi.FfiError::TypeMismatch` if `self` is nullish or `self[name]`
/// is not callable, and `@ffi.FfiError::InvalidData` if the call throws.
pub fn JsVal::call_method(
  self : JsVal,
  name : String,
  args : Array[JsVal],
) -> JsVal raise @ffi.FfiError {
  let js_args = JsVal::new_array()
  for a in args {
    js_args.array_push(a)
  }
  let box = JsVal(js_call_method(self.0, name, js_args.0))
  if box.get_prop("ok").as_bool() is Some(true) {
    box.get_prop("val")
  } else {
    let kind = box.get_prop("kind").as_string().unwrap_or("err")
    let msg = box.get_prop("msg").as_string().unwrap_or("JS method call failed")
    if kind == "type" {
      raise @ffi.TypeMismatch(msg)
    } else {
      raise @ffi.InvalidData(msg)
    }
  }
}

///|
/// Converts MoonBit values to and from `JsVal`.
pub(open) trait JsCodec {
  fn to_js(Self) -> JsVal
  fn from_js(JsVal) -> Self raise @ffi.FfiError
}

///|
pub impl JsCodec for Unit with fn to_js(_) {
  JsVal::undefined()
}

///|
pub impl JsCodec for Unit with fn from_js(v) {
  if v.is_nullish() {
    ()
  } else {
    raise_js_mismatch(v, "undefined or null for Unit")
  }
}

///|
pub impl JsCodec for Bool with fn to_js(self) {
  JsVal::from_bool(self)
}

///|
pub impl JsCodec for Bool with fn from_js(v) {
  match v.as_bool() {
    Some(b) => b
    None => raise_js_mismatch(v, "JS boolean")
  }
}

///|
pub impl JsCodec for Int32 with fn to_js(self) {
  JsVal::from_i32(self)
}

///|
pub impl JsCodec for Int32 with fn from_js(v) {
  match v.as_i32() {
    Some(n) => n
    None => raise_js_mismatch(v, "JS int32")
  }
}

///|
pub impl JsCodec for Double with fn to_js(self) {
  JsVal::from_f64(self)
}

///|
pub impl JsCodec for Double with fn from_js(v) {
  match v.as_f64() {
    Some(n) => n
    None => raise_js_mismatch(v, "JS number")
  }
}

///|
pub impl JsCodec for String with fn to_js(self) {
  JsVal::from_string(self)
}

///|
pub impl JsCodec for String with fn from_js(v) {
  match v.as_string() {
    Some(s) => s
    None => raise_js_mismatch(v, "JS string")
  }
}

///|
pub impl JsCodec for JsVal with fn to_js(self) {
  self
}

///|
pub impl JsCodec for JsVal with fn from_js(v) {
  v
}

///|
pub impl[T : JsCodec] JsCodec for T? with fn to_js(self) {
  match self {
    None => JsVal::null()
    Some(x) => T::to_js(x)
  }
}

///|
pub impl[T : JsCodec] JsCodec for T? with fn from_js(v) {
  if v.is_nullish() {
    None
  } else {
    Some(T::from_js(v))
  }
}

///|
pub impl[T : JsCodec] JsCodec for Array[T] with fn to_js(self) {
  let arr = JsVal::new_array()
  for x in self {
    arr.array_push(T::to_js(x))
  }
  arr
}

///|
pub impl[T : JsCodec] JsCodec for Array[T] with fn from_js(v) {
  if !v.is_array() {
    raise_js_mismatch(v, "JS array")
  }
  let n = v.array_len()
  let out : Array[T] = Array(capacity=n)
  for i in 0..<n {
    out.push(T::from_js(v.array_get(i)))
  }
  out
}
