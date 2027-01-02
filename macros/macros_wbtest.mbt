///|
fn mk_field(
  name : String,
  ty : @elab.Ty,
  mutable~ : Bool = false,
  attrs~ : Array[@elab.AttrView] = [],
) -> @elab.FieldView {
  {
    name,
    ty,
    mutable,
    vis: Default,
    attrs,
    doc: "",
    span: @elab.Span::empty(),
  }
}

///|
fn mk_attr(
  name : String,
  raw_args : String,
  pkg~ : String = "",
) -> @elab.AttrView {
  {
    pkg,
    name,
    is_macro: true,
    args: @elab.Syntax::from_raw(raw_args, kind=AttrArgs),
    span: @elab.Span::empty(),
  }
}

///|
fn render_decl_out(out : @elab.DeclOut) -> String {
  match out {
    Items(items~, ..) => items.render_debug()
    Replace(q) => q.render_debug()
  }
}

///|
fn mk_struct_decl(
  name : String,
  fields : Array[@elab.FieldView],
  is_pub~ : Bool = true,
  pkg~ : String = "example/app",
  type_params~ : Array[String] = [],
) -> @elab.DeclView {
  Struct({
    name,
    pkg,
    vis: if is_pub {
      Pub
    } else {
      Private
    },
    type_params,
    fields,
    attrs: [],
    doc: "",
    span: @elab.Span::empty(),
  })
}

///|
fn mk_enum_decl(
  name : String,
  variants : Array[(String, Array[@elab.VariantFieldView])],
  is_pub~ : Bool = true,
  pkg~ : String = "example/app",
  type_params~ : Array[String] = [],
) -> @elab.DeclView {
  let vs : Array[@elab.VariantView] = []
  for pair in variants {
    vs.push({
      name: pair.0,
      fields: pair.1,
      tag: None,
      attrs: [],
      doc: "",
      span: @elab.Span::empty(),
    })
  }
  Enum({
    name,
    pkg,
    vis: if is_pub {
      Pub
    } else {
      Private
    },
    is_error: false,
    type_params,
    variants: vs,
    attrs: [],
    doc: "",
    span: @elab.Span::empty(),
  })
}

///|
fn mk_attr_site(
  name : String,
  target : @elab.DeclView,
  raw_args : String,
  macro_alias~ : String = "ffi",
) -> @elab.DeclSite {
  let base_span = @elab.Span::new(
    VirtualPart(site_id=1, part_idx=0),
    0,
    raw_args.length(),
  )
  Attr(
    macro_alias~,
    name~,
    target~,
    args=@elab.Syntax::from_raw(raw_args, kind=AttrArgs, span=base_span),
    span=base_span,
  )
}

///|
fn mk_const_site(
  name : String,
  const_name : String,
  raw_body : String,
  is_pub~ : Bool = true,
  macro_alias~ : String = "ffi",
) -> @elab.DeclSite {
  let base_span = @elab.Span::new(
    VirtualPart(site_id=1, part_idx=0),
    0,
    raw_body.length(),
  )
  ConstExpr(
    macro_alias~,
    name~,
    const_name~,
    is_pub~,
    delim="{",
    args=[],
    raw_body~,
    span=base_span,
  )
}

///|
fn resolve_test_ty(stx : @elab.Syntax) -> @elab.Ty {
  let s = stx.raw.trim().to_owned()
  if s.has_suffix("?") {
    let inner = s.clamped_view(start=0, end=s.length() - 1).to_owned()
    return Option(resolve_test_ty(@elab.Syntax::from_raw(inner, kind=Type)))
  }
  if s.has_prefix("Ref[") && s.has_suffix("]") {
    let inner = s.clamped_view(start=4, end=s.length() - 1).to_owned()
    return Named(@elab.TypeRef::new("", "Ref"), [
      resolve_test_ty(@elab.Syntax::from_raw(inner, kind=Type)),
    ])
  }
  if s.has_prefix("FixedArray[") && s.has_suffix("]") {
    let inner = s.clamped_view(start=11, end=s.length() - 1).to_owned()
    return Named(@elab.TypeRef::new("", "FixedArray"), [
      resolve_test_ty(@elab.Syntax::from_raw(inner, kind=Type)),
    ])
  }
  match s {
    "Unit" => Prim(Unit)
    "Bool" => Prim(Bool)
    "Byte" => Prim(Byte)
    "Char" => Prim(Char)
    "Int16" => Prim(Int16)
    "UInt16" => Prim(UInt16)
    "Int" | "Int32" => Prim(Int)
    "Int64" => Prim(Int64)
    "UInt" | "UInt32" => Prim(UInt)
    "UInt64" => Prim(UInt64)
    "Float" => Prim(Float)
    "Double" => Prim(Double)
    "String" => Prim(String)
    "Bytes" => Prim(Bytes)
    _ => Named(@elab.TypeRef::new("", s), [])
  }
}

