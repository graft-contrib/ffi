# ffi

English | [简体中文](README.zh-CN.md)

Multi-target FFI helpers for C, JS, and Wasm boundaries in MoonBit. Works with standard MoonBit; optional Graft macros and typed row boundaries live in `ffi/macros` and `ffi/*/row`.

## Contents

- [Install](#install)
- [Packages](#packages)
- [Macros](#macros)
- [C Row](#c-row)
- [JS & Wasm](#js--wasm)
- [Pure MoonBit](#pure-moonbit)
- [CLI](#cli)

## Install

```bash
moon add graft-contrib/ffi
```

Importing `"graft-contrib/ffi"` in `moon.pkg` automatically exports the `@ffi` macros via `export_macros = "./macros"`. To bind only the macro package without importing `graft-contrib/ffi`:

```text
uses {
  "graft-contrib/ffi/macros" @ffi,
}
```

## Packages

| Package | Targets | Contents |
|---|---|---|
| `graft-contrib/ffi` | all | `FfiError`, NUL-checked `CString`, range checks, `defer`-backed `with_resource` |
| `ffi/c` | native | C `errno`, null checks, bounded C-string decoding, `keep_alive` / `with_cstr_ptr` |
| `ffi/js` | js | Unboxed `JsVal`, object/array/JSON/method helpers, `JsCodec` |
| `ffi/wasm` | wasm+wasm-gc | `HostRef`, bounds-checked `WasmBuf`, length-prefixed framing |
| `ffi/macros` | all | `@ffi.bitflags!`, `@ffi.wrap!`, `#@ffi.handle`, `#@ffi.c_enum`, `#@ffi.c_struct`, `#@ffi.js_object` |
| `ffi/c/row` | native | Compile-time C11 layout checks, static-offset codecs, typed foreign calls |
| `ffi/js/row` | js | Named-tuple and struct marshaling for JS plain objects and method calls |
| `ffi/wasm/row` | wasm+wasm-gc | Packed row and struct framing for Wasm boundaries |
| `ffi/cli` | native | Separate CLI module (`graft-contrib/ffi_cli`): `gen-header` and `audit` |

## Macros

```gmbt
const OpenFlags = @ffi.bitflags! {
  repr = u32;
  READ = 0x01;
  WRITE = 0x02;
}

#derive(Eq, Debug)
#@ffi.c_enum(start=0)
priv enum SeekWhence {
  Set
  Cur
  End
}

#derive(Eq, Debug)
#@ffi.c_struct(size=16, align=8)
priv struct PacketHeader {
  kind : Byte
  stamp : UInt64
}

let rw = OpenFlags::read().union(OpenFlags::write())   // raw = 0x03U
let whence = SeekWhence::End.to_c_int()                // 2
let size = PacketHeader::c_size()                      // 16
let stamp_off = PacketHeader::c_offset_stamp()         // 8
```

## C Row

`ffi/c/row` verifies C11 size and alignment at compile time, reads fields at static offsets, and pins temporary C buffers across foreign calls with `CallArena` and `using (rule : StatusRule)`:

```gmbt
#derive(Eq, Debug)
pub(all) struct PollEvent {
  tag : Byte
  fd : Int32
  flags : UInt16
  userdata : UInt64
  active : Bool
}

@c_row.check_layout[PollEvent, 32, 8]()
let raw = @c_row.encode_struct(PollEvent::{
  tag: b'\x01',
  fd: 7,
  flags: 3,
  userdata: 42UL,
  active: true,
})
let fd = @c_row.read_struct_field[PollEvent, "fd"](raw)   // 7
let ev : PollEvent = @c_row.decode_struct(raw)

given _rule : @c_row.StatusRule = @c_row.Errno
let handle : UInt64 = @c_row.call_out(c_open_handle, ("/tmp/app.sock", true), 0UL)
```

## JS & Wasm

```gmbt
// JS plain object marshaling and typed method calls (`ffi/js/row`)
let js_obj = @js_row.struct_to_js(point)
let back : Point = @js_row.struct_from_js(js_obj)
let sum : Int32 = @js_row.call_method(calc, "add", (10, 32))

// Packed struct framing (`ffi/wasm/row`)
@wasm_row.check_size[Point, 8]()
let frame = @wasm_row.pack_struct(point)
let decoded : Point = @wasm_row.unpack_struct(frame)
```

## Pure MoonBit

The core and target packages (`ffi`, `ffi/c`, `ffi/js`, `ffi/wasm`) enforce `mbt_compat = "strict"` and work directly in standard `.mbt` with zero Graft dependency:

```mbt nocheck
let path = @ffi.CString::from_string("/tmp/app.sock")
let bytes = path.as_bytes()                  // trailing NUL byte included

@ffi.check_range(4, 8, 16)
let end = @ffi.check_elem_range(0, 4, 8, 32) // 32

let value = @ffi.with_resource(
  fn() { open_fd() },
  fn(fd) { close_fd(fd) },
  fn(fd) { read_header(fd) },
)
```

## CLI

Generate or verify a C11 `stub_abi.h` header from `extern "c"` declarations and run static safety checks (`F001`–`F008`):

```bash
moon run --directory cli --target native . -- gen-header --dir c --prefix mbt_ffi_ --out c/stub_abi.h --check
moon run --directory cli --target native . -- audit --dir c --strict
```
