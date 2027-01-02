///|
test "select_source_files deduplicates gmbt and excludes test files" {
  let entries = [
    "sqlite.gmbt", "_gmbt_sqlite.mbt", "_gmbt_sqlite_test.mbt", "sqlite_test.gmbt",
    "extra.gmbt", "core.mbt", "core_wbtest.mbt", "pkg.generated.mbti", "stub.c",
  ]
  let selected = select_source_files(entries)
  assert_eq(selected, ["_gmbt_sqlite.mbt", "core.mbt", "extra.gmbt"])
}

///|
test "make_include_guard is deterministic across paths" {
  assert_eq(make_include_guard("stub_abi.h"), "STUB_ABI_H_INCLUDED")
  assert_eq(make_include_guard("/tmp/braid/stub_abi.h"), "STUB_ABI_H_INCLUDED")
  assert_eq(make_include_guard("ffi-c.h"), "FFI_C_H_INCLUDED")
  assert_eq(make_include_guard("123abi.h"), "_123ABI_H_INCLUDED")
}

///|
test "gen-header maps all C11 ABI types accurately" {
  let src =
    #|///|
    #|#external
    #|pub type RawHandle
    #|
    #|///|
    #|priv type ManagedObj
    #|
    #|///|
    #|pub struct SampleStruct {
    #|  x : Int32
    #|}
    #|
    #|///|
    #|#borrow(buf, s, obj, out_i32, out_obj, arr)
    #|#owned(owned_buf, owned_str, owned_obj)
    #|extern "c" fn full_abi(
    #|  raw : RawHandle,
    #|  flag : Bool,
    #|  b : Byte,
    #|  i16 : Int16,
    #|  u16 : UInt16,
    #|  i32 : Int32,
    #|  u32 : UInt32,
    #|  i64 : Int64,
    #|  u64 : UInt64,
    #|  f32 : Float,
    #|  f64 : Double,
    #|  buf : Bytes,
    #|  owned_buf : Bytes,
    #|  s : String,
    #|  owned_str : String,
    #|  obj : ManagedObj,
    #|  owned_obj : ManagedObj,
    #|  out_i32 : Ref[Int32],
    #|  out_obj : Ref[RawHandle],
    #|  arr : FixedArray[UInt64],
    #|  cb : FuncRef[(RawHandle, Int32) -> Unit],
    #|  cb0 : FuncRef[() -> RawHandle],
    #|) -> Unit = "mbt_test_full_abi"
    #|
    #|///|
    #|#borrow(st)
    #|extern "C" fn take_struct(
    #|  st : SampleStruct,
    #|  default : Int32,
    #|  _ : Byte,
    #|) -> Bytes = "mbt_test_take_struct"
    #|
    #|///|
    #|extern "c" fn libc_close(fd : Int32) -> Int32 = "close"
    #|
    #|///|
    #|extern "js" fn js_only(x : Int32) -> Int32 = "jsFn"
  let parsed = [parse_mbt_source("dir/sample.mbt", src)]
  let res = generate_c_header(parsed, "/tmp/sample_abi.h", "mbt_test_")
  assert_eq(res.conflicts, [])
  assert_eq(res.symbol_count, 2)
  assert_true(res.content.contains("#ifndef SAMPLE_ABI_H_INCLUDED"))
  assert_true(res.content.contains("#include <moonbit.h>"))
  assert_true(res.content.contains("_Static_assert(sizeof(int32_t) == 4"))
  assert_true(res.content.contains("_Static_assert(sizeof(int64_t) == 8"))
  assert_true(res.content.contains("_Static_assert(sizeof(void *) >= 4"))
  assert_true(
    res.content.contains("typedef moonbit_bytes_t mbt_borrowed_bytes_t;"),
  )
  assert_true(
    res.content.contains("typedef moonbit_bytes_t mbt_owned_bytes_t;"),
  )
  assert_true(
    res.content.contains("typedef moonbit_string_t mbt_borrowed_string_t;"),
  )
  assert_true(
    res.content.contains("typedef moonbit_string_t mbt_owned_string_t;"),
  )
  assert_true(res.content.contains("typedef void *mbt_borrowed_obj_t;"))
  assert_true(res.content.contains("typedef void *mbt_owned_obj_t;"))
  assert_true(res.content.contains("/* Source: sample.mbt */"))
  assert_false(res.content.contains("dir/sample.mbt"))
  assert_false(res.content.contains("close("))
  assert_false(res.content.contains("jsFn"))
  assert_true(
    res.content.contains(
      "/* note: MoonBit Bool is 4-byte int32_t, not C99 _Bool */",
    ),
  )
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT void mbt_test_full_abi(void *raw, int32_t flag, uint8_t b, int16_t i16, uint16_t u16, int32_t i32, uint32_t u32, int64_t i64, uint64_t u64, float f32, double f64, mbt_borrowed_bytes_t buf, mbt_owned_bytes_t owned_buf, mbt_borrowed_string_t s, mbt_owned_string_t owned_str, mbt_borrowed_obj_t obj, mbt_owned_obj_t owned_obj, int32_t *out_i32, void **out_obj, uint64_t *arr, void (*cb)(void *, int32_t), void *(*cb0)(void));",
    ),
  )
  assert_true(
    res.content.contains("/* note: MoonBit struct passed as opaque void * */"),
  )
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT moonbit_bytes_t mbt_test_take_struct(mbt_borrowed_obj_t st, int32_t default_, uint8_t arg2);",
    ),
  )
  assert_false(res.content.contains("_M0TP"))
}