///|
fn mk_decl_ctx(
  pkg_name~ : String = "example/app",
  hovers? : Array[@elab.HoverTip],
  symrefs? : Array[@elab.SymbolRef],
  semtoks? : Array[@elab.SemanticToken],
) -> @elab.DeclCtx {
  let qv = @elab.QueryView::mock(pkg_name~, resolve_type=resolve_test_ty)
  @elab.DeclCtx::mock(query=qv, hovers?, symrefs?, semtoks?)
}

///|
fn collapse_ws(s : String) -> String {
  let sb = StringBuilder()
  let mut in_ws = false
  for i in 0..<s.length() {
    let cu = s.code_unit_at(i).to_int()
    if cu == 0x20 || cu == 0x0A || cu == 0x0D || cu == 0x09 {
      if !in_ws {
        sb.write_char(' ')
        in_ws = true
      }
    } else {
      sb.write_string(s.clamped_view(start=i, end=i + 1).to_owned())
      in_ws = false
    }
  }
  sb.to_string()
}

///|
fn run_decl(
  f : (@elab.DeclCtx, @elab.DeclSite) -> @elab.DeclOut raise @elab.ElabFail,
  ctx : @elab.DeclCtx,
  site : @elab.DeclSite,
) -> Result[String, String] {
  Ok(f(ctx, site) |> render_decl_out) catch {
    @elab.ElabFail::Failed(d) => Err(d.message)
    @elab.ElabFail::Postponed(_, _, _, reason) => Err("postponed: \{reason}")
    @elab.ElabFail::PostponedType(_, _, reason) => Err("postponed: \{reason}")
    @elab.ElabFail::PostponedMeta(_, _, _, _, reason) =>
      Err("postponed: \{reason}")
    @elab.ElabFail::StaleHandle(msg) => Err("stale handle: \{msg}")
  }
}

///|
fn mk_ide_site(
  name : String,
  raw_body : String,
  offset : Int32,
  target_decl : @elab.DeclView?,
  macro_alias~ : String = "ffi",
) -> @elab.IdeSite {
  let span = @elab.Span::new(
    VirtualPart(site_id=1, part_idx=0),
    0,
    raw_body.length(),
  )
  {
    query: @elab.IdeQuery::Complete(trigger_char=""),
    site_kind: "attr",
    macro_alias,
    name,
    delim: "(",
    parts: [{ site_id: 1, part_idx: 0, text: raw_body, span, }],
    splices: [],
    args: [],
    raw_body,
    target_decl,
    cursor_part_idx: 0,
    cursor_offset: offset,
    expected_ty: None,
    locals: [],
    span,
  }
}

