///|
#derive(Eq)
priv enum AuditSeverity {
  Error
  Warning
}

///|
priv struct AuditFinding {
  code : String
  severity : AuditSeverity
  file : String
  line : Int32
  start_offset : Int32
  end_offset : Int32
  message : String
  help : String
}

///|
priv struct AuditConfig {
  allow_cabi : Bool
  safe_bool_prefixes : Array[String]
}

///|
fn AuditConfig::new(
  allow_cabi~ : Bool = false,
  safe_bool_prefixes~ : Array[String] = [],
) -> AuditConfig {
  { allow_cabi, safe_bool_prefixes, }
}

///|
priv struct AuditCtx {
  type_map : Map[String, TypeKind]
  findings : Array[AuditFinding]
}

///|
fn is_variadic_libc_symbol(sym : String) -> Bool {
  match sym {
    "open"
    | "openat"
    | "fcntl"
    | "ioctl"
    | "prctl"
    | "printf"
    | "fprintf"
    | "sprintf"
    | "snprintf"
    | "sscanf"
    | "syslog"
    | "execl"
    | "execlp"
    | "execle" => true
    _ => false
  }
}

///|
fn has_safe_bool_wrapper_prefix(
  sym : String,
  extra_prefixes : Array[String],
) -> Bool {
  if sym.has_prefix("mbt_") || sym.has_prefix("moonbit_") {
    return true
  }
  for prefix in extra_prefixes {
    if !prefix.is_empty() && sym.has_prefix(prefix) {
      return true
    }
  }
  false
}

///|
fn is_primitive_type_name(name : String) -> Bool {
  match strip_pkg_prefix(name) {
    "Unit"
    | "Bool"
    | "Byte"
    | "Int16"
    | "UInt16"
    | "Int"
    | "Int32"
    | "UInt"
    | "UInt32"
    | "Int64"
    | "UInt64"
    | "Float"
    | "Double"
    | "Char" => true
    _ => false
  }
}

///|
fn AuditCtx::type_contains_bool(
  self : AuditCtx,
  ty : TypeExpr,
  depth : Int32,
) -> Bool {
  if depth > 16 {
    return false
  }
  let resolved = resolve_type_expr(ty, self.type_map, 0)
  match resolved {
    Unit => false
    Optional(inner) => self.type_contains_bool(inner, depth + 1)
    Named(name, args) => {
      if strip_pkg_prefix(name) == "Bool" {
        return true
      }
      for a in args {
        if self.type_contains_bool(a, depth + 1) {
          return true
        }
      }
      false
    }
    FuncRef(params, ret) | FnType(params, ret) => {
      for p in params {
        if self.type_contains_bool(p, depth + 1) {
          return true
        }
      }
      self.type_contains_bool(ret, depth + 1)
    }
    Tuple(elems) => {
      for e in elems {
        if self.type_contains_bool(e, depth + 1) {
          return true
        }
      }
      false
    }
  }
}

///|
fn AuditCtx::is_nullable_return_type(self : AuditCtx, ty : TypeExpr) -> Bool {
  let resolved = resolve_type_expr(ty, self.type_map, 0)
  match resolved {
    Optional(_) => true
    Named(name, _) => strip_pkg_prefix(name) == "Option"
    _ => false
  }
}

///|
fn AuditCtx::is_gc_managed_param_type(self : AuditCtx, ty : TypeExpr) -> Bool {
  let resolved = resolve_type_expr(ty, self.type_map, 0)
  match resolved {
    Unit => false
    FuncRef(_, _) => false
    Optional(_) | FnType(_, _) | Tuple(_) => true
    Named(raw_name, _) => {
      let name = strip_pkg_prefix(raw_name)
      if is_primitive_type_name(name) {
        return false
      }
      match name {
        "Bytes"
        | "String"
        | "FixedArray"
        | "Ref"
        | "Array"
        | "Option"
        | "BytesView"
        | "StringView" => true
        _ =>
          match self.type_map.get(raw_name) {
            Some(ExternalOpaque) => false
            Some(UnitEnumDecl) => false
            Some(OpaqueObject) => true
            Some(StructDecl) | Some(PayloadEnumDecl) => true
            Some(TypeAlias(inner)) => self.is_gc_managed_param_type(inner)
            None => true
          }
      }
    }
  }
}

