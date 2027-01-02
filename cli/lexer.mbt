///|
#derive(Eq)
priv enum TokenKind {
  Ident(String)
  Str(String)
  MultilineStr(String)
  HashAttr(String)
  HashGraftAttr(String)
  HashLParen
  LParen
  RParen
  LBracket
  RBracket
  LBrace
  RBrace
  Comma
  Colon
  DoubleColon
  Arrow
  Eq
  Question
  Dot
  At
  Semi
  Tilde
  Bang
  Other(String)
  Eof
}

///|
priv struct Token {
  kind : TokenKind
  start : Int32
  end : Int32
  line : Int32
}

///|
priv struct FileSource {
  file : String
  source : String
}

///|
priv enum TypeExpr {
  Unit
  Named(String, Array[TypeExpr])
  Optional(TypeExpr)
  FuncRef(Array[TypeExpr], TypeExpr)
  FnType(Array[TypeExpr], TypeExpr)
  Tuple(Array[TypeExpr])
}

///|
priv enum TypeKind {
  ExternalOpaque
  OpaqueObject
  StructDecl
  UnitEnumDecl
  PayloadEnumDecl
  TypeAlias(TypeExpr)
}

///|
priv struct TypeDecl {
  name : String
  kind : TypeKind
}

///|
priv struct ExternParam {
  name : String
  ty : TypeExpr
  start_offset : Int32
  end_offset : Int32
}

///|
priv struct ExternDecl {
  file : String
  fn_name : String
  c_symbol : String
  params : Array[ExternParam]
  ret_type : TypeExpr
  borrowed : Array[String]
  owned : Array[String]
  has_inline_body : Bool
  line : Int32
  start_offset : Int32
  end_offset : Int32
}

///|
priv struct FnBodyInfo {
  file : String
  fn_name : String
  tokens : Array[Token]
}

///|
priv struct ParsedFile {
  file : String
  types : Array[TypeDecl]
  externs : Array[ExternDecl]
  fn_bodies : Array[FnBodyInfo]
}

///|
priv struct MbtiDecl {
  key : String
  signature : String
  raw_text : String
  line : Int32
  start_offset : Int32
  end_offset : Int32
  has_external_attr : Bool
  has_extern_c : Bool
}

///|
fn is_ident_start(ch : UInt16) -> Bool {
  match ch.to_char() {
    Some(c) => c.is_ascii_alphabetic() || c == '_'
    None => false
  }
}

///|
fn is_ident_cont(ch : UInt16) -> Bool {
  match ch.to_char() {
    Some(c) => c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_'
    None => false
  }
}

///|
fn slice_str(s : String, start : Int32, end : Int32) -> String {
  s.clamped_view(start~, end~).to_owned()
}

///|
fn unescape_string(raw : String) -> String {
  let sb = StringBuilder()
  let mut escaped = false
  for ch in raw {
    if escaped {
      match ch {
        'n' => sb.write_char('\n')
        'r' => sb.write_char('\r')
        't' => sb.write_char('\t')
        '\\' => sb.write_char('\\')
        '"' => sb.write_char('"')
        '\'' => sb.write_char('\'')
        '0' => sb.write_char('\u0000')
        _ => sb.write_char(ch)
      }
      escaped = false
    } else if ch == '\\' {
      escaped = true
    } else {
      sb.write_char(ch)
    }
  }
  if escaped {
    sb.write_char('\\')
  }
  sb.to_string()
}

///|
fn normalize_ws(s : String) -> String {
  let sb = StringBuilder()
  let mut prev_space = true
  for ch in s {
    if ch.is_ascii_whitespace() {
      if !prev_space {
        sb.write_char(' ')
        prev_space = true
      }
    } else {
      sb.write_char(ch)
      prev_space = false
    }
  }
  let out = sb.to_string()
  if out.has_suffix(" ") {
    slice_str(out, 0, out.length() - 1)
  } else {
    out
  }
}