///|
test "elab_bitflags handles ConstExpr and Attr modes and rejects invalid inputs" {
  let ctx = mk_decl_ctx()
  let code = elab_bitflags(
      ctx,
      mk_const_site(
        "bitflags", "OpenFlags", "repr = u32; READ = 0x01; WRITE = 0x02; CREATE = 1 << 2;",
      ),
    )
    |> render_decl_out
  assert_true(code.contains("#valtype"))
  assert_true(code.contains("struct OpenFlags"))
  assert_true(code.contains("OpenFlags::empty()"))
  assert_true(code.contains("OpenFlags::all()"))
  assert_true(code.contains("7U"))
  assert_true(code.contains("OpenFlags::read()"))
  assert_true(code.contains("OpenFlags::is_create("))

  let code64 = elab_bitflags(
      ctx,
      mk_const_site("bitflags", "BigFlags", "repr = u64; HIGH = 1 << 40;"),
    )
    |> render_decl_out
  assert_true(code64.contains("UInt64"))
  assert_true(code64.contains("1099511627776UL"))

  assert_true(
    run_decl(
      elab_bitflags,
      ctx,
      mk_const_site("bitflags", "TooBig", "repr = u32; OVER = 1 << 33;"),
    )
    is Err(_),
  )
  assert_true(
    run_decl(
      elab_bitflags,
      ctx,
      mk_const_site("bitflags", "DupFlags", "repr = u32; READ = 1; READ = 2;"),
    )
    is Err(_),
  )
  assert_true(
    run_decl(
      elab_bitflags,
      ctx,
      mk_const_site(
        "bitflags", "HexOv", "repr = u64; WRAP = 0x1_0000_0000_0000_0000;",
      ),
    )
    is Err(_),
  )
  assert_true(
    run_decl(
      elab_bitflags,
      ctx,
      mk_const_site("bitflags", "ShiftOv", "repr = u64; WRAP = 3 << 63;"),
    )
    is Err(_),
  )

  let ok_struct = mk_struct_decl("ModeFlags", [mk_field("bits", Prim(UInt64))])
  let r_ok_struct = elab_bitflags(
      ctx,
      mk_attr_site("bitflags", ok_struct, "u64, READ=1, WRITE=2"),
    )
    |> render_decl_out
  assert_eq(r_ok_struct.contains("struct ModeFlags"), false)
  assert_true(r_ok_struct.contains("ModeFlags::read()"))

  let bad_struct = mk_struct_decl("BadModeFlags", [mk_field("bits", Prim(UInt))])
  match
    run_decl(
      elab_bitflags,
      ctx,
      mk_attr_site("bitflags", bad_struct, "u64, READ=1, WRITE=2"),
    ) {
    Err(msg) => assert_true(msg.contains("UInt64"))
    Ok(_) => fail("expected carrier mismatch error")
  }

  let non_struct = mk_enum_decl("NotStruct", [("A", [])])
  assert_true(
    run_decl(
      elab_bitflags,
      ctx,
      mk_attr_site("bitflags", non_struct, "u32, READ=1"),
    )
    is Err(_),
  )
}

///|
test "elab_handle generates is_closed, close, require_open, and RAII helper" {
  let ctx = mk_decl_ctx()
  let decl = mk_struct_decl("DbConn", [
    mk_field("raw", Prim(UInt64)),
    mk_field("closed", Prim(Bool), mutable=true),
  ])
  let code = elab_handle(
      ctx,
      mk_attr_site(
        "handle", decl, "close=\"raw_close\", field=\"raw\", is_null=\"is_null_ptr\", checked=\"true\"",
      ),
    )
    |> render_decl_out
  assert_true(code.contains("pub fn DbConn::is_closed(self : DbConn) -> Bool"))
  assert_true(code.contains("self.closed || is_null_ptr(self.raw)"))
  assert_true(code.contains("pub fn DbConn::close(self : DbConn) -> Unit"))
  assert_true(code.contains("pub fn DbConn::require_open("))
  assert_true(code.contains("raise @ffi.ClosedHandle("))
  assert_true(code.contains("pub fn[R] with_db_conn("))
  assert_true(code.contains("defer h.close()"))

  let non_struct = mk_enum_decl("NotHandle", [("A", [])])
  assert_true(
    run_decl(
      elab_handle,
      ctx,
      mk_attr_site("handle", non_struct, "close=\"c\""),
    )
    is Err(_),
  )

  let abstract_decl = mk_struct_decl(
    "SqliteDb",
    [
      mk_field("handle", Named(@elab.TypeRef::new("", "RawDb"), [])),
      mk_field("closed", Prim(Bool), mutable=true),
    ],
    is_pub=false,
  )
  let abstract_code = elab_handle(
      ctx,
      mk_attr_site(
        "handle", abstract_decl, "close=\"sqlite_close_raw\", field=\"handle\", pub=true",
      ),
    )
    |> render_decl_out
  assert_true(
    abstract_code.contains(
      "pub fn SqliteDb::is_closed(self : SqliteDb) -> Bool",
    ),
  )
  assert_eq(abstract_code.contains("#warnings(\"-unused_value\")"), false)
}