///|
fn AuditCtx::find_struct_type_in(
  self : AuditCtx,
  ty : TypeExpr,
  depth : Int32,
) -> String? {
  if depth > 16 {
    return None
  }
  let resolved = resolve_type_expr(ty, self.type_map, 0)
  match resolved {
    Unit => None
    Optional(inner) => self.find_struct_type_in(inner, depth + 1)
    Named(raw_name, args) => {
      let short_name = strip_pkg_prefix(raw_name)
      if short_name == "BytesView" || short_name == "StringView" {
        return Some("slice struct \{raw_name}")
      }
      match self.type_map.get(raw_name) {
        Some(StructDecl) => return Some("struct \{raw_name}")
        Some(PayloadEnumDecl) => return Some("enum/suberror \{raw_name}")
        _ => ()
      }
      for a in args {
        match self.find_struct_type_in(a, depth + 1) {
          Some(found) => return Some(found)
          None => ()
        }
      }
      None
    }
    FuncRef(params, ret) | FnType(params, ret) => {
      for p in params {
        match self.find_struct_type_in(p, depth + 1) {
          Some(found) => return Some(found)
          None => ()
        }
      }
      self.find_struct_type_in(ret, depth + 1)
    }
    Tuple(elems) => {
      for e in elems {
        match self.find_struct_type_in(e, depth + 1) {
          Some(found) => return Some(found)
          None => ()
        }
      }
      None
    }
  }
}

///|
fn is_raw_type_ident(name : String) -> Bool {
  if !name.has_prefix("Raw") || name.length() <= 3 {
    return false
  }
  match name.code_unit_at(3).to_char() {
    Some(ch) => ch.is_ascii_uppercase()
    None => false
  }
}

///|
fn is_ptr_extract_callee(name : String) -> Bool {
  name.has_suffix("_raw_ptr") ||
  name.has_suffix("_addr") ||
  name.has_suffix("_ptr_of") ||
  name.has_suffix("_as_ptr") ||
  name == "raw_ptr" ||
  name == "as_ptr" ||
  name == "cstr_ptr_of"
}

///|
fn is_wait_or_select_callee(name : String) -> Bool {
  name.contains("_wait") ||
  name.contains("_select") ||
  name == "wait" ||
  name == "select"
}

///|
fn is_keep_alive_callee(name : String) -> Bool {
  name == "keep_alive" ||
  name.has_prefix("keep_alive_") ||
  name == "keepalive" ||
  name.has_prefix("keepalive_") ||
  name.has_suffix("_keep_alive") ||
  name.has_suffix("_keepalive")
}

