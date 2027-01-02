///|
priv enum CliAction {
  GenHeader(dir~ : String, out~ : String?, prefix~ : String, check~ : Bool)
  Audit(
    dir~ : String,
    allow_cabi~ : Bool,
    strict~ : Bool,
    mbti~ : String?,
    parity_mbti~ : String?,
    safe_bool_prefixes~ : Array[String],
  )
}

///|
fn build_cli_command() -> @cli.Command {
  let gen_header_cmd = @cli.Command::new(
      "gen-header", "Generate a C11 stub_abi.h header matching moonc's public C ABI",
    )
    .opt(
      @cli.Opt::value(
        "dir",
        "DIR",
        "Package directory to scan for .mbt/.gmbt sources",
        default_val=".",
        value_hint=DirPath,
      ),
    )
    .opt(
      @cli.Opt::value(
        "out",
        "PATH",
        "Output header file path (prints to stdout if omitted without --check)",
        value_hint=FilePath,
      ),
    )
    .opt(
      @cli.Opt::value(
        "prefix",
        "PREFIX",
        "Only emit C symbols starting with PREFIX",
        default_val="",
      ),
    )
    .opt(
      @cli.Opt::flag(
        "check", "Verify --out matches the generated header and exit non-zero on drift",
      ),
    )

  let audit_cmd = @cli.Command::new(
      "audit", "Run static FFI safety and ABI audits (rules F001-F008)",
    )
    .opt(
      @cli.Opt::value(
        "dir",
        "DIR",
        "Package directory to audit",
        default_val=".",
        value_hint=DirPath,
      ),
    )
    .opt(
      @cli.Opt::flag(
        "allow-cabi", "Allow public extern \"c\", #external, and Raw* types in pkg.generated.mbti (suppresses F005)",
      ),
    )
    .opt(
      @cli.Opt::flag("strict", "Treat warnings (F003, F006, F007) as errors"),
    )
    .opt(
      @cli.Opt::value(
        "mbti",
        "PATH",
        "Explicit .mbti file path for F005/F008 (defaults to <dir>/pkg.generated.mbti)",
        value_hint=FilePath,
      ),
    )
    .opt(
      @cli.Opt::value(
        "parity-mbti",
        "PATH",
        "Compare public declarations in pkg.generated.mbti against another target's .mbti (F008)",
        value_hint=FilePath,
      ),
    )
    .opt(
      @cli.Opt::value(
        "safe-bool-prefix",
        "PREFIX",
        "Additional safe C wrapper symbol prefix(es) for Bool F003 checks (repeatable or comma-separated)",
        multiple=true,
        value_delimiter=",",
      ),
    )

  @cli.Command::new(
    "ffi-cli",
    "MoonBit/Graft FFI C11 ABI header generator and static safety auditor",
    version="0.2.0",
    subcommand_required=true,
  )
  .subcommand(gen_header_cmd)
  .subcommand(audit_cmd)
}

///|
fn parse_cli_action(
  argv : Array[String],
) -> @cli.ParseResult[CliAction] raise @cli.ParseError {
  let cmd = build_cli_command()
  match cmd.parse(argv) {
    Help(c) => Help(c)
    Version(v) => Version(v)
    Matched(m) =>
      match m.subcommand() {
        Some("gen-header") => {
          let sub = match m.child() {
            Some(c) => c
            None => raise @cli.ParseError::new("missing gen-header arguments")
          }
          let dir = match sub.get_one("dir") {
            Some(d) => d
            None => "."
          }
          let out = sub.get_one("out")
          let prefix = match sub.get_one("prefix") {
            Some(p) => p
            None => ""
          }
          let check = sub.has_flag("check")
          if check && out is None {
            raise @cli.ParseError::new(
              "`--check` requires `--out <path>`",
              tip="pass `--out path/to/stub_abi.h` alongside `--check`",
            )
          }
          Parsed(GenHeader(dir~, out~, prefix~, check~))
        }
        Some("audit") => {
          let sub = match m.child() {
            Some(c) => c
            None => raise @cli.ParseError::new("missing audit arguments")
          }
          let dir = match sub.get_one("dir") {
            Some(d) => d
            None => "."
          }
          let allow_cabi = sub.has_flag("allow-cabi")
          let strict = sub.has_flag("strict")
          let mbti = sub.get_one("mbti")
          let parity_mbti = sub.get_one("parity-mbti")
          let safe_bool_prefixes : Array[String] = []
          for raw in sub.get_many("safe-bool-prefix") {
            let trimmed = raw.trim().to_owned()
            if !trimmed.is_empty() {
              safe_bool_prefixes.push(trimmed)
            }
          }
          Parsed(
            Audit(
              dir~,
              allow_cabi~,
              strict~,
              mbti~,
              parity_mbti~,
              safe_bool_prefixes~,
            ),
          )
        }
        Some(other) =>
          raise @cli.ParseError::new("unknown subcommand '\{other}'")
        None => raise @cli.ParseError::new("subcommand required")
      }
  }
}

///|
fn join_path(dir : String, name : String) -> String {
  if dir.is_empty() || dir == "." {
    name
  } else if dir.has_suffix("/") {
    "\{dir}\{name}"
  } else {
    "\{dir}/\{name}"
  }
}

///|
async fn load_package_sources(
  dir : String,
) -> (Array[ParsedFile], Array[FileSource]) {
  let raw_entries = @fs.readdir(dir)
  let selected = select_source_files(raw_entries)
  let parsed : Array[ParsedFile] = []
  let cache_pairs : Array[FileSource] = []
  for name in selected {
    let full_path = join_path(dir, name)
    let text = @fs.read_text(full_path)
    parsed.push(parse_mbt_source(full_path, text))
    cache_pairs.push({ file: full_path, source: text, })
  }
  (parsed, cache_pairs)
}

