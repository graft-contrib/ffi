///|
#external
priv type RawJsVal

///|
extern "js" fn js_null() -> RawJsVal =
  #| () => null

///|
extern "js" fn js_undefined() -> RawJsVal =
  #| () => undefined

///|
extern "js" fn js_is_null(v : RawJsVal) -> Bool =
  #| (v) => v === null

///|
extern "js" fn js_is_undefined(v : RawJsVal) -> Bool =
  #| (v) => v === undefined

///|
extern "js" fn js_is_nullish(v : RawJsVal) -> Bool =
  #| (v) => v === null || v === undefined

///|
extern "js" fn js_type_of(v : RawJsVal) -> String =
  #| (v) => (v === null ? "null" : typeof v)

///|
extern "js" fn js_strict_eq(a : RawJsVal, b : RawJsVal) -> Bool =
  #| (a, b) => a === b

///|
extern "js" fn js_from_bool(b : Bool) -> RawJsVal =
  #| (b) => Boolean(b)

///|
extern "js" fn js_is_bool(v : RawJsVal) -> Bool =
  #| (v) => typeof v === "boolean"

///|
extern "js" fn js_unsafe_as_bool(v : RawJsVal) -> Bool =
  #| (v) => Boolean(v)

///|
extern "js" fn js_from_i32(n : Int32) -> RawJsVal =
  #| (n) => n | 0

///|
extern "js" fn js_is_i32(v : RawJsVal) -> Bool =
  #| (v) => typeof v === "number" && Number.isInteger(v) && v >= -2147483648 && v <= 2147483647

///|
extern "js" fn js_unsafe_as_i32(v : RawJsVal) -> Int32 =
  #| (v) => v | 0

///|
extern "js" fn js_from_f64(n : Double) -> RawJsVal =
  #| (n) => n

///|
extern "js" fn js_is_number(v : RawJsVal) -> Bool =
  #| (v) => typeof v === "number"

///|
extern "js" fn js_unsafe_as_f64(v : RawJsVal) -> Double =
  #| (v) => Number(v)

///|
extern "js" fn js_from_string(s : String) -> RawJsVal =
  #| (s) => s

///|
extern "js" fn js_is_string(v : RawJsVal) -> Bool =
  #| (v) => typeof v === "string"

///|
extern "js" fn js_unsafe_as_string(v : RawJsVal) -> String =
  #| (v) => String(v)

///|
extern "js" fn js_new_object() -> RawJsVal =
  #| () => ({})

///|
extern "js" fn js_is_object_like(v : RawJsVal) -> Bool =
  #| (v) => v !== null && (typeof v === "object" || typeof v === "function")

///|
extern "js" fn js_get_prop(obj : RawJsVal, key : String) -> RawJsVal =
  #| (obj, key) => (obj === null || obj === undefined ? undefined : obj[key])

///|
extern "js" fn js_set_prop(
  obj : RawJsVal,
  key : String,
  val : RawJsVal,
) -> Unit =
  #| (obj, key, val) => { if (obj !== null && obj !== undefined) { obj[key] = val; } }

///|
extern "js" fn js_has_prop(obj : RawJsVal, key : String) -> Bool =
  #| (obj, key) => (obj !== null && (typeof obj === "object" || typeof obj === "function") && Object.prototype.hasOwnProperty.call(obj, key))

///|
extern "js" fn js_new_array() -> RawJsVal =
  #| () => []

///|
extern "js" fn js_is_array(v : RawJsVal) -> Bool =
  #| (v) => Array.isArray(v)

///|
extern "js" fn js_array_len(arr : RawJsVal) -> Int32 =
  #| (arr) => (Array.isArray(arr) ? arr.length | 0 : 0)

///|
extern "js" fn js_array_get(arr : RawJsVal, idx : Int32) -> RawJsVal =
  #| (arr, idx) => (Array.isArray(arr) && idx >= 0 && idx < arr.length ? arr[idx] : undefined)

///|
extern "js" fn js_array_push(arr : RawJsVal, val : RawJsVal) -> Unit =
  #| (arr, val) => { if (Array.isArray(arr)) { arr.push(val); } }

///|
extern "js" fn js_try_to_json(v : RawJsVal) -> RawJsVal =
  #| (v) => { try { const s = JSON.stringify(v); return typeof s === "string" ? s : null; } catch (_) { return null; } }

///|
extern "js" fn js_try_from_json(s : String) -> RawJsVal =
  #| (s) => { try { return { ok: true, val: JSON.parse(s) }; } catch (_) { return { ok: false, val: null }; } }

///|
extern "js" fn js_shallow_clone(val : RawJsVal) -> RawJsVal =
  #| (v) => (v !== null && typeof v === "object" ? (Array.isArray(v) ? v.slice() : Object.assign({}, v)) : v)

///|
extern "js" fn js_call_method(
  obj : RawJsVal,
  name : String,
  args : RawJsVal,
) -> RawJsVal =
  #| (obj, name, args) => {
  #|   if (obj === null || obj === undefined) {
  #|     return { ok: false, kind: "type", msg: "cannot call method '" + name + "' on " + String(obj) };
  #|   }
  #|   const fn = obj[name];
  #|   if (typeof fn !== "function") {
  #|     return { ok: false, kind: "type", msg: "property '" + name + "' is not a function (got " + (fn === null ? "null" : typeof fn) + ")" };
  #|   }
  #|   try {
  #|     return { ok: true, val: fn.apply(obj, args) };
  #|   } catch (err) {
  #|     const msg = err && err.message ? String(err.message) : String(err);
  #|     return { ok: false, kind: "err", msg };
  #|   }
  #| }