///|
fn AuditCtx::audit_fn_body_f007(self : AuditCtx, body : FnBodyInfo) -> Unit {
  let toks = body.tokens
  let n = toks.length()
  let mut has_raw_extraction = false
  let mut has_defer_keep_alive = false
  let owners : Array[String] = []
  let wait_indices : Array[(Int32, String)] = []

  let mut i = 0
  while i < n {
    match toks[i].kind {
      Ident("defer") => {
        let mut j = i + 1
        let limit = if i + 12 < n { i + 12 } else { n }
        while j < limit {
          match toks[j].kind {
            Ident(name) if is_keep_alive_callee(name) => {
              has_defer_keep_alive = true
              break
            }
            _ => ()
          }
          j += 1
        }
      }
      Ident("FixedArray") =>
        if i + 3 < n &&
          toks[i + 1].kind == LBracket &&
          toks[i + 2].kind == Ident("UInt64") &&
          toks[i + 3].kind == RBracket {
          has_raw_extraction = true
        }
      Ident(name) =>
        if i + 1 < n && toks[i + 1].kind == LParen {
          if is_ptr_extract_callee(name) {
            has_raw_extraction = true
            let is_pkg_qualified = if i >= 2 && toks[i - 1].kind == Dot {
              let mut p = i - 2
              let mut saw_at = false
              while p >= 0 {
                match toks[p].kind {
                  At => {
                    saw_at = true
                    break
                  }
                  Ident(_) | Dot | Other("/") | Other("-") => p -= 1
                  _ => break
                }
              }
              saw_at
            } else {
              false
            }
            if i >= 2 && toks[i - 1].kind == Dot && !is_pkg_qualified {
              match toks[i - 2].kind {
                Ident(owner) =>
                  if !owners.contains(owner) {
                    owners.push(owner)
                  }
                _ => ()
              }
            } else if i + 2 < n {
              match toks[i + 2].kind {
                Ident(owner) =>
                  if !owners.contains(owner) {
                    owners.push(owner)
                  }
                _ => ()
              }
            }
          } else if is_wait_or_select_callee(name) && has_raw_extraction {
            wait_indices.push((i, name))
          }
        }
      _ => ()
    }
    i += 1
  }

  if !has_raw_extraction || has_defer_keep_alive || wait_indices.is_empty() {
    return
  }

  for entry in wait_indices {
    let (wait_idx, callee) = entry
    let mut after = wait_idx + 1
    if after < n && toks[after].kind == LParen {
      let mut depth = 1
      after += 1
      while after < n && depth > 0 {
        if toks[after].kind == LParen {
          depth += 1
        } else if toks[after].kind == RParen {
          depth -= 1
        }
        after += 1
      }
    }
    let mut protected_by_keep_alive = false
    let used_after : Map[String, Bool] = Map([])
    let mut k = after
    while k < n {
      match toks[k].kind {
        Ident(id) => {
          if is_keep_alive_callee(id) {
            protected_by_keep_alive = true
            break
          }
          if owners.contains(id) {
            used_after[id] = true
          }
        }
        _ => ()
      }
      k += 1
    }
    let all_owners_used_after = if owners.is_empty() {
      false
    } else {
      let mut ok = true
      for owner in owners {
        if !used_after.contains(owner) {
          ok = false
          break
        }
      }
      ok
    }
    if !protected_by_keep_alive && !all_owners_used_after {
      let wtok = toks[wait_idx]
      self.findings.push({
        code: "F007",
        severity: Warning,
        file: body.file,
        line: wtok.line,
        start_offset: wtok.start,
        end_offset: wtok.end,
        message: "potential Perceus eager-drop UAF in `\{body.fn_name}`: raw UInt64 pointer(s) extracted before `\{callee}(...)` without a subsequent `keep_alive` or owner reference",
        help: "call `keep_alive(owner)` (or `defer keep_alive(owner)`) after `\{callee}(...)` so Perceus cannot drop the owning GC object while C reads the raw pointer",
      })
    }
  }
}

///|
fn AuditCtx::audit_mbti_f005(
  self : AuditCtx,
  mbti_file : String,
  mbti_source : String,
) -> Unit {
  let decls = parse_mbti_source(mbti_source)
  for d in decls {
    if d.has_extern_c {
      self.findings.push({
        code: "F005",
        severity: Error,
        file: mbti_file,
        line: d.line,
        start_offset: d.start_offset,
        end_offset: d.end_offset,
        message: "public `extern \"c\"` declaration leaked in `\{mbti_file}` (`\{d.key}`)",
        help: "keep `extern \"c\"` bindings private and expose a safe MoonBit wrapper, or pass `--allow-cabi` for internal C-ABI packages",
      })
      continue
    }
    if d.has_external_attr {
      self.findings.push({
        code: "F005",
        severity: Error,
        file: mbti_file,
        line: d.line,
        start_offset: d.start_offset,
        end_offset: d.end_offset,
        message: "raw `#external` type leaked in public interface `\{mbti_file}` (`\{d.key}`)",
        help: "wrap `#external` handles in a safe opaque/newtype struct, or pass `--allow-cabi` for internal C-ABI packages",
      })
      continue
    }
    let toks = tokenize_source(d.raw_text)
    for t in toks {
      match t.kind {
        Ident(name) if is_raw_type_ident(name) => {
          self.findings.push({
            code: "F005",
            severity: Error,
            file: mbti_file,
            line: d.line,
            start_offset: d.start_offset,
            end_offset: d.end_offset,
            message: "raw FFI type `\{name}` leaked in public interface `\{mbti_file}` (`\{d.key}`)",
            help: "keep `Raw*` handle types private (`priv type`) or in an `internal/` package, or pass `--allow-cabi` if this package is a C-ABI boundary",
          })
          break
        }
        _ => ()
      }
    }
  }
}

