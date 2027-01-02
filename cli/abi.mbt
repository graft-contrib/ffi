///|
priv enum ParamOwnership {
  Unspecified
  Borrowed
  Owned
}

///|
priv struct HeaderResult {
  content : String
  symbol_count : Int32
  dedup_count : Int32
  conflicts : Array[String]
}

///|
priv struct TypeNotes {
  mut has_bool : Bool
  mut has_struct : Bool
}

///|
fn TypeNotes::new() -> TypeNotes {
  { has_bool: false, has_struct: false, }
}

///|
priv struct AbiEmitCtx {
  type_map : Map[String, TypeKind]
  notes : TypeNotes
  canonical : Bool
}

///|
fn AbiEmitCtx::as_canonical(self : AbiEmitCtx) -> AbiEmitCtx {
  { type_map: self.type_map, notes: self.notes, canonical: true, }
}

///|
fn is_test_source_file(name : String) -> Bool {
  name.has_suffix("_test.mbt") ||
  name.has_suffix("_wbtest.mbt") ||
  name.has_suffix("_test.gmbt") ||
  name.has_suffix("_wbtest.gmbt")
}

///|
fn select_source_files(entries : Array[String]) -> Array[String] {
  let lowered_stems : Map[String, Bool] = Map([])
  let mbt_files : Array[String] = []
  let gmbt_files : Array[String] = []
  for name in entries {
    if is_test_source_file(name) {
      continue
    }
    if name.has_suffix(".mbt") {
      mbt_files.push(name)
      if name.has_prefix("_gmbt_") {
        let stem = slice_str(name, 6, name.length() - 4)
        lowered_stems[stem] = true
      }
    } else if name.has_suffix(".gmbt") {
      gmbt_files.push(name)
    }
  }
  let selected : Array[String] = []
  for f in mbt_files {
    selected.push(f)
  }
  for f in gmbt_files {
    let stem = slice_str(f, 0, f.length() - 5)
    if !lowered_stems.contains(stem) {
      selected.push(f)
    }
  }
  selected.sort_by(fn(a, b) { a.lexical_compare(b) })
  selected
}

///|
fn basename_of(path : String) -> String {
  let mut slash_pos = -1
  for i = 0; i < path.length(); i = i + 1 {
    let ch = path.code_unit_at(i)
    if ch == 47 || ch == 92 {
      slash_pos = i
    }
  }
  if slash_pos >= 0 && slash_pos + 1 < path.length() {
    slice_str(path, slash_pos + 1, path.length())
  } else {
    path
  }
}

///|
fn make_include_guard(path_or_name : String) -> String {
  let raw_base = basename_of(path_or_name)
  let base = if raw_base.is_empty() { "STUB_ABI_H" } else { raw_base }
  let sb = StringBuilder()
  let mut prev_us = false
  let mut first = true
  for ch in base {
    if ch.is_ascii_lowercase() {
      sb.write_char(ch.to_ascii_uppercase())
      prev_us = false
    } else if ch.is_ascii_uppercase() || ch.is_ascii_digit() {
      if first && ch.is_ascii_digit() {
        sb.write_char('_')
      }
      sb.write_char(ch)
      prev_us = false
    } else if !prev_us {
      sb.write_char('_')
      prev_us = true
    }
    first = false
  }
  let guard_base = sb.to_string()
  if guard_base.is_empty() || guard_base == "_" {
    "STUB_ABI_H_INCLUDED"
  } else if guard_base.has_suffix("_INCLUDED") {
    guard_base
  } else if guard_base.has_suffix("_") {
    "\{guard_base}INCLUDED"
  } else {
    "\{guard_base}_INCLUDED"
  }
}

///|
fn sanitize_c_param_name(name : String) -> String {
  match name {
    "auto"
    | "break"
    | "case"
    | "char"
    | "const"
    | "continue"
    | "default"
    | "do"
    | "double"
    | "else"
    | "enum"
    | "extern"
    | "float"
    | "for"
    | "goto"
    | "if"
    | "inline"
    | "int"
    | "long"
    | "register"
    | "restrict"
    | "return"
    | "short"
    | "signed"
    | "sizeof"
    | "static"
    | "struct"
    | "switch"
    | "typedef"
    | "union"
    | "unsigned"
    | "void"
    | "volatile"
    | "while"
    | "_Bool"
    | "_Complex"
    | "_Imaginary"
    | "_Alignas"
    | "_Alignof"
    | "_Atomic"
    | "_Generic"
    | "_Noreturn"
    | "_Static_assert"
    | "_Thread_local" => "\{name}_"
    _ => name
  }
}

