# ffi/macros

Pure all-target `graft/vm` compile-time macros for safe C and JS FFI boilerplate. Lowers 1:1 into nominal `.mbt` with zero runtime dependency on `graft`.

## Enable

Importing `"graft-contrib/ffi"` in `moon.pkg` automatically exports `@ffi` macros via `export_macros = "./macros"`. To bind `ffi/macros` standalone in `graft.pkg`:

```text
uses {
  "graft-contrib/ffi/macros" @ffi,
}
```

## Surface

| Macro | Purpose |
|---|---|
| `@ffi.bitflags!` / `#@ffi.bitflags` | `#valtype` `#derive(Eq, Hash, Debug)` bitmask struct with `empty`, `all`, `from_raw`, `from_bits_truncate`, `raw`, `is_empty`, `contains`, `intersects`, `union`, `intersection`, `difference`, and per-flag helpers (`\|` expressions supported) |
| `#@ffi.c_enum` | C11 `int32_t` discriminant codecs (`to_c_int`, `try_from_c_int`, `from_c_int`, `c_variant_count`), rejecting payload variants (`F006`) and unknown option keys |
| `#@ffi.c_struct` | Compile-time C11 `size` / `align` / field-offset checks (`c_size`, `c_align`, `c_offset_<field>`), rejecting GC-managed fields (`F006`) |
| `#@ffi.handle` | Idempotent `close()`, `is_closed()`, optional `require_open()`, and `defer`-backed `with_<name>` cleanup helper |
| `@ffi.wrap!` | Safe `extern "c"` wrapper enforcing `F001`–`F003`, NUL-checked `CString`, `keep_alive` barriers, `Ref` out-params, and `errno` / status error mapping |
| `#@ffi.js_object` | Typed `JsVal` field getters/setters, object codecs, and `JsCodec` impl (`@rename` supported) |

## Example

```gmbt
const OpenFlags = @ffi.bitflags! {
  repr = u32;
  READ = 0x01;
  WRITE = 0x02;
  RDWR = READ | WRITE;
}

#@ffi.handle(close="raw_close", field="raw", checked="true")
priv struct NativeFile {
  raw : UInt64
  mut closed : Bool
}

const open_file = @ffi.wrap! {
  target = "mbt_raw_open";
  cstr = "path";
  out = "handle";
  placeholder = "0UL";
  err = "errno";
  (path : String, flags : UInt32) -> UInt64
}
```
