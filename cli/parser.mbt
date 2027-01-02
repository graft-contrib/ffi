///|
priv struct Parser {
  file : String
  tokens : Array[Token]
  mut pos : Int32
}

///|
fn Parser::new(file : String, tokens : Array[Token]) -> Parser {
  { file, tokens, pos: 0, }
}

///|
fn Parser::peek(self : Parser) -> Token {
  if self.pos < self.tokens.length() {
    self.tokens[self.pos]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::peek_at(self : Parser, offset : Int32) -> Token {
  let idx = self.pos + offset
  if idx >= 0 && idx < self.tokens.length() {
    self.tokens[idx]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::advance(self : Parser) -> Token {
  let tok = self.peek()
  if self.pos < self.tokens.length() - 1 {
    self.pos += 1
  }
  tok
}

///|
fn Parser::is_eof(self : Parser) -> Bool {
  self.peek().kind == Eof
}

///|
fn Parser::eat_ident(self : Parser, name : String) -> Bool {
  if self.peek().kind == Ident(name) {
    ignore(self.advance())
    true
  } else {
    false
  }
}

///|
fn Parser::skip_balanced(
  self : Parser,
  open : TokenKind,
  close : TokenKind,
) -> Unit {
  if self.peek().kind != open {
    return
  }
  ignore(self.advance())
  let mut depth = 1
  while !self.is_eof() && depth > 0 {
    let k = self.advance().kind
    if k == open || (open == HashLParen && k == LParen) {
      depth += 1
    } else if k == close {
      depth -= 1
    }
  }
}

///|
fn Parser::collect_balanced_tokens(
  self : Parser,
  open : TokenKind,
  close : TokenKind,
) -> Array[Token] {
  let out : Array[Token] = []
  if self.peek().kind != open {
    return out
  }
  out.push(self.advance())
  let mut depth = 1
  while !self.is_eof() && depth > 0 {
    let tok = self.advance()
    out.push(tok)
    if tok.kind == open {
      depth += 1
    } else if tok.kind == close {
      depth -= 1
    }
  }
  out
}

///|
priv struct AttrBundle {
  is_external : Bool
  borrowed : Array[String]
  owned : Array[String]
  start_offset : Int32
  has_any : Bool
}

///|
fn Parser::parse_attr_name_list(self : Parser, target : Array[String]) -> Unit {
  if self.peek().kind != LParen {
    return
  }
  ignore(self.advance())
  let mut depth = 1
  while !self.is_eof() && depth > 0 {
    match self.peek().kind {
      LParen => {
        depth += 1
        ignore(self.advance())
      }
      RParen => {
        depth -= 1
        ignore(self.advance())
      }
      Ident(name) if depth == 1 => {
        target.push(name)
        ignore(self.advance())
      }
      _ => ignore(self.advance())
    }
  }
}

///|
fn Parser::parse_leading_attrs(self : Parser) -> AttrBundle {
  let mut is_external = false
  let borrowed : Array[String] = []
  let owned : Array[String] = []
  let mut start_offset = 0
  let mut has_any = false
  while !self.is_eof() {
    match self.peek().kind {
      HashAttr(name) => {
        let tok = self.advance()
        if !has_any {
          start_offset = tok.start
          has_any = true
        }
        if name == "external" {
          is_external = true
          if self.peek().kind == LParen {
            self.skip_balanced(LParen, RParen)
          }
        } else if name == "borrow" {
          self.parse_attr_name_list(borrowed)
        } else if name == "owned" {
          self.parse_attr_name_list(owned)
        } else if self.peek().kind == LParen {
          self.skip_balanced(LParen, RParen)
        }
      }
      HashGraftAttr(_) => {
        let tok = self.advance()
        if !has_any {
          start_offset = tok.start
          has_any = true
        }
        if self.peek().kind == LParen {
          self.skip_balanced(LParen, RParen)
        }
      }
      _ => break
    }
  }
  { is_external, borrowed, owned, start_offset, has_any, }
}

///|
fn Parser::parse_type_expr(self : Parser) -> TypeExpr {
  let base = self.parse_type_atom()
  let mut ty = if self.peek().kind == Arrow {
    ignore(self.advance())
    let ret = self.parse_type_expr()
    match base {
      Tuple(args) => FnType(args, ret)
      Unit => FnType([], ret)
      other => FnType([other], ret)
    }
  } else {
    base
  }
  while self.peek().kind == Question {
    ignore(self.advance())
    ty = Optional(ty)
  }
  if self.peek().kind == Ident("raise") {
    ignore(self.advance())
    if self.peek().kind == Question {
      ignore(self.advance())
    } else if self.peek().kind != Comma &&
      self.peek().kind != RParen &&
      self.peek().kind != RBracket &&
      self.peek().kind != Eq &&
      self.peek().kind != LBrace {
      ignore(self.parse_type_atom())
    }
  } else if self.peek().kind == Ident("noraise") {
    ignore(self.advance())
  }
  ty
}

///|
fn Parser::parse_type_atom(self : Parser) -> TypeExpr {
  match self.peek().kind {
    HashLParen => {
      self.skip_balanced(HashLParen, RParen)
      Named("#tuple", [])
    }
    LParen => {
      ignore(self.advance())
      if self.peek().kind == RParen {
        ignore(self.advance())
        return Unit
      }
      let elems : Array[TypeExpr] = []
      while !self.is_eof() && self.peek().kind != RParen {
        if self.peek().kind is Ident(_) && self.peek_at(1).kind == Colon {
          ignore(self.advance())
          ignore(self.advance())
        }
        elems.push(self.parse_type_expr())
        if self.peek().kind == Comma {
          ignore(self.advance())
        } else {
          break
        }
      }
      if self.peek().kind == RParen {
        ignore(self.advance())
      }
      if self.peek().kind == Arrow {
        ignore(self.advance())
        let ret = self.parse_type_expr()
        FnType(elems, ret)
      } else if elems.length() == 1 {
        elems[0]
      } else {
        Tuple(elems)
      }
    }
    At => {
      ignore(self.advance())
      let sb = StringBuilder()
      sb.write_char('@')
      while !self.is_eof() {
        match self.peek().kind {
          Ident(seg) => {
            sb.write_string(seg)
            ignore(self.advance())
          }
          Dot => {
            sb.write_char('.')
            ignore(self.advance())
          }
          Other("/") => {
            sb.write_char('/')
            ignore(self.advance())
          }
          Other("-") => {
            sb.write_char('-')
            ignore(self.advance())
          }
          _ => break
        }
      }
      self.parse_type_args_after_name(sb.to_string())
    }
    Ident(name) => {
      ignore(self.advance())
      let full_name = if self.peek().kind == DoubleColon {
        let sb = StringBuilder()
        sb.write_string(name)
        while self.peek().kind == DoubleColon {
          ignore(self.advance())
          sb.write_string("::")
          match self.peek().kind {
            Ident(seg) => {
              sb.write_string(seg)
              ignore(self.advance())
            }
            _ => break
          }
        }
        sb.to_string()
      } else {
        name
      }
      if full_name == "Unit" {
        Unit
      } else {
        self.parse_type_args_after_name(full_name)
      }
    }
    _ => {
      ignore(self.advance())
      Named("_", [])
    }
  }
}

///|
fn Parser::parse_type_args_after_name(self : Parser, name : String) -> TypeExpr {
  if self.peek().kind != LBracket {
    return Named(name, [])
  }
  ignore(self.advance())
  let args : Array[TypeExpr] = []
  while !self.is_eof() && self.peek().kind != RBracket {
    args.push(self.parse_type_expr())
    if self.peek().kind == Comma {
      ignore(self.advance())
    } else {
      break
    }
  }
  if self.peek().kind == RBracket {
    ignore(self.advance())
  }
  if name == "FuncRef" && args.length() == 1 {
    match args[0] {
      FnType(fn_params, fn_ret) => FuncRef(fn_params, fn_ret)
      other => FuncRef([], other)
    }
  } else {
    Named(name, args)
  }
}

///|
fn Parser::skip_visibility(self : Parser) -> Unit {
  if self.eat_ident("pub") {
    if self.peek().kind == LParen {
      self.skip_balanced(LParen, RParen)
    }
  } else {
    ignore(self.eat_ident("priv"))
  }
}

///|
fn Parser::parse_extern_decl(
  self : Parser,
  attrs : AttrBundle,
  decl_start : Int32,
  decl_line : Int32,
) -> ExternDecl? {
  let abi = match self.peek().kind {
    Str(s) => {
      ignore(self.advance())
      s
    }
    _ => return None
  }
  ignore(self.eat_ident("fn"))
  if self.peek().kind == LBracket {
    self.skip_balanced(LBracket, RBracket)
  }
  let fn_name = match self.peek().kind {
    Ident(n) => {
      ignore(self.advance())
      if self.peek().kind == DoubleColon {
        ignore(self.advance())
        match self.peek().kind {
          Ident(m) => {
            ignore(self.advance())
            "\{n}::\{m}"
          }
          _ => n
        }
      } else {
        n
      }
    }
    _ => return None
  }
  let params : Array[ExternParam] = []
  if self.peek().kind == LParen {
    ignore(self.advance())
    let mut param_idx = 0
    while !self.is_eof() && self.peek().kind != RParen {
      let p_start = self.peek().start
      let is_named_param = match self.peek().kind {
        Ident(_) => {
          let next_k = self.peek_at(1).kind
          next_k == Colon || next_k == Tilde || next_k == Question
        }
        _ => false
      }
      let (raw_name, p_ty) = if is_named_param {
        let n = match self.advance().kind {
          Ident(id) => id
          _ => "_"
        }
        if self.peek().kind == Tilde || self.peek().kind == Question {
          ignore(self.advance())
        }
        let ty = if self.peek().kind == Colon {
          ignore(self.advance())
          self.parse_type_expr()
        } else {
          Named("_", [])
        }
        (n, ty)
      } else {
        ("_", self.parse_type_expr())
      }
      if self.peek().kind == Eq {
        ignore(self.advance())
        let mut depth = 0
        while !self.is_eof() {
          let k = self.peek().kind
          if depth == 0 && (k == Comma || k == RParen) {
            break
          }
          if k == LParen || k == LBracket || k == LBrace {
            depth += 1
          } else if k == RParen || k == RBracket || k == RBrace {
            if depth > 0 {
              depth -= 1
            }
          }
          ignore(self.advance())
        }
      }
      let p_end = self.peek().start
      let clean_name = if raw_name == "_" {
        "arg\{param_idx}"
      } else {
        raw_name
      }
      params.push({
        name: clean_name,
        ty: p_ty,
        start_offset: p_start,
        end_offset: p_end,
      })
      param_idx += 1
      if self.peek().kind == Comma {
        ignore(self.advance())
      } else {
        break
      }
    }
    if self.peek().kind == RParen {
      ignore(self.advance())
    }
  }
  let ret_type = if self.peek().kind == Arrow {
    ignore(self.advance())
    self.parse_type_expr()
  } else {
    Unit
  }
  let mut c_symbol = ""
  let mut has_inline_body = false
  let mut decl_end = self.peek().end
  if self.peek().kind == Eq {
    ignore(self.advance())
    match self.peek().kind {
      Str(sym) => {
        let tok = self.advance()
        c_symbol = sym
        decl_end = tok.end
        while self.peek().kind is (Str(_) | MultilineStr(_)) {
          let extra = self.advance()
          decl_end = extra.end
          has_inline_body = true
        }
      }
      MultilineStr(_) => {
        has_inline_body = true
        while self.peek().kind is (MultilineStr(_) | Str(_)) {
          let extra = self.advance()
          decl_end = extra.end
        }
      }
      _ => ()
    }
  } else if self.peek().kind == LBrace {
    has_inline_body = true
    let start_pos = self.pos
    self.skip_balanced(LBrace, RBrace)
    if self.pos > start_pos {
      decl_end = self.tokens[self.pos - 1].end
    }
  }
  if abi != "c" && abi != "C" {
    return None
  }
  Some({
    file: self.file,
    fn_name,
    c_symbol,
    params,
    ret_type,
    borrowed: attrs.borrowed,
    owned: attrs.owned,
    has_inline_body,
    line: decl_line,
    start_offset: decl_start,
    end_offset: decl_end,
  })
}

///|
fn Parser::parse_fn_decl(self : Parser) -> FnBodyInfo? {
  if self.peek().kind == LBracket {
    self.skip_balanced(LBracket, RBracket)
  }
  let fn_name = match self.peek().kind {
    Ident(n) => {
      ignore(self.advance())
      if self.peek().kind == DoubleColon {
        ignore(self.advance())
        match self.peek().kind {
          Ident(m) => {
            ignore(self.advance())
            "\{n}::\{m}"
          }
          _ => n
        }
      } else {
        n
      }
    }
    _ => ""
  }
  while !self.is_eof() {
    match self.peek().kind {
      LParen => self.skip_balanced(LParen, RParen)
      LBracket => self.skip_balanced(LBracket, RBracket)
      LBrace => {
        let body_tokens = self.collect_balanced_tokens(LBrace, RBrace)
        return Some({ file: self.file, fn_name, tokens: body_tokens, })
      }
      Eq => {
        ignore(self.advance())
        break
      }
      _ => ignore(self.advance())
    }
  }
  None
}

///|
fn parse_mbt_source(file : String, source : String) -> ParsedFile {
  let tokens = tokenize_source(source)
  let p = Parser::new(file, tokens)
  let types : Array[TypeDecl] = []
  let externs : Array[ExternDecl] = []
  let fn_bodies : Array[FnBodyInfo] = []
  while !p.is_eof() {
    let attrs = p.parse_leading_attrs()
    if p.is_eof() {
      break
    }
    let item_tok = p.peek()
    let decl_start = if attrs.has_any {
      attrs.start_offset
    } else {
      item_tok.start
    }
    p.skip_visibility()
    ignore(p.eat_ident("async"))
    match p.peek().kind {
      Ident("extern") => {
        let ext_tok = p.advance()
        match p.parse_extern_decl(attrs, decl_start, ext_tok.line) {
          Some(decl) => externs.push(decl)
          None => ()
        }
      }
      Ident("type") => {
        ignore(p.advance())
        if p.peek().kind is Ident(name) {
          ignore(p.advance())
          if p.peek().kind == LBracket {
            p.skip_balanced(LBracket, RBracket)
          }
          if p.peek().kind == Eq {
            ignore(p.advance())
            let aliased = p.parse_type_expr()
            types.push({ name, kind: TypeAlias(aliased), })
          } else if p.peek().kind == LParen {
            p.skip_balanced(LParen, RParen)
            types.push({
              name,
              kind: if attrs.is_external {
                ExternalOpaque
              } else {
                StructDecl
              },
            })
          } else {
            types.push({
              name,
              kind: if attrs.is_external {
                ExternalOpaque
              } else {
                OpaqueObject
              },
            })
          }
        }
      }
      Ident("typealias") => {
        ignore(p.advance())
        let first_ty = p.parse_type_expr()
        if p.eat_ident("as") {
          if p.peek().kind is Ident(name) {
            ignore(p.advance())
            types.push({ name, kind: TypeAlias(first_ty), })
          }
        } else if p.peek().kind == Eq {
          ignore(p.advance())
          let target_ty = p.parse_type_expr()
          match first_ty {
            Named(name, _) => types.push({ name, kind: TypeAlias(target_ty), })
            _ => ()
          }
        }
      }
      Ident("struct") => {
        ignore(p.advance())
        if p.peek().kind is Ident(name) {
          ignore(p.advance())
          if p.peek().kind == LBracket {
            p.skip_balanced(LBracket, RBracket)
          }
          if p.peek().kind == LBrace {
            p.skip_balanced(LBrace, RBrace)
          } else if p.peek().kind == LParen {
            p.skip_balanced(LParen, RParen)
          }
          types.push({ name, kind: StructDecl, })
        }
      }
      Ident("enum") => {
        ignore(p.advance())
        if p.peek().kind is Ident(name) {
          ignore(p.advance())
          if p.peek().kind == LBracket {
            p.skip_balanced(LBracket, RBracket)
          }
          let mut has_payload = false
          if p.peek().kind == LBrace {
            let body_toks = p.collect_balanced_tokens(LBrace, RBrace)
            let mut bi = 0
            while bi < body_toks.length() {
              match body_toks[bi].kind {
                HashAttr(_) | HashGraftAttr(_) => {
                  bi += 1
                  if bi < body_toks.length() && body_toks[bi].kind == LParen {
                    let mut adepth = 1
                    bi += 1
                    while bi < body_toks.length() && adepth > 0 {
                      if body_toks[bi].kind == LParen {
                        adepth += 1
                      } else if body_toks[bi].kind == RParen {
                        adepth -= 1
                      }
                      bi += 1
                    }
                  }
                }
                LParen => {
                  has_payload = true
                  break
                }
                _ => bi += 1
              }
            }
          } else if p.peek().kind == LParen {
            has_payload = true
            p.skip_balanced(LParen, RParen)
          }
          types.push({
            name,
            kind: if has_payload {
              PayloadEnumDecl
            } else {
              UnitEnumDecl
            },
          })
        }
      }
      Ident("suberror") => {
        ignore(p.advance())
        if p.peek().kind is Ident(name) {
          ignore(p.advance())
          if p.peek().kind == LBracket {
            p.skip_balanced(LBracket, RBracket)
          }
          if p.peek().kind == LBrace {
            p.skip_balanced(LBrace, RBrace)
          } else if p.peek().kind == LParen {
            p.skip_balanced(LParen, RParen)
          }
          types.push({ name, kind: PayloadEnumDecl, })
        }
      }
      Ident("fn") => {
        ignore(p.advance())
        match p.parse_fn_decl() {
          Some(info) => fn_bodies.push(info)
          None => ()
        }
      }
      Ident("test") => {
        ignore(p.advance())
        while !p.is_eof() && p.peek().kind != LBrace {
          ignore(p.advance())
        }
        p.skip_balanced(LBrace, RBrace)
      }
      LBrace => p.skip_balanced(LBrace, RBrace)
      LParen => p.skip_balanced(LParen, RParen)
      LBracket => p.skip_balanced(LBracket, RBracket)
      _ => ignore(p.advance())
    }
  }
  { file, types, externs, fn_bodies, }
}

///|
fn extract_mbti_key(sig : String) -> String {
  let tokens = tokenize_source(sig)
  let mut i = 0
  while i < tokens.length() {
    match tokens[i].kind {
      HashAttr(_) | HashGraftAttr(_) => {
        i += 1
        if i < tokens.length() && tokens[i].kind == LParen {
          let mut depth = 1
          i += 1
          while i < tokens.length() && depth > 0 {
            if tokens[i].kind == LParen {
              depth += 1
            } else if tokens[i].kind == RParen {
              depth -= 1
            }
            i += 1
          }
        }
      }
      _ => break
    }
  }
  if i < tokens.length() && tokens[i].kind == Ident("pub") {
    i += 1
    if i < tokens.length() && tokens[i].kind == LParen {
      let mut depth = 1
      i += 1
      while i < tokens.length() && depth > 0 {
        if tokens[i].kind == LParen {
          depth += 1
        } else if tokens[i].kind == RParen {
          depth -= 1
        }
        i += 1
      }
    }
  }
  if i < tokens.length() && tokens[i].kind == Ident("async") {
    i += 1
  }
  if i >= tokens.length() {
    return sig
  }
  match tokens[i].kind {
    Ident("fn") => {
      i += 1
      if i < tokens.length() && tokens[i].kind == LBracket {
        let mut depth = 1
        i += 1
        while i < tokens.length() && depth > 0 {
          if tokens[i].kind == LBracket {
            depth += 1
          } else if tokens[i].kind == RBracket {
            depth -= 1
          }
          i += 1
        }
      }
      let sb = StringBuilder()
      sb.write_string("fn ")
      while i < tokens.length() {
        match tokens[i].kind {
          Ident(seg) => {
            sb.write_string(seg)
            i += 1
          }
          DoubleColon => {
            sb.write_string("::")
            i += 1
          }
          _ => break
        }
      }
      sb.to_string()
    }
    Ident("const") | Ident("let") => {
      let kw = match tokens[i].kind {
        Ident(k) => k
        _ => "const"
      }
      i += 1
      match tokens[i].kind {
        Ident(name) => "\{kw} \{name}"
        _ => sig
      }
    }
    Ident("type")
    | Ident("struct")
    | Ident("enum")
    | Ident("suberror")
    | Ident("trait")
    | Ident("typealias") => {
      let kw = match tokens[i].kind {
        Ident(k) => k
        _ => "type"
      }
      i += 1
      match tokens[i].kind {
        Ident(name) => "\{kw} \{name}"
        _ => sig
      }
    }
    Ident("impl") => sig
    _ => sig
  }
}

///|
priv struct SourceLine {
  text : String
  line : Int32
  start : Int32
  end : Int32
}

///|
fn parse_mbti_source(source : String) -> Array[MbtiDecl] {
  let decls : Array[MbtiDecl] = []
  let lines : Array[SourceLine] = []
  let n = source.length()
  let mut pos = 0
  let mut line_no = 1
  while pos <= n {
    let start = pos
    while pos < n && source.code_unit_at(pos) != 10 {
      pos += 1
    }
    let raw_end = if pos > start && source.code_unit_at(pos - 1) == 13 {
      pos - 1
    } else {
      pos
    }
    lines.push({
      text: slice_str(source, start, raw_end),
      line: line_no,
      start,
      end: raw_end,
    })
    if pos >= n {
      break
    }
    pos += 1
    line_no += 1
  }
  let mut idx = 0
  let mut in_import = false
  let pending_attrs : Array[String] = []
  let mut pending_start = -1
  let mut pending_line = 0
  let mut pending_external = false
  while idx < lines.length() {
    let cur = lines[idx]
    let trimmed = cur.text.trim().to_owned()
    if trimmed.is_empty() || trimmed.has_prefix("//") {
      idx += 1
      continue
    }
    if in_import {
      if trimmed.has_prefix("}") {
        in_import = false
      }
      idx += 1
      continue
    }
    if trimmed.has_prefix("package ") {
      idx += 1
      continue
    }
    if trimmed.has_prefix("import ") ||
      trimmed == "import{" ||
      trimmed == "import {" {
      if !trimmed.contains("}") {
        in_import = true
      }
      idx += 1
      continue
    }
    if trimmed.has_prefix("#") && !trimmed.has_prefix("#(") {
      if pending_start < 0 {
        pending_start = cur.start
        pending_line = cur.line
      }
      if trimmed == "#external" || trimmed.has_prefix("#external(") {
        pending_external = true
      }
      pending_attrs.push(trimmed)
      idx += 1
      continue
    }
    let decl_start = if pending_start >= 0 { pending_start } else { cur.start }
    let decl_line = if pending_start >= 0 { pending_line } else { cur.line }
    let mut decl_end = cur.end
    let sb = StringBuilder()
    for attr in pending_attrs {
      sb.write_string(attr)
      sb.write_char(' ')
    }
    sb.write_string(trimmed)
    let mut brace_depth = 0
    for k = 0; k < trimmed.length(); k = k + 1 {
      let c = trimmed.code_unit_at(k)
      if c == 123 {
        brace_depth += 1
      } else if c == 125 {
        brace_depth -= 1
      }
    }
    while brace_depth > 0 && idx + 1 < lines.length() {
      idx += 1
      let next = lines[idx]
      let next_trim = next.text.trim().to_owned()
      sb.write_char('\n')
      sb.write_string(next.text)
      decl_end = next.end
      for k = 0; k < next_trim.length(); k = k + 1 {
        let c = next_trim.code_unit_at(k)
        if c == 123 {
          brace_depth += 1
        } else if c == 125 {
          brace_depth -= 1
        }
      }
    }
    let raw_text = sb.to_string()
    let norm = normalize_ws(raw_text)
    let has_extern_c = norm.contains("extern \"c\"") ||
      norm.contains("extern \"C\"")
    let key = extract_mbti_key(norm)
    decls.push({
      key,
      signature: norm,
      raw_text,
      line: decl_line,
      start_offset: decl_start,
      end_offset: decl_end,
      has_external_attr: pending_external,
      has_extern_c,
    })
    pending_attrs.clear()
    pending_start = -1
    pending_line = 0
    pending_external = false
    idx += 1
  }
  decls
}