///|
fn AuditCtx::audit_mbti_parity_f008(
  self : AuditCtx,
  primary_file : String,
  primary_source : String,
  other_file : String,
  other_source : String,
) -> Unit {
  let primary_decls = parse_mbti_source(primary_source)
  let other_decls = parse_mbti_source(other_source)
  let primary_map : Map[String, MbtiDecl] = Map([])
  let other_map : Map[String, MbtiDecl] = Map([])
  for d in primary_decls {
    primary_map[d.key] = d
  }
  for d in other_decls {
    other_map[d.key] = d
  }
  for d in primary_decls {
    match other_map.get(d.key) {
      None =>
        self.findings.push({
          code: "F008",
          severity: Error,
          file: primary_file,
          line: d.line,
          start_offset: d.start_offset,
          end_offset: d.end_offset,
          message: "multi-target `.mbti` parity mismatch: `\{d.key}` exists in `\{primary_file}` but is missing from `\{other_file}`",
          help: "ensure all target implementations export identical public API declarations",
        })
      Some(od) =>
        if d.signature != od.signature {
          self.findings.push({
            code: "F008",
            severity: Error,
            file: primary_file,
            line: d.line,
            start_offset: d.start_offset,
            end_offset: d.end_offset,
            message: "multi-target `.mbti` signature mismatch for `\{d.key}`: `\{primary_file}` has `\{d.signature}`, while `\{other_file}` has `\{od.signature}`",
            help: "align the public signature across both target `.mbti` files",
          })
        }
    }
  }
  for od in other_decls {
    if !primary_map.contains(od.key) {
      self.findings.push({
        code: "F008",
        severity: Error,
        file: other_file,
        line: od.line,
        start_offset: od.start_offset,
        end_offset: od.end_offset,
        message: "multi-target `.mbti` parity mismatch: `\{od.key}` exists in `\{other_file}` but is missing from `\{primary_file}`",
        help: "ensure all target implementations export identical public API declarations",
      })
    }
  }
}