///|
test "elab_wrap emits @c defaults and enforces F001/F002/F003 C-ABI checks" {
  let ctx = mk_decl_ctx()
  let code = elab_wrap(
      ctx,
      mk_const_site(
        "wrap", "open_doc", "target=\"raw_open\"; cstr=\"path\"; out=\"handle\"; placeholder=\"0UL\"; err=\"negative\"; keep=\"buf\"; (path : String, flags : UInt32, buf : Bytes) -> UInt64",
      ),
    )
    |> render_decl_out
  assert_true(
    code.contains(
      "pub fn open_doc(path : String, flags : UInt, buf : Bytes) -> UInt64 raise @ffi.FfiError",
    ),
  )
  assert_true(code.contains("@ffi.CString::from_string(path)"))
  assert_true(code.contains("defer @c.keep_alive_bytes(__cstr_path_bytes)"))
  assert_true(code.contains("defer @c.keep_alive_bytes(buf)"))
  assert_true(code.contains("let __out_handle : Ref[UInt64] = Ref(0UL)"))

  match
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_open", "target=\"open\"; (path : Bytes, flags : Int32) -> Int32",
      ),
    ) {
    Err(msg) => assert_true(msg.contains("[F001]"))
    Ok(_) => fail("expected F001 error")
  }

  match
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site("wrap", "bad_null", "target=\"mbt_get\"; () -> UInt64?"),
    ) {
    Err(msg) => assert_true(msg.contains("[F002]"))
    Ok(_) => fail("expected F002 error")
  }

  match
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_bool", "target=\"c_lib_ready\"; (flag : Bool) -> Bool",
      ),
    ) {
    Err(msg) => assert_true(msg.contains("[F003]"))
    Ok(_) => fail("expected F003 error")
  }

  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "ok_mbt", "target=\"mbt_ready\"; (flag : Bool) -> Bool",
      ),
    )
    is Ok(_),
  )
  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "ok_moonbit", "target=\"moonbit_ready\"; (flag : Bool) -> Bool",
      ),
    )
    is Ok(_),
  )

  for sym in ["raw_ready", "mock_ready", "custom_ready"] {
    match
      run_decl(
        elab_wrap,
        ctx,
        mk_const_site(
          "wrap",
          "bad_bool",
          "target=\"\{sym}\"; (flag : Bool) -> Bool",
        ),
      ) {
      Err(msg) => assert_true(msg.contains("[F003]"))
      Ok(_) => fail("expected F003 error for \{sym}")
    }
  }

  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "opt_in_bool", "target=\"custom_ready\"; allow_raw_bool=\"true\"; (flag : Bool) -> Bool",
      ),
    )
    is Ok(_),
  )

  match
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_null_out", "target=\"mbt_get\"; out=\"val\"; placeholder=\"None\"; () -> UInt64?",
      ),
    ) {
    Err(msg) => assert_true(msg.contains("[F002]"))
    Ok(_) => fail("expected F002 error")
  }

  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_out_ident", "target=\"mbt_get\"; out=\"123-bad\"; placeholder=\"0UL\"; () -> UInt64",
      ),
    )
    is Err(_),
  )

  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_err_ret", "target=\"mbt_get\"; err=\"negative\"; () -> UInt64",
      ),
    )
    is Err(_),
  )

  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "ok_err_i32", "target=\"mbt_get\"; err=\"negative\"; () -> Int32",
      ),
    )
    is Ok(_),
  )

  let self_ctx = mk_decl_ctx(pkg_name="graft-contrib/ffi/c")
  let self_code = elab_wrap(
      self_ctx,
      mk_const_site(
        "wrap", "self_wrap", "target=\"raw_fn\"; err=\"errno\"; () -> Unit",
      ),
    )
    |> render_decl_out
  assert_true(self_code.contains("@c.read_errno()"))

  let empty_code = elab_wrap(
      self_ctx,
      mk_const_site(
        "wrap", "internal_wrap", "target=\"raw_fn\"; err=\"errno\"; c_pkg=\"\"; () -> Unit",
      ),
    )
    |> render_decl_out
  assert_true(empty_code.contains("read_errno()"))
  assert_eq(empty_code.contains("@c.read_errno()"), false)

  let fn_decl : @elab.DeclView = Fn({
    name: "attr_wrap_fn",
    owner: None,
    pkg: "example/app",
    vis: Pub,
    type_params: [],
    params: [
      {
        name: "path",
        ty: Prim(String),
        style: Positional,
        is_using: false,
        span: @elab.Span::empty(),
      },
    ],
    ret_ty: Prim(Int),
    err: NoRaise,
    is_async: false,
    is_nocancel: false,
    attrs: [],
    doc: "",
    span: @elab.Span::empty(),
  })
  let fn_attr_code = elab_wrap(
      ctx,
      mk_attr_site(
        "wrap", fn_decl, "target=\"mbt_open\", cstr=\"path\", err=\"negative\"",
      ),
    )
    |> render_decl_out
  assert_true(
    fn_attr_code.contains(
      "pub fn attr_wrap_fn(path : String) -> Int raise @ffi.FfiError",
    ),
  )
  assert_true(fn_attr_code.contains("@ffi.CString::from_string(path)"))
}