///|
test "gen-header supports nested FuncRef and duplicate symbol dedup vs conflict" {
  let src =
    #|///|
    #|extern "c" fn a1(
    #|  cb : FuncRef[(FuncRef[(Int32) -> Unit], UInt64) -> Int32],
    #|) = "mbt_nested"
    #|
    #|///|
    #|extern "c" fn a2(
    #|  other_name : FuncRef[(FuncRef[(Int32) -> Unit], UInt64) -> Int32],
    #|) = "mbt_nested"
  let res = generate_c_header([parse_mbt_source("dup.mbt", src)], "dup.h", "")
  assert_eq(res.conflicts, [])
  assert_eq(res.symbol_count, 1)
  assert_eq(res.dedup_count, 1)
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT void mbt_nested(int32_t (*cb)(void (*)(int32_t), uint64_t));",
    ),
  )

  let bad =
    #|///|
    #|extern "c" fn f1(x : Int32) -> Unit = "mbt_clash"
    #|
    #|///|
    #|extern "c" fn f2(x : Int64) -> Unit = "mbt_clash"
  let bad_res = generate_c_header(
    [parse_mbt_source("bad.mbt", bad)],
    "bad.h",
    "",
  )
  assert_eq(bad_res.conflicts.length(), 1)
  assert_true(bad_res.conflicts[0].contains("mbt_clash"))
}

///|
test "gen-header parses gmbt syntax with CRLF and string interpolations" {
  let src = "#@ffi.bitflags\r\n" +
    "pub struct Mode(UInt32)\r\n" +
    "///|\r\n" +
    "fn msg_helper(x : String) -> String {\r\n" +
    "  let _ = \"hello \\{x} \\{\"inner\"}\"\r\n" +
    "  x\r\n" +
    "}\r\n" +
    "///|\r\n" +
    "#borrow(p)\r\n" +
    "extern \"c\" fn open_gmbt(p : Bytes) -> Int32 = \"mbt_open_gmbt\"\r\n"
  let parsed = [parse_mbt_source("mod.gmbt", src)]
  let res = generate_c_header(parsed, "mod.h", "")
  assert_eq(res.symbol_count, 1)
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT int32_t mbt_open_gmbt(mbt_borrowed_bytes_t p);",
    ),
  )
}

///|
test "format_header_diff reports line drift" {
  let diff = format_header_diff(
    "stub_abi.h", "line1\nline2_expected\nline3", "line1\nline2_actual\nline3",
  )
  assert_true(diff.contains("header drift detected in 'stub_abi.h'"))
  assert_true(diff.contains("L2 (actual):   line2_actual"))
  assert_true(diff.contains("L2 (expected): line2_expected"))
}