///|
fn build_type_map(files : Array[ParsedFile]) -> Map[String, TypeKind] {
  let map : Map[String, TypeKind] = Map([])
  for f in files {
    for td in f.types {
      map[td.name] = td.kind
    }
  }
  map
}

///|
fn resolve_type_expr(
  ty : TypeExpr,
  type_map : Map[String, TypeKind],
  depth : Int32,
) -> TypeExpr {
  if depth > 16 {
    return ty
  }
  match ty {
    Named(name, args) if args.is_empty() =>
      match type_map.get(name) {
        Some(TypeAlias(target)) =>
          resolve_type_expr(target, type_map, depth + 1)
        _ => ty
      }
    _ => ty
  }
}

///|
fn strip_pkg_prefix(name : String) -> String {
  let mut dot_pos = -1
  for i = 0; i < name.length(); i = i + 1 {
    if name.code_unit_at(i) == 46 {
      dot_pos = i
    }
  }
  if dot_pos >= 0 && dot_pos + 1 < name.length() {
    slice_str(name, dot_pos + 1, name.length())
  } else {
    name
  }
}

///|
fn AbiEmitCtx::map_c_base_type(
  self : AbiEmitCtx,
  ty : TypeExpr,
  ownership : ParamOwnership,
) -> String {
  let resolved = resolve_type_expr(ty, self.type_map, 0)
  match resolved {
    Unit => "void"
    Optional(_) => "void *"
    Named(raw_name, args) => {
      let name = strip_pkg_prefix(raw_name)
      match name {
        "Unit" => "void"
        "Bool" => {
          self.notes.has_bool = true
          "int32_t"
        }
        "Byte" => "uint8_t"
        "Int16" => "int16_t"
        "UInt16" => "uint16_t"
        "Int" | "Int32" => "int32_t"
        "UInt" | "UInt32" => "uint32_t"
        "Int64" => "int64_t"
        "UInt64" => "uint64_t"
        "Float" => "float"
        "Double" => "double"
        "Char" => "int32_t"
        "Bytes" =>
          if self.canonical {
            "moonbit_bytes_t"
          } else {
            match ownership {
              Borrowed => "mbt_borrowed_bytes_t"
              Owned => "mbt_owned_bytes_t"
              Unspecified => "moonbit_bytes_t"
            }
          }
        "String" =>
          if self.canonical {
            "moonbit_string_t"
          } else {
            match ownership {
              Borrowed => "mbt_borrowed_string_t"
              Owned => "mbt_owned_string_t"
              Unspecified => "moonbit_string_t"
            }
          }
        "FixedArray" | "Ref" =>
          if args.length() == 1 {
            let inner = self
              .as_canonical()
              .map_c_base_type(args[0], Unspecified)
            if inner.has_suffix("*") {
              "\{inner}*"
            } else {
              "\{inner} *"
            }
          } else {
            "void *"
          }
        "Option" => "void *"
        _ =>
          match self.type_map.get(raw_name) {
            Some(ExternalOpaque) => "void *"
            Some(OpaqueObject) =>
              if self.canonical {
                "void *"
              } else {
                match ownership {
                  Borrowed => "mbt_borrowed_obj_t"
                  Owned => "mbt_owned_obj_t"
                  Unspecified => "void *"
                }
              }
            Some(StructDecl) | Some(PayloadEnumDecl) => {
              self.notes.has_struct = true
              if self.canonical {
                "void *"
              } else {
                match ownership {
                  Borrowed => "mbt_borrowed_obj_t"
                  Owned => "mbt_owned_obj_t"
                  Unspecified => "void *"
                }
              }
            }
            Some(UnitEnumDecl) => "int32_t"
            Some(TypeAlias(inner)) => self.map_c_base_type(inner, ownership)
            None => {
              if !name.has_prefix("Raw") {
                self.notes.has_struct = true
              }
              if self.canonical {
                "void *"
              } else {
                match ownership {
                  Borrowed => "mbt_borrowed_obj_t"
                  Owned => "mbt_owned_obj_t"
                  Unspecified => "void *"
                }
              }
            }
          }
      }
    }
    FuncRef(_, _) | FnType(_, _) => "void *"
    Tuple(_) => {
      self.notes.has_struct = true
      "void *"
    }
  }
}