///|
test "elab_js_object generates typed JsVal getters, setters, and JsCodec impl" {
  let ctx = mk_decl_ctx()
  let decl = mk_struct_decl("JsPoint", [
    mk_field("x", Prim(Double)),
    mk_field("label", Prim(String), attrs=[mk_attr("rename", "\"displayName\"")]),
  ])
  let code = elab_js_object(ctx, mk_attr_site("js_object", decl, ""))
    |> render_decl_out
  assert_true(
    code.contains(
      "pub fn JsPoint::get_x(obj : @js.JsVal) -> Double raise @ffi.FfiError",
    ),
  )
  assert_true(code.contains("\"displayName\""))
  assert_true(
    collapse_ws(code).contains(
      "if !val.is_object() { raise @ffi.TypeMismatch(\"expected JS object for JsPoint, got \" + val.type_of()) }",
    ),
  )
  assert_true(code.contains("pub impl @js.JsCodec for JsPoint with to_js"))
}

///|
test "elab_c_enum generates C11 discriminant codecs and rejects payload variants" {
  let ctx = mk_decl_ctx()
  let decl = mk_enum_decl("SeekWhence", [("Set", []), ("Cur", []), ("End", [])])
  let code = elab_c_enum(ctx, mk_attr_site("c_enum", decl, "start=0, End=2"))
    |> render_decl_out
  assert_true(code.contains("pub fn SeekWhence::to_c_int("))
  assert_true(code.contains("Set => 0"))
  assert_true(code.contains("Cur => 1"))
  assert_true(code.contains("End => 2"))
  assert_true(code.contains("pub fn SeekWhence::from_c_int("))
  assert_true(code.contains("SeekWhence::c_variant_count()"))

  let bad = mk_enum_decl("BadEnum", [
    ("Ok", []),
    (
      "Err",
      [
        {
          label: None,
          ty: Prim(Int),
          mutable: false,
          span: @elab.Span::empty(),
        },
      ],
    ),
  ])
  match run_decl(elab_c_enum, ctx, mk_attr_site("c_enum", bad, "")) {
    Err(msg) => assert_true(msg.contains("[F006]"))
    Ok(_) => fail("expected F006 error")
  }

  let max_last = mk_enum_decl("MaxLastEnum", [("Zero", []), ("Max", [])])
  assert_true(
    run_decl(
      elab_c_enum,
      ctx,
      mk_attr_site("c_enum", max_last, "Max=2147483647"),
    )
    is Ok(_),
  )

  let max_overflow = mk_enum_decl("MaxOverflowEnum", [
    ("Max", []),
    ("Overflow", []),
  ])
  match
    run_decl(
      elab_c_enum,
      ctx,
      mk_attr_site("c_enum", max_overflow, "start=2147483647"),
    ) {
    Err(msg) => assert_true(msg.contains("INT32_MAX"))
    Ok(_) => fail("expected INT32_MAX overflow error")
  }
}