///|
test "audit F001 detects variadic libc symbols and allows wrappers" {
  let bad_src =
    #|///|
    #|#borrow(path)
    #|extern "c" fn raw_open(path : Bytes, flags : Int32) -> Int32 = "open"
    #|
    #|///|
    #|extern "c" fn raw_ioctl(fd : Int32, req : UInt64, arg : UInt64) -> Int32 = "ioctl"
    #|
    #|///|
    #|#borrow(path)
    #|extern "c" fn safe_open(path : Bytes, flags : Int32) -> Int32 = "mbt_open"
  let findings = audit_package(
    [parse_mbt_source("sys.mbt", bad_src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(findings.length(), 2)
  assert_eq(findings[0].code, "F001")
  assert_true(findings[0].severity == Error)
  assert_eq(findings[1].code, "F001")
}

///|
test "audit F002 detects nullable extern returns and allows Ref out-param" {
  let src =
    #|///|
    #|priv type Handle
    #|
    #|///|
    #|extern "c" fn bad_opt() -> Handle? = "mbt_bad_opt"
    #|
    #|///|
    #|extern "c" fn bad_option() -> Option[Handle] = "mbt_bad_option"
    #|
    #|///|
    #|#borrow(out)
    #|extern "c" fn good_out(out : Ref[Handle]) -> Int32 = "mbt_good_out"
  let findings = audit_package(
    [parse_mbt_source("h.mbt", src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(findings.length(), 2)
  assert_eq(findings[0].code, "F002")
  assert_eq(findings[1].code, "F002")
}

///|
test "audit F003 warns on unprefixed Bool externs and respects --safe-bool-prefix" {
  let src =
    #|///|
    #|extern "c" fn bad_bool(v : Bool) -> Bool = "c_lib_check"
    #|
    #|///|
    #|extern "c" fn good_mbt(v : Bool) -> Bool = "mbt_check"
    #|
    #|///|
    #|extern "c" fn custom_wrap() -> Bool = "mylib_ready"
    #|
    #|///|
    #|extern "c" fn good_moonbit() -> Bool = "moonbit_is_ready"
  let parsed = [parse_mbt_source("b.mbt", src)]
  let default_findings = audit_package(
    parsed,
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(default_findings.length(), 2)
  assert_eq(default_findings[0].code, "F003")
  assert_true(default_findings[0].severity == Warning)
  assert_eq(default_findings[1].code, "F003")
  assert_true(default_findings[1].message.contains("mylib_ready"))

  let custom_findings = audit_package(
    parsed,
    AuditConfig::new(allow_cabi=true, safe_bool_prefixes=["mylib_"]),
  )
  assert_eq(custom_findings.length(), 1)
  assert_eq(custom_findings[0].code, "F003")
  assert_true(custom_findings[0].message.contains("c_lib_check"))
}

///|
test "audit F004 requires #borrow or #owned on GC-managed params only" {
  let src =
    #|///|
    #|#external
    #|priv type RawPtr
    #|
    #|///|
    #|priv type ManagedHandle
    #|
    #|///|
    #|extern "c" fn bad_missing(
    #|  b : Bytes,
    #|  h : ManagedHandle,
    #|  arr : FixedArray[Byte],
    #|  out : Ref[Int32],
    #|  raw : RawPtr,
    #|  n : Int32,
    #|  cb : FuncRef[(Int32) -> Unit],
    #|) = "mbt_bad_missing"
    #|
    #|///|
    #|#borrow(b, arr, out)
    #|#owned(h)
    #|extern "c" fn good_annotated(
    #|  b : Bytes,
    #|  h : ManagedHandle,
    #|  arr : FixedArray[Byte],
    #|  out : Ref[Int32],
    #|  raw : RawPtr,
    #|  n : Int32,
    #|) = "mbt_good_annotated"
  let findings = audit_package(
    [parse_mbt_source("rc.mbt", src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(findings.length(), 4)
  for f in findings {
    assert_eq(f.code, "F004")
    assert_true(f.severity == Error)
  }
}

///|
test "audit F005 catches public mbti FFI leaks unless --allow-cabi" {
  let mbti =
    #|// Generated file, DON'T EDIT IT
    #|package "example/pkg"
    #|
    #|// Values
    #|pub extern "c" fn leak_fn(Int32) -> Int32 = "mbt_leak"
    #|pub fn safe_fn(RawDb) -> Unit
    #|
    #|// Types and methods
    #|#external
    #|pub type OpaquePtr
  let strict_findings = audit_package([], AuditConfig::new(allow_cabi=false), mbti={
    file: "pkg.generated.mbti",
    source: mbti,
  })
  assert_eq(strict_findings.length(), 3)
  for f in strict_findings {
    assert_eq(f.code, "F005")
    assert_true(f.severity == Error)
  }
  let allowed = audit_package([], AuditConfig::new(allow_cabi=true), mbti={
    file: "pkg.generated.mbti",
    source: mbti,
  })
  assert_eq(allowed.length(), 0)
}

///|
test "audit F006 warns on MoonBit nominal struct across extern c" {
  let src =
    #|///|
    #|pub struct Cell {
    #|  v : Int32
    #|}
    #|
    #|///|
    #|#borrow(c)
    #|extern "c" fn pass_cell(c : Cell) -> Unit = "mbt_pass_cell"
    #|
    #|///|
    #|priv type SafeHandle
    #|
    #|///|
    #|#borrow(h)
    #|extern "c" fn pass_handle(h : SafeHandle) -> Unit = "mbt_pass_handle"
  let findings = audit_package(
    [parse_mbt_source("s.mbt", src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].code, "F006")
  assert_true(findings[0].severity == Warning)
}

///|
test "audit F007 detects unprotected raw pointer wait and allows keep_alive" {
  let src =
    #|///|
    #|fn unsafe_wait(ch : Chan) -> Int32 {
    #|  let ptrs : FixedArray[UInt64] = FixedArray::make(1, 0UL)
    #|  ptrs[0] = chan_raw_ptr(ch)
    #|  chan_wait_any(ptrs, 1, 100)
    #|}
    #|
    #|///|
    #|fn safe_wait_keep_alive(ch : Chan) -> Int32 {
    #|  let ptrs : FixedArray[UInt64] = FixedArray::make(1, 0UL)
    #|  ptrs[0] = chan_raw_ptr(ch)
    #|  let idx = chan_wait_any(ptrs, 1, 100)
    #|  keep_alive(ch)
    #|  idx
    #|}
    #|
    #|///|
    #|fn safe_wait_defer(ch : Chan) -> Int32 {
    #|  defer keep_alive(ch)
    #|  let p = chan_raw_ptr(ch)
    #|  chan_select_one(p)
    #|}
    #|
    #|///|
    #|fn safe_wait_owner_used_after(ch : Chan) -> Int32 {
    #|  let p = chan_raw_ptr(ch)
    #|  let _ = raw_wait(p)
    #|  ch.finish()
    #|}
  let findings = audit_package(
    [parse_mbt_source("wait.mbt", src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].code, "F007")
  assert_true(findings[0].severity == Warning)
  assert_true(findings[0].message.contains("unsafe_wait"))
}

///|
test "audit F008 checks multi-target mbti parity" {
  let native_mbti =
    #|// Generated file, DON'T EDIT IT
    #|package "example/net"
    #|
    #|import {
    #|  "moonbitlang/core/ref",
    #|}
    #|
    #|// Values
    #|pub fn connect(String) -> Int32
    #|pub fn only_native() -> Unit
    #|pub fn read_n(Int32) -> Bytes
  let js_mbti =
    #|// Generated file, DON'T EDIT IT
    #|package "example/net"
    #|
    #|// Values
    #|pub fn connect(String) -> Int64
    #|pub fn only_js() -> Unit
    #|pub fn read_n(Int32) -> Bytes
  let findings = audit_package(
    [],
    AuditConfig::new(allow_cabi=true),
    mbti={ file: "native.mbti", source: native_mbti, },
    parity_mbti={ file: "js.mbti", source: js_mbti, },
  )
  assert_eq(findings.length(), 3)
  for f in findings {
    assert_eq(f.code, "F008")
    assert_true(f.severity == Error)
  }

  let parity_ok = audit_package(
    [],
    AuditConfig::new(allow_cabi=true),
    mbti={
      file: "native.mbti",
      source: "package \"a\"\nimport {\n  \"x\"\n}\npub fn f(Int32) -> Unit\n",
    },
    parity_mbti={
      file: "js.mbti",
      source: "package \"a\"\npub fn f(Int32) -> Unit\n",
    },
  )
  assert_eq(parity_ok.length(), 0)
}

///|
test "audit strict mode escalates warnings and briar renders diagnostics" {
  let src =
    #|///|
    #|extern "c" fn bad_bool() -> Bool = "raw_bool_fn"
  let findings = audit_package(
    [parse_mbt_source("w.mbt", src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(count_audit_severities(findings, false), (0, 1))
  assert_eq(count_audit_severities(findings, true), (1, 0))
  let rendered = render_audit_findings(
    findings,
    [{ file: "w.mbt", source: src, }],
    true,
    @ansi.ColorLevel::None,
  )
  assert_true(rendered.contains("F003"))
  assert_true(rendered.contains("w.mbt"))
}

///|
test "CLI argument parsing handles gen-header and audit flags" {
  let r1 = parse_cli_action([
    "gen-header", "--dir", "pkg", "--out", "pkg/stub_abi.h", "--prefix", "mbt_",
    "--check",
  ])
  assert_true(
    r1
    is Parsed(
      GenHeader(
        dir="pkg",
        out=Some("pkg/stub_abi.h"),
        prefix="mbt_",
        check=true,
      ),
    ),
  )

  let r2 = parse_cli_action([
    "audit", "--dir", "pkg", "--allow-cabi", "--strict", "--mbti", "native.mbti",
    "--parity-mbti", "other.mbti", "--safe-bool-prefix", "foo_,bar_", "--safe-bool-prefix",
    "baz_",
  ])
  assert_true(
    r2
    is Parsed(
      Audit(
        dir="pkg",
        allow_cabi=true,
        strict=true,
        mbti=Some("native.mbti"),
        parity_mbti=Some("other.mbti"),
        safe_bool_prefixes=["foo_", "bar_", "baz_"],
      ),
    ),
  )

  let mut failed = false
  ignore(parse_cli_action(["gen-header", "--dir", "pkg", "--check"])) catch {
    _ => failed = true
  }
  assert_true(failed)
}

///|
test "gen-header resolves type aliases and enum types" {
  let src =
    #|///|
    #|type ByteBuf = Bytes
    #|
    #|///|
    #|enum OpenMode {
    #|  ReadOnly
    #|  ReadWrite
    #|}
    #|
    #|///|
    #|#borrow(buf, out_f32, out_f64)
    #|extern "c" fn alias_and_enum(
    #|  buf : ByteBuf,
    #|  mode : OpenMode,
    #|  out_f32 : FixedArray[Float],
    #|  out_f64 : FixedArray[Double],
    #|) -> Int32 = "mbt_alias_enum"
  let parsed = [parse_mbt_source("ae.mbt", src)]
  let res = generate_c_header(parsed, "ae.h", "")
  assert_eq(res.conflicts, [])
  assert_eq(res.symbol_count, 1)
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT int32_t mbt_alias_enum(mbt_borrowed_bytes_t buf, int32_t mode, float *out_f32, double *out_f64);",
    ),
  )
  let findings = audit_package(parsed, AuditConfig::new(allow_cabi=true))
  assert_eq(findings.length(), 0)
}

///|
test "audit F008 reports missing primary mbti when parity-mbti is provided" {
  let findings = audit_package([], AuditConfig::new(allow_cabi=true), parity_mbti={
    file: "other.mbti",
    source: "package \"a\"\npub fn x() -> Unit\n",
  })
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].code, "F008")
  assert_true(findings[0].severity == Error)
}

///|
test "payload enum and suberror map to void * and trigger F004 and F006" {
  let src =
    #|///|
    #|pub enum PayloadEnum {
    #|  TagA(Int32)
    #|  TagB(String)
    #|}
    #|
    #|///|
    #|pub suberror MyErr {
    #|  Boom(Int32)
    #|}
    #|
    #|///|
    #|extern "c" fn pass_payload(e : PayloadEnum) -> MyErr = "mbt_pass_payload"
    #|
    #|///|
    #|#borrow(e)
    #|extern "c" fn pass_payload_borrowed(e : PayloadEnum) -> Unit = "mbt_pass_payload_borrowed"
  let parsed = [parse_mbt_source("pe.mbt", src)]
  let res = generate_c_header(parsed, "pe.h", "")
  assert_eq(res.conflicts, [])
  assert_eq(res.symbol_count, 2)
  assert_true(
    res.content.contains("MOONBIT_FFI_EXPORT void *mbt_pass_payload(void *e);"),
  )
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT void mbt_pass_payload_borrowed(mbt_borrowed_obj_t e);",
    ),
  )
  assert_false(res.content.contains("int32_t e"))

  let findings = audit_package(parsed, AuditConfig::new(allow_cabi=true))
  let mut f004 = 0
  let mut f006 = 0
  for f in findings {
    if f.code == "F004" {
      f004 += 1
    } else if f.code == "F006" {
      f006 += 1
    }
  }
  assert_eq(f004, 1)
  assert_eq(f006, 2)
}

///|
test "nested LParen inside #(...) NamedTuple and non-BMP Unicode are preserved" {
  let src =
    #|///|
    #|fn tuple_fn(x : #(pair : (Int32, Int32), label : String)) -> Unit {
    #|  ignore(x)
    #|}
    #|
    #|///|
    #|extern "c" fn after_named_tuple(v : Int32) -> Int32 = "mbt_after_tuple"
  let parsed = [parse_mbt_source("nt.gmbt", src)]
  let res = generate_c_header(parsed, "nt.h", "")
  assert_eq(res.symbol_count, 1)
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT int32_t mbt_after_tuple(int32_t v);",
    ),
  )

  assert_eq(unescape_string("hello\\n𠮷\\t!"), "hello\n𠮷\t!")
  assert_eq(
    normalize_ws("  pub   fn  𠮷(Int32)  ->  Unit  "),
    "pub fn 𠮷(Int32) -> Unit",
  )
}

///|
test "gen-header skips single-line inline C body and handles attributed unit enums" {
  let src =
    #|///|
    #|enum Signal {
    #|  #doc(hidden)
    #|  Int
    #|  Term
    #|}
    #|
    #|///|
    #|extern "c" fn inline_one_line(x : Int32) -> Int32 =
    #|  #| return x + 1;
    #|
    #|///|
    #|extern "c" fn send_sig(sig : Signal, Int32) -> Int32 = "mbt_send_sig"
    #|/* unclosed comment at EOF
  let parsed = [parse_mbt_source("sig.mbt", src)]
  let res = generate_c_header(parsed, "sig.h", "")
  assert_eq(res.conflicts, [])
  assert_eq(res.symbol_count, 1)
  assert_true(
    res.content.contains(
      "MOONBIT_FFI_EXPORT int32_t mbt_send_sig(int32_t sig, int32_t arg1);",
    ),
  )
  assert_false(res.content.contains("return x + 1"))
  let findings = audit_package(parsed, AuditConfig::new(allow_cabi=true))
  assert_eq(findings.length(), 0)
}

///|
test "audit F007 tracks package-qualified pointer extraction owner and F006 flags BytesView" {
  let src =
    #|///|
    #|#borrow(v)
    #|extern "c" fn bad_slice(v : BytesView) -> Unit = "mbt_bad_slice"
    #|
    #|///|
    #|fn unsafe_pkg_ptr_wait(cs : CString) -> Int32 {
    #|  let p = @c.cstr_ptr_of(cs)
    #|  let rc = raw_wait(p)
    #|  ignore(@c.read_errno())
    #|  rc
    #|}
    #|
    #|///|
    #|fn safe_pkg_ptr_wait(cs : CString) -> Int32 {
    #|  let p = @c.cstr_ptr_of(cs)
    #|  let rc = raw_wait(p)
    #|  @c.keep_alive(cs)
    #|  rc
    #|}
  let findings = audit_package(
    [parse_mbt_source("slice_wait.mbt", src)],
    AuditConfig::new(allow_cabi=true),
  )
  assert_eq(findings.length(), 2)
  assert_eq(findings[0].code, "F006")
  assert_true(findings[0].message.contains("BytesView"))
  assert_eq(findings[1].code, "F007")
  assert_true(findings[1].message.contains("unsafe_pkg_ptr_wait"))
}