///|
fn AbiEmitCtx::format_c_param(
  self : AbiEmitCtx,
  ty : TypeExpr,
  name : String,
  ownership : ParamOwnership,
) -> String {
  let resolved = resolve_type_expr(ty, self.type_map, 0)
  match resolved {
    FuncRef(fn_params, fn_ret) => {
      let canon = self.as_canonical()
      let ret_str = canon.map_c_base_type(fn_ret, Unspecified)
      let params_str = if fn_params.is_empty() {
        "void"
      } else {
        let sb = StringBuilder()
        for i = 0; i < fn_params.length(); i = i + 1 {
          if i > 0 {
            sb.write_string(", ")
          }
          sb.write_string(canon.format_c_param(fn_params[i], "", Unspecified))
        }
        sb.to_string()
      }
      let safe_name = if self.canonical || name.is_empty() {
        ""
      } else {
        sanitize_c_param_name(name)
      }
      if ret_str.has_suffix("*") {
        "\{ret_str}(*\{safe_name})(\{params_str})"
      } else {
        "\{ret_str} (*\{safe_name})(\{params_str})"
      }
    }
    _ => {
      let c_ty = self.map_c_base_type(resolved, ownership)
      if self.canonical || name.is_empty() {
        c_ty
      } else {
        let safe_name = sanitize_c_param_name(name)
        if c_ty.has_suffix("*") {
          "\{c_ty}\{safe_name}"
        } else {
          "\{c_ty} \{safe_name}"
        }
      }
    }
  }
}

///|
fn param_ownership_for(
  decl : ExternDecl,
  param_name : String,
) -> ParamOwnership {
  if decl.borrowed.contains(param_name) {
    Borrowed
  } else if decl.owned.contains(param_name) {
    Owned
  } else {
    Unspecified
  }
}

///|
fn format_c_prototype(
  decl : ExternDecl,
  type_map : Map[String, TypeKind],
  canonical : Bool,
) -> (String, TypeNotes) {
  let notes = TypeNotes::new()
  let ctx : AbiEmitCtx = { type_map, notes, canonical, }
  let params_str = if decl.params.is_empty() {
    "void"
  } else {
    let sb = StringBuilder()
    for i = 0; i < decl.params.length(); i = i + 1 {
      if i > 0 {
        sb.write_string(", ")
      }
      let p = decl.params[i]
      let own = param_ownership_for(decl, p.name)
      sb.write_string(ctx.format_c_param(p.ty, p.name, own))
    }
    sb.to_string()
  }
  let resolved_ret = resolve_type_expr(decl.ret_type, type_map, 0)
  let proto = match resolved_ret {
    FuncRef(fn_params, fn_ret) => {
      let canon = ctx.as_canonical()
      let inner_ret = canon.map_c_base_type(fn_ret, Unspecified)
      let inner_params = if fn_params.is_empty() {
        "void"
      } else {
        let sb = StringBuilder()
        for i = 0; i < fn_params.length(); i = i + 1 {
          if i > 0 {
            sb.write_string(", ")
          }
          sb.write_string(canon.format_c_param(fn_params[i], "", Unspecified))
        }
        sb.to_string()
      }
      if inner_ret.has_suffix("*") {
        "\{inner_ret}(*\{decl.c_symbol}(\{params_str}))(\{inner_params});"
      } else {
        "\{inner_ret} (*\{decl.c_symbol}(\{params_str}))(\{inner_params});"
      }
    }
    _ => {
      let ret_ty = ctx.map_c_base_type(resolved_ret, Unspecified)
      if ret_ty.has_suffix("*") {
        "\{ret_ty}\{decl.c_symbol}(\{params_str});"
      } else {
        "\{ret_ty} \{decl.c_symbol}(\{params_str});"
      }
    }
  }
  (proto, notes)
}