///|
test "elab_c_struct computes C11 offsets, enforces size/align, and rejects GC fields" {
  let ctx = mk_decl_ctx()
  let decl = mk_struct_decl("PollHeader", [
    mk_field("kind", Prim(Byte)),
    mk_field("fd", Prim(Int)),
    mk_field("stamp", Prim(UInt64)),
    mk_field("flags", Prim(UInt16)),
  ])
  let code = elab_c_struct(
      ctx,
      mk_attr_site("c_struct", decl, "size=24, align=8"),
    )
    |> render_decl_out
  let flat = collapse_ws(code)
  assert_true(flat.contains("PollHeader::c_size() -> Int32 { 24 }"))
  assert_true(flat.contains("PollHeader::c_align() -> Int32 { 8 }"))
  assert_true(flat.contains("PollHeader::c_offset_kind() -> Int32 { 0 }"))
  assert_true(flat.contains("PollHeader::c_offset_fd() -> Int32 { 4 }"))
  assert_true(flat.contains("PollHeader::c_offset_stamp() -> Int32 { 8 }"))
  assert_true(flat.contains("PollHeader::c_offset_flags() -> Int32 { 16 }"))

  let bad_size_decl = mk_struct_decl("PollHeader", [
    mk_field("kind", Prim(Byte)),
    mk_field("stamp", Prim(UInt64)),
  ])
  assert_true(
    run_decl(
      elab_c_struct,
      ctx,
      mk_attr_site("c_struct", bad_size_decl, "size=9"),
    )
    is Err(_),
  )

  let bad_gc = mk_struct_decl("BadStruct", [mk_field("name", Prim(String))])
  match run_decl(elab_c_struct, ctx, mk_attr_site("c_struct", bad_gc, "")) {
    Err(msg) => assert_true(msg.contains("[F006]"))
    Ok(_) => fail("expected F006 error")
  }
}

///|
test "escaped quotes in attr args and handle ide_elab completions work" {
  let hovers : Array[@elab.HoverTip] = []
  let symrefs : Array[@elab.SymbolRef] = []
  let semtoks : Array[@elab.SemanticToken] = []
  let ctx = mk_decl_ctx(hovers~, symrefs~, semtoks~)
  let decl = mk_struct_decl("EscHandle", [
    mk_field("raw", Prim(String)),
    mk_field("closed", Prim(Bool), mutable=true),
  ])
  let code = elab_handle(
      ctx,
      mk_attr_site(
        "handle", decl, "close=\"raw_close\", field=\"raw\", null_val=\"\\\"\\\"\"",
      ),
    )
    |> render_decl_out
  assert_true(code.contains("self.raw = \"\""))
  assert_true(!semtoks.is_empty())
  assert_true(!hovers.is_empty())
  assert_true(!symrefs.is_empty())

  let esc_code = elab_wrap(
      ctx,
      mk_const_site(
        "wrap", "esc_fn", "target=\"mbt_ok\"; placeholder=\"a\\\";b\"; out=\"res\"; () -> String",
      ),
    )
    |> render_decl_out
  assert_true(esc_code.contains("Ref(a\";b)"))

  let ide_ctx = @elab.IdeCtx::mock(pkg_name="example/app")
  let handle_target = mk_struct_decl("EscHandle", [
    mk_field("raw", Prim(UInt64)),
    mk_field("closed", Prim(Bool), mutable=true),
  ])
  let ide_out = ide_handle(
    ide_ctx,
    mk_ide_site(
      "handle",
      "close=\"raw_close\", field=\"r",
      27,
      Some(handle_target),
    ),
  )
  assert_true(ide_out.completions.any(fn(c) { c.label == "raw" }))
}

///|
test "bitflags supports from_bits_truncate, Hash derive, OR expressions, and comments" {
  let ctx = mk_decl_ctx()
  let code = elab_bitflags(
      ctx,
      mk_const_site(
        "bitflags", "ModeFlags", "// leading comment; ignored\nrepr = u32;\nREAD = 0x01;\nWRITE = 0x02;\nRDWR = READ | WRITE;\nCOMBINED = 0x04 | 0x08;",
      ),
    )
    |> render_decl_out
  assert_true(code.contains("#derive(Eq, Hash, Debug)"))
  assert_true(code.contains("ModeFlags::from_bits_truncate("))
  assert_true(code.contains("ModeFlags::rdwr()"))
  assert_true(code.contains("3U"))
  assert_true(code.contains("12U"))
  assert_true(code.contains("15U"))
}