///|
fn audit_package(
  files : Array[ParsedFile],
  config : AuditConfig,
  mbti? : FileSource,
  parity_mbti? : FileSource,
) -> Array[AuditFinding] {
  let ctx : AuditCtx = { type_map: build_type_map(files), findings: [], }

  for f in files {
    for decl in f.externs {
      if is_variadic_libc_symbol(decl.c_symbol) {
        ctx.findings.push({
          code: "F001",
          severity: Error,
          file: decl.file,
          line: decl.line,
          start_offset: decl.start_offset,
          end_offset: decl.end_offset,
          message: "direct `extern \"c\"` binding to variadic libc symbol `\{decl.c_symbol}` (`\{decl.fn_name}`) is UB on ARM64",
          help: "wrap `\{decl.c_symbol}` in a fixed-arity C helper inside `stub.c` (e.g. `mbt_\{decl.c_symbol}`) and bind the wrapper instead",
        })
      }

      if ctx.is_nullable_return_type(decl.ret_type) {
        ctx.findings.push({
          code: "F002",
          severity: Error,
          file: decl.file,
          line: decl.line,
          start_offset: decl.start_offset,
          end_offset: decl.end_offset,
          message: "`extern \"c\"` function `\{decl.fn_name}` returns `Option`/`T?`; C `NULL` crashes MoonBit reading the object header (SIGSEGV)",
          help: "use a `#borrow(out)` `Ref[T]` output parameter plus an `Int32` status code (or return an `#external` handle checked with `is_null`)",
        })
      }

      let mut uses_bool = ctx.type_contains_bool(decl.ret_type, 0)
      if !uses_bool {
        for p in decl.params {
          if ctx.type_contains_bool(p.ty, 0) {
            uses_bool = true
            break
          }
        }
      }
      if uses_bool &&
        !decl.c_symbol.is_empty() &&
        !has_safe_bool_wrapper_prefix(decl.c_symbol, config.safe_bool_prefixes) {
        ctx.findings.push({
          code: "F003",
          severity: Warning,
          file: decl.file,
          line: decl.line,
          start_offset: decl.start_offset,
          end_offset: decl.end_offset,
          message: "`extern \"c\"` function `\{decl.fn_name}` uses `Bool` with unprefixed C symbol `\{decl.c_symbol}` (4-byte `int32_t` vs 1-byte C99 `_Bool` mismatch)",
          help: "interpose a C wrapper prefixed with `mbt_`/`moonbit_` taking/returning `int32_t` (or pass `--safe-bool-prefix <PREFIX>`)",
        })
      }

      for p in decl.params {
        if ctx.is_gc_managed_param_type(p.ty) &&
          !decl.borrowed.contains(p.name) &&
          !decl.owned.contains(p.name) {
          ctx.findings.push({
            code: "F004",
            severity: Error,
            file: decl.file,
            line: decl.line,
            start_offset: p.start_offset,
            end_offset: p.end_offset,
            message: "GC-managed parameter `\{p.name}` on `extern \"c\" fn \{decl.fn_name}` is missing `#borrow(\{p.name})` or `#owned(\{p.name})`",
            help: "annotate `#borrow(\{p.name})` if C only reads during the call, or `#owned(\{p.name})` if C takes ownership and calls `moonbit_decref`",
          })
        }
      }

      let mut struct_hit : String? = ctx.find_struct_type_in(decl.ret_type, 0)
      if struct_hit is None {
        for p in decl.params {
          match ctx.find_struct_type_in(p.ty, 0) {
            Some(s) => {
              struct_hit = Some(s)
              break
            }
            None => ()
          }
        }
      }
      match struct_hit {
        Some(type_desc) =>
          ctx.findings.push({
            code: "F006",
            severity: Warning,
            file: decl.file,
            line: decl.line,
            start_offset: decl.start_offset,
            end_offset: decl.end_offset,
            message: "non-opaque MoonBit `\{type_desc}` passed directly across `extern \"c\" fn \{decl.fn_name}`",
            help: "prefer an opaque external object (`type`), `#external` handle, or `@repr.Fixed` / `Bytes` serialization for stable C ABI layout",
          })
        None => ()
      }
    }

    for body in f.fn_bodies {
      ctx.audit_fn_body_f007(body)
    }
  }

  if !config.allow_cabi {
    match mbti {
      Some(m) => ctx.audit_mbti_f005(m.file, m.source)
      None => ()
    }
  }

  match (mbti, parity_mbti) {
    (Some(p), Some(o)) =>
      ctx.audit_mbti_parity_f008(p.file, p.source, o.file, o.source)
    (None, Some(o)) =>
      ctx.findings.push({
        code: "F008",
        severity: Error,
        file: o.file,
        line: 1,
        start_offset: 0,
        end_offset: 0,
        message: "cannot check `.mbti` parity against `\{o.file}` because primary `pkg.generated.mbti` is missing",
        help: "run `moon info` in the package directory first to generate `pkg.generated.mbti`",
      })
    _ => ()
  }

  ctx.findings
}

///|
fn render_audit_findings(
  findings : Array[AuditFinding],
  sources : Array[FileSource],
  strict : Bool,
  color_level : @ansi.ColorLevel,
) -> String {
  if findings.is_empty() {
    return ""
  }
  let cache = @briar.SourceCache::new()
  for entry in sources {
    cache.add_file(entry.file, entry.source)
  }
  let reports : Array[@briar.Report] = []
  for f in findings {
    let eff_error = f.severity == Error || strict
    let report = if eff_error {
      @briar.Report::error(f.code, f.message)
    } else {
      @briar.Report::warning(f.code, f.message)
    }
    if cache.has_file(f.file) {
      let span = cache.span_from_offsets(f.file, f.start_offset, f.end_offset)
      report.push_label(span, f.code)
    } else {
      report.push_note("\{f.file}:\{f.line}")
    }
    if !f.help.is_empty() {
      report.push_help(f.help)
    }
    reports.push(report)
  }
  let cfg = @briar.RenderConfig::colored(color_level)
  @briar.render_all(reports, cache, config=cfg)
}

///|
fn count_audit_severities(
  findings : Array[AuditFinding],
  strict : Bool,
) -> (Int32, Int32) {
  let mut errors = 0
  let mut warnings = 0
  for f in findings {
    if f.severity == Error || strict {
      errors += 1
    } else {
      warnings += 1
    }
  }
  (errors, warnings)
}