///|
fn generate_c_header(
  files : Array[ParsedFile],
  guard_source : String,
  prefix : String,
) -> HeaderResult {
  let type_map = build_type_map(files)
  let guard_name = make_include_guard(guard_source)
  let sb = StringBuilder()
  sb.write_string("/* Generated by ffi-cli gen-header. DO NOT EDIT. */\n")
  sb.write_string("#ifndef \{guard_name}\n")
  sb.write_string("#define \{guard_name}\n\n")
  sb.write_string("#include <moonbit.h>\n")
  sb.write_string("#include <stdint.h>\n")
  sb.write_string("#include <stddef.h>\n\n")
  sb.write_string(
    "_Static_assert(sizeof(int32_t) == 4, \"MoonBit Int32 ABI requires 4-byte int32_t\");\n",
  )
  sb.write_string(
    "_Static_assert(sizeof(int64_t) == 8, \"MoonBit Int64 ABI requires 8-byte int64_t\");\n",
  )
  sb.write_string(
    "_Static_assert(sizeof(void *) >= 4, \"MoonBit pointer ABI requires >= 4-byte void *\");\n\n",
  )
  sb.write_string(
    "/* Transparent semantic ownership typedefs (identical C11 ABI to moonbit.h types). */\n",
  )
  sb.write_string("typedef moonbit_bytes_t mbt_borrowed_bytes_t;\n")
  sb.write_string("typedef moonbit_bytes_t mbt_owned_bytes_t;\n")
  sb.write_string("typedef moonbit_string_t mbt_borrowed_string_t;\n")
  sb.write_string("typedef moonbit_string_t mbt_owned_string_t;\n")
  sb.write_string("typedef void *mbt_borrowed_obj_t;\n")
  sb.write_string("typedef void *mbt_owned_obj_t;\n\n")
  sb.write_string("#ifdef __cplusplus\n")
  sb.write_string("extern \"C\" {\n")
  sb.write_string("#endif\n")

  let seen_canonical : Map[String, (String, String, Int32)] = Map([])
  let conflicts : Array[String] = []
  let mut symbol_count = 0
  let mut dedup_count = 0

  for f in files {
    let mut file_header_emitted = false
    for decl in f.externs {
      if decl.c_symbol.is_empty() || decl.has_inline_body {
        continue
      }
      if !prefix.is_empty() && !decl.c_symbol.has_prefix(prefix) {
        continue
      }
      let (canon, _) = format_c_prototype(decl, type_map, true)
      match seen_canonical.get(decl.c_symbol) {
        Some((prev_canon, prev_file, prev_line)) =>
          if prev_canon == canon {
            dedup_count += 1
            continue
          } else {
            conflicts.push(
              "conflicting C ABI signature for symbol '\{decl.c_symbol}': \{prev_file}:\{prev_line} (`\{prev_canon}`) vs \{decl.file}:\{decl.line} (`\{canon}`)",
            )
            continue
          }
        None => seen_canonical[decl.c_symbol] = (canon, decl.file, decl.line)
      }
      if !file_header_emitted {
        sb.write_string("\n/* Source: \{basename_of(f.file)} */\n")
        file_header_emitted = true
      }
      let (proto, notes) = format_c_prototype(decl, type_map, false)
      if notes.has_bool {
        sb.write_string(
          "/* note: MoonBit Bool is 4-byte int32_t, not C99 _Bool */\n",
        )
      }
      if notes.has_struct {
        sb.write_string("/* note: MoonBit struct passed as opaque void * */\n")
      }
      sb.write_string("MOONBIT_FFI_EXPORT ")
      sb.write_string(proto)
      sb.write_char('\n')
      symbol_count += 1
    }
  }

  sb.write_string("\n#ifdef __cplusplus\n")
  sb.write_string("}\n")
  sb.write_string("#endif\n\n")
  sb.write_string("#endif /* \{guard_name} */\n")
  { content: sb.to_string(), symbol_count, dedup_count, conflicts, }
}

///|
fn split_lines(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut pos = 0
  while pos <= n {
    let start = pos
    while pos < n && s.code_unit_at(pos) != 10 {
      pos += 1
    }
    let end = if pos > start && s.code_unit_at(pos - 1) == 13 {
      pos - 1
    } else {
      pos
    }
    out.push(slice_str(s, start, end))
    if pos >= n {
      break
    }
    pos += 1
  }
  out
}

///|
fn format_header_diff(
  out_path : String,
  expected : String,
  actual : String,
) -> String {
  let exp_lines = split_lines(expected)
  let act_lines = split_lines(actual)
  let max_len = if exp_lines.length() > act_lines.length() {
    exp_lines.length()
  } else {
    act_lines.length()
  }
  let sb = StringBuilder()
  sb.write_string(
    "header drift detected in '\{out_path}' (expected \{exp_lines.length()} lines, found \{act_lines.length()} lines):\n",
  )
  let mut shown = 0
  let mut total_diffs = 0
  for i = 0; i < max_len; i = i + 1 {
    let exp_l = if i < exp_lines.length() { Some(exp_lines[i]) } else { None }
    let act_l = if i < act_lines.length() { Some(act_lines[i]) } else { None }
    if exp_l != act_l {
      total_diffs += 1
      if shown < 16 {
        let lno = i + 1
        match act_l {
          Some(l) => sb.write_string("  - L\{lno} (actual):   \{l}\n")
          None => ()
        }
        match exp_l {
          Some(l) => sb.write_string("  + L\{lno} (expected): \{l}\n")
          None => ()
        }
        shown += 1
      }
    }
  }
  if total_diffs > shown {
    sb.write_string("  ... and \{total_diffs - shown} more differing line(s)\n")
  }
  sb.to_string()
}