///|
test "c_enum rejects unknown extra keys, emits try_from_c_int, and honors macro_alias" {
  let ctx = mk_decl_ctx()
  let decl = mk_enum_decl("SeekWhence", [("Set", []), ("Cur", []), ("End", [])])
  let code = elab_c_enum(ctx, mk_attr_site("c_enum", decl, "start=0, End=2"))
    |> render_decl_out
  assert_true(code.contains("pub fn SeekWhence::try_from_c_int("))
  assert_true(code.contains("2 => Some(End)"))

  match
    run_decl(
      elab_c_enum,
      ctx,
      mk_attr_site("c_enum", decl, "start=0, Endd=2", macro_alias="my_ffi"),
    ) {
    Err(msg) => {
      assert_true(msg.contains("#@my_ffi.c_enum"))
      assert_true(msg.contains("Endd"))
    }
    Ok(_) => fail("expected unknown variant error")
  }
}

///|
test "c_struct supports repr endian wrappers and wrap rejects unknown options and bad cstr types" {
  let ctx = mk_decl_ctx()
  let st_decl = mk_struct_decl("NetHdr", [
    mk_field("tag", Prim(Byte)),
    mk_field(
      "port",
      Named(@elab.TypeRef::new("graft-contrib/repr", "Be"), [Prim(UInt16)]),
    ),
    mk_field(
      "seq",
      Named(@elab.TypeRef::new("graft-contrib/repr", "Le"), [Prim(UInt)]),
    ),
    mk_field(
      "id",
      Named(@elab.TypeRef::new("graft-contrib/repr", "Transparent"), [Prim(Int)]),
    ),
  ])
  let st_code = elab_c_struct(
      ctx,
      mk_attr_site("c_struct", st_decl, "size=12, align=4"),
    )
    |> render_decl_out
  let flat_st = collapse_ws(st_code)
  assert_true(flat_st.contains("NetHdr::c_offset_port() -> Int32 { 2 }"))
  assert_true(flat_st.contains("NetHdr::c_offset_seq() -> Int32 { 4 }"))
  assert_true(flat_st.contains("NetHdr::c_offset_id() -> Int32 { 8 }"))

  match
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap",
        "bad_opt",
        "target=\"mbt_ok\"; er=\"errno\"; () -> Unit",
        macro_alias="my_ffi",
      ),
    ) {
    Err(msg) => {
      assert_true(msg.contains("@my_ffi.wrap!"))
      assert_true(msg.contains("er"))
    }
    Ok(_) => fail("expected unknown option error")
  }

  let bytes_code = elab_wrap(
      ctx,
      mk_const_site(
        "wrap", "open_bytes", "target=\"mbt_open\"; cstr=\"path\"; (path : Bytes) -> Int32",
      ),
    )
    |> render_decl_out
  assert_true(bytes_code.contains("@ffi.CString::from_bytes(path)"))

  assert_true(
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_cstr", "target=\"mbt_open\"; cstr=\"fd\"; (fd : Int32) -> Int32",
      ),
    )
    is Err(_),
  )

  match
    run_decl(
      elab_wrap,
      ctx,
      mk_const_site(
        "wrap", "bad_ref_bool", "target=\"c_check\"; (out : Ref[Bool]) -> Int32",
      ),
    ) {
    Err(msg) => assert_true(msg.contains("[F003]"))
    Ok(_) => fail("expected F003 error for Ref[Bool]")
  }

  let ide_ctx = @elab.IdeCtx::mock(pkg_name="example/app")
  let ide_enum = mk_ide_site("c_enum", "st", 2, Some(mk_enum_decl("E", [])))
  assert_true(
    ide_c_enum(ide_ctx, ide_enum).completions.any(fn(c) { c.label == "start" }),
  )
  let ide_struct = mk_ide_site(
    "c_struct",
    "si",
    2,
    Some(mk_struct_decl("S", [])),
  )
  assert_true(
    ide_c_struct(ide_ctx, ide_struct).completions.any(fn(c) {
      c.label == "size"
    }),
  )
  let ide_js = mk_ide_site("js_object", "js", 2, Some(mk_struct_decl("P", [])))
  assert_true(
    ide_js_object(ide_ctx, ide_js).completions.any(fn(c) { c.label == "js_pkg" }),
  )
}