///|
fn tokenize_source(src : String) -> Array[Token] {
  let tokens : Array[Token] = []
  let push = fn(kind : TokenKind, start : Int32, end : Int32, line : Int32) {
    tokens.push({ kind, start, end, line, })
  }
  let n = src.length()
  let mut i = 0
  let mut line = 1
  while i < n {
    let ch = src.code_unit_at(i)
    if ch == 32 || ch == 9 || ch == 12 {
      i += 1
      continue
    }
    if ch == 13 {
      if i + 1 < n && src.code_unit_at(i + 1) == 10 {
        i += 2
      } else {
        i += 1
      }
      line += 1
      continue
    }
    if ch == 10 {
      i += 1
      line += 1
      continue
    }
    if ch == 47 && i + 1 < n && src.code_unit_at(i + 1) == 47 {
      i += 2
      while i < n && src.code_unit_at(i) != 10 && src.code_unit_at(i) != 13 {
        i += 1
      }
      continue
    }
    if ch == 47 && i + 1 < n && src.code_unit_at(i + 1) == 42 {
      i += 2
      let mut closed = false
      while i + 1 < n {
        if src.code_unit_at(i) == 42 && src.code_unit_at(i + 1) == 47 {
          i += 2
          closed = true
          break
        }
        if src.code_unit_at(i) == 10 {
          line += 1
        }
        i += 1
      }
      if !closed {
        i = n
      }
      continue
    }
    if (ch == 35 || ch == 36) && i + 1 < n && src.code_unit_at(i + 1) == 124 {
      let start = i
      let start_line = line
      i += 2
      while i < n && src.code_unit_at(i) != 10 && src.code_unit_at(i) != 13 {
        i += 1
      }
      push(MultilineStr(slice_str(src, start + 2, i)), start, i, start_line)
      continue
    }
    if ch == 98 &&
      i + 1 < n &&
      (src.code_unit_at(i + 1) == 34 || src.code_unit_at(i + 1) == 39) {
      let start = i
      let start_line = line
      let quote = src.code_unit_at(i + 1)
      i += 2
      while i < n {
        let c = src.code_unit_at(i)
        if c == 92 && i + 1 < n {
          i += 2
          continue
        }
        if c == quote {
          i += 1
          break
        }
        if c == 10 {
          line += 1
        }
        i += 1
      }
      push(Other(slice_str(src, start, i)), start, i, start_line)
      continue
    }
    if ch == 34 {
      let start = i
      let start_line = line
      i += 1
      let content_start = i
      let mut has_interp = false
      while i < n {
        let c = src.code_unit_at(i)
        if c == 92 && i + 1 < n {
          if src.code_unit_at(i + 1) == 123 {
            has_interp = true
            i += 2
            let mut depth = 1
            while i < n && depth > 0 {
              let ic = src.code_unit_at(i)
              if ic == 34 {
                i += 1
                while i < n {
                  let sc = src.code_unit_at(i)
                  if sc == 92 && i + 1 < n {
                    i += 2
                    continue
                  }
                  if sc == 34 {
                    i += 1
                    break
                  }
                  if sc == 10 {
                    line += 1
                  }
                  i += 1
                }
                continue
              }
              if ic == 123 {
                depth += 1
              } else if ic == 125 {
                depth -= 1
              } else if ic == 10 {
                line += 1
              }
              i += 1
            }
            continue
          }
          i += 2
          continue
        }
        if c == 34 {
          let raw = slice_str(src, content_start, i)
          i += 1
          let value = if has_interp { raw } else { unescape_string(raw) }
          push(Str(value), start, i, start_line)
          break
        }
        if c == 10 {
          line += 1
        }
        i += 1
      }
      continue
    }
    if ch == 39 {
      let start = i
      let start_line = line
      i += 1
      while i < n {
        let c = src.code_unit_at(i)
        if c == 92 && i + 1 < n {
          i += 2
          continue
        }
        if c == 39 {
          i += 1
          break
        }
        if c == 10 {
          line += 1
        }
        i += 1
      }
      push(Other(slice_str(src, start, i)), start, i, start_line)
      continue
    }
    if ch == 35 {
      let start = i
      let start_line = line
      if i + 1 < n && src.code_unit_at(i + 1) == 40 {
        i += 2
        push(HashLParen, start, i, start_line)
        continue
      }
      if i + 1 < n && src.code_unit_at(i + 1) == 64 {
        i += 2
        let name_start = i
        while i < n {
          let c = src.code_unit_at(i)
          if is_ident_cont(c) || c == 46 || c == 47 {
            i += 1
          } else {
            break
          }
        }
        push(HashGraftAttr(slice_str(src, name_start, i)), start, i, start_line)
        continue
      }
      if i + 1 < n && is_ident_start(src.code_unit_at(i + 1)) {
        i += 1
        let name_start = i
        while i < n &&
              (is_ident_cont(src.code_unit_at(i)) || src.code_unit_at(i) == 46) {
          i += 1
        }
        push(HashAttr(slice_str(src, name_start, i)), start, i, start_line)
        continue
      }
      i += 1
      push(Other("#"), start, i, start_line)
      continue
    }
    if is_ident_start(ch) {
      let start = i
      let start_line = line
      i += 1
      while i < n && is_ident_cont(src.code_unit_at(i)) {
        i += 1
      }
      push(Ident(slice_str(src, start, i)), start, i, start_line)
      continue
    }
    if ch >= 48 && ch <= 57 {
      let start = i
      let start_line = line
      i += 1
      while i < n {
        let c = src.code_unit_at(i)
        if is_ident_cont(c) || c == 46 {
          i += 1
        } else {
          break
        }
      }
      push(Other(slice_str(src, start, i)), start, i, start_line)
      continue
    }
    let start = i
    let start_line = line
    if ch == 58 && i + 1 < n && src.code_unit_at(i + 1) == 58 {
      i += 2
      push(DoubleColon, start, i, start_line)
      continue
    }
    if ch == 45 && i + 1 < n && src.code_unit_at(i + 1) == 62 {
      i += 2
      push(Arrow, start, i, start_line)
      continue
    }
    i += 1
    let kind : TokenKind = match ch {
      40 => LParen
      41 => RParen
      91 => LBracket
      93 => RBracket
      123 => LBrace
      125 => RBrace
      44 => Comma
      58 => Colon
      61 => Eq
      63 => Question
      46 => Dot
      64 => At
      59 => Semi
      126 => Tilde
      33 => Bang
      _ => Other(slice_str(src, start, i))
    }
    push(kind, start, i, start_line)
  }
  push(Eof, n, n, line)
  tokens
}
