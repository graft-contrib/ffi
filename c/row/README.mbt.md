# ffi/c/row

Graft-only structural C11 ABI layout verification, static-offset codecs, and typed foreign calls for native targets (`mbt_compat = "off"`).

## Enable

Add to `moon.pkg` and `graft.pkg`:

```text
// moon.pkg
import {
  "graft-contrib/ffi/c/row" @c_row,
}

// graft.pkg
uses {
  "graft-contrib/ffi/c/row" @c_row,
}
```

## Layout & Codecs

`CStructSize`, `CStructAlign`, `CFieldOffset`, `CStructFieldOffset`, `CheckCSize`, and `CheckCAlign` evaluate C11 layout rules at compile time and reject GC-managed MoonBit types (`String`, `Bytes`, `Array`, `Ref`, `Option`). Codecs lower to straight-line constant-offset reads/writes:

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
let raw = @c_row.encode_struct(ev)
let fd = @c_row.read_struct_field[PollEvent, "fd"](raw)
let back : PollEvent = @c_row.decode_struct(raw)
```

## Typed Calls

`call`, `call_status`, and `call_out` marshal `String` -> NUL-checked `Bytes` and `Bool` -> 4-byte `Int32`, pin GC buffers in a scoped `CallArena` (zero allocation for scalar-only calls), and validate C return codes via `using (rule : StatusRule)`:

```gmbt
given _rule : @c_row.StatusRule = @c_row.Errno
let fd = @c_row.call_status(raw_c_open, ("/tmp/app.sock", true, 0o600U))
let handle = @c_row.call_out(raw_c_open_out, ("/var/db", true), 0UL)
```