///|
async fn run_gen_header(
  dir : String,
  out : String?,
  prefix : String,
  check : Bool,
) -> Int32 {
  let (files, _) = load_package_sources(dir) catch {
    e => {
      println("error: failed to scan directory '\{dir}': \{e}")
      return 1
    }
  }
  let guard_source = match out {
    Some(p) => p
    None => "\{dir}_stub_abi.h"
  }
  let res = generate_c_header(files, guard_source, prefix)
  if !res.conflicts.is_empty() {
    for c in res.conflicts {
      println("error: \{c}")
    }
    return 1
  }
  if check {
    let out_path = match out {
      Some(p) => p
      None => {
        println("error: --check requires --out <path>")
        return 1
      }
    }
    let existing = @fs.read_text(out_path) catch {
      e => {
        println("error: --check failed reading '\{out_path}': \{e}")
        return 1
      }
    }
    if existing != res.content {
      println(format_header_diff(out_path, res.content, existing))
      return 1
    }
    println(
      "gen-header --check: OK (\{res.symbol_count} symbol(s), \{out_path} is up to date)",
    )
    return 0
  }
  match out {
    Some(out_path) => {
      @fs.write_text(out_path, res.content, create_mode=CreateOrTruncate) catch {
        e => {
          println("error: failed to write '\{out_path}': \{e}")
          return 1
        }
      }
      let dedup_note = if res.dedup_count > 0 {
        " (\{res.dedup_count} deduplicated)"
      } else {
        ""
      }
      println(
        "gen-header: wrote \{res.symbol_count} prototype(s)\{dedup_note} to \{out_path}",
      )
      0
    }
    None => {
      println(res.content)
      0
    }
  }
}

///|
async fn run_audit(
  dir : String,
  allow_cabi : Bool,
  strict : Bool,
  mbti : String?,
  parity_mbti : String?,
  safe_bool_prefixes : Array[String],
) -> Int32 {
  let (files, sources) = load_package_sources(dir) catch {
    e => {
      println("error: failed to scan directory '\{dir}': \{e}")
      return 1
    }
  }
  let mbti_pair : FileSource? = match mbti {
    Some(explicit_path) => {
      let text = @fs.read_text(explicit_path) catch {
        e => {
          println("error: failed to read .mbti '\{explicit_path}': \{e}")
          return 1
        }
      }
      let entry : FileSource = { file: explicit_path, source: text, }
      sources.push(entry)
      Some(entry)
    }
    None => {
      let default_path = join_path(dir, "pkg.generated.mbti")
      let content : String? = Some(@fs.read_text(default_path)) catch {
        _ => None
      }
      match content {
        Some(text) => {
          let entry : FileSource = { file: default_path, source: text, }
          sources.push(entry)
          Some(entry)
        }
        None => {
          if !allow_cabi {
            println(
              "note: no 'pkg.generated.mbti' found in '\{dir}'; skipping F005 (pass --mbti <path> to audit target-specific .mbti)",
            )
          }
          None
        }
      }
    }
  }
  let parity_pair : FileSource? = match parity_mbti {
    Some(p) => {
      let content = @fs.read_text(p) catch {
        e => {
          println("error: failed to read parity .mbti '\{p}': \{e}")
          return 1
        }
      }
      let entry : FileSource = { file: p, source: content, }
      sources.push(entry)
      Some(entry)
    }
    None => None
  }
  let cfg = AuditConfig::new(allow_cabi~, safe_bool_prefixes~)
  let findings = match (mbti_pair, parity_pair) {
    (Some(m), Some(p)) => audit_package(files, cfg, mbti=m, parity_mbti=p)
    (Some(m), None) => audit_package(files, cfg, mbti=m)
    (None, Some(p)) => audit_package(files, cfg, parity_mbti=p)
    (None, None) => audit_package(files, cfg)
  }
  if findings.is_empty() {
    println("audit: OK (0 errors, 0 warnings in '\{dir}')")
    return 0
  }
  let rendered = render_audit_findings(
    findings,
    sources,
    strict,
    @ansi.ColorLevel::None,
  )
  println(rendered)
  let (err_count, warn_count) = count_audit_severities(findings, strict)
  println("audit: \{err_count} error(s), \{warn_count} warning(s) in '\{dir}'")
  if err_count > 0 {
    1
  } else {
    0
  }
}

///|
async fn main {
  let raw_args = @env.args()
  let argv : Array[String] = []
  for i = 1; i < raw_args.length(); i = i + 1 {
    argv.push(raw_args[i])
  }
  let parsed = parse_cli_action(argv) catch {
    e => {
      println(e.render(theme=@cli.Theme::plain()))
      @env.exit(2)
      return
    }
  }
  let code = match parsed {
    Help(c) => {
      println(c.render_help(theme=@cli.Theme::plain()))
      0
    }
    Version(v) => {
      println(v)
      0
    }
    Parsed(GenHeader(dir~, out~, prefix~, check~)) =>
      run_gen_header(dir, out, prefix, check)
    Parsed(
      Audit(
        dir~,
        allow_cabi~,
        strict~,
        mbti~,
        parity_mbti~,
        safe_bool_prefixes~,
      ),
    ) =>
      run_audit(dir, allow_cabi, strict, mbti, parity_mbti, safe_bool_prefixes)
  }
  if code != 0 {
    @env.exit(code)
  }
}
