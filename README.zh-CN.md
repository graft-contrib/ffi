# ffi

[English](README.md) | 简体中文

面向 MoonBit 的多目标（C、JS、Wasm）FFI 边界工具库。支持标准 MoonBit 直接使用；可选的 Graft macro 与类型化 Row 扩展位于 `ffi/macros` 与 `ffi/*/row`。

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

在 `moon.pkg` 中导入 `"graft-contrib/ffi"` 即通过 `export_macros = "./macros"` 自动导出 `@ffi` macro。如需在不导入 `graft-contrib/ffi` 时单独绑定 macro 包：

```text
uses {
  "graft-contrib/ffi/macros" @ffi,
}
```

## Packages

| Package | Targets | Contents |
|---|---|---|
| `graft-contrib/ffi` | all | `FfiError`、NUL 校验 `CString`、防溢出范围检查、基于 `defer` 的 `with_resource` |
| `ffi/c` | native | C `errno`、空指针检查、有界 C-string 解码、`keep_alive` / `with_cstr_ptr` |
| `ffi/js` | js | 无装箱 `JsVal`、object/array/JSON/method 工具、`JsCodec` |
| `ffi/wasm` | wasm+wasm-gc | `HostRef`、边界检查 `WasmBuf`、长度前缀 framing |
| `ffi/macros` | all | `@ffi.bitflags!`、`@ffi.wrap!`、`#@ffi.handle`、`#@ffi.c_enum`、`#@ffi.c_struct`、`#@ffi.js_object` |
| `ffi/c/row` | native | 编译期 C11 布局校验、静态偏移 codec、类型化外部调用 |
| `ffi/js/row` | js | 面向 JS plain object 与方法调用的 NamedTuple / struct marshaling |
| `ffi/wasm/row` | wasm+wasm-gc | 面向 Wasm 边界的 packed row / struct framing |
| `ffi/cli` | native | 独立 CLI 模块（`graft-contrib/ffi_cli`）：`gen-header` 与 `audit` |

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

`ffi/c/row` 在编译期校验 C11 size 与 alignment，按静态偏移读取字段，并在外部调用期间通过 `CallArena` 与 `using (rule : StatusRule)` 固定临时 C 缓冲区：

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
// JS plain object marshaling 与类型化方法调用（`ffi/js/row`）
let js_obj = @js_row.struct_to_js(point)
let back : Point = @js_row.struct_from_js(js_obj)
let sum : Int32 = @js_row.call_method(calc, "add", (10, 32))

// Packed struct framing（`ffi/wasm/row`）
@wasm_row.check_size[Point, 8]()
let frame = @wasm_row.pack_struct(point)
let decoded : Point = @wasm_row.unpack_struct(frame)
```

## Pure MoonBit

核心与目标子包（`ffi`、`ffi/c`、`ffi/js`、`ffi/wasm`）均启用了 `mbt_compat = "strict"`，可直接在标准 `.mbt` 中使用，零 Graft 依赖：

```mbt
let path = @ffi.CString::from_string("/tmp/app.sock")
let bytes = path.as_bytes()                  // 包含末尾 NUL 字节

@ffi.check_range(4, 8, 16)
let end = @ffi.check_elem_range(0, 4, 8, 32) // 32

let value = @ffi.with_resource(
  fn() { open_fd() },
  fn(fd) { close_fd(fd) },
  fn(fd) { read_header(fd) },
)
```

## CLI

从 `extern "c"` 声明生成或校验 C11 `stub_abi.h` 头文件，并执行静态安全检查（`F001`–`F008`）：

```bash
moon run --directory cli --target native . -- gen-header --dir c --prefix mbt_ffi_ --out c/stub_abi.h --check
moon run --directory cli --target native . -- audit --dir c --strict
```
