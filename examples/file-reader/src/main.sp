# Level 3 example: generational `HostHandle` streaming with `basic-cli` `file`.
import cli;
import file;
import numeric;
import os;

type Counts {
    pub field bytes: Int;
    pub field lines: Int;
}

type ReadOutcome {
    cases {
        Done { pub field counts: Counts; }
        Stale;
    }
}

fn count_chunk(bytes: List[os.Byte], acc: Counts) -> Counts {
    match bytes {
        List[os.Byte].Empty {} => acc,
        List[os.Byte].Item { value: let b, rest: let tail } => {
            let next = Counts {
                bytes: acc.bytes + 1,
                lines: if numeric.U8.to_int(b) == 10 { acc.lines + 1 } else { acc.lines },
            };
            count_chunk(tail, next)
        },
    }
}

fn target_path(args: List[Str]) -> Option[Str] {
    match args {
        List[Str].Empty {} => Option[Str].None {},
        List[Str].Item { rest: let rest, ... } => {
            let items = match rest {
                List[Str].Item { value: let flag, rest: let tail } when flag == "--" => tail,
                _ => rest,
            };
            match items {
                List[Str].Empty {} => Option[Str].Some { value: "-" },
                List[Str].Item { value: let path, rest: let tail } => match tail {
                    List[Str].Empty {} =>
                        if path == "" { Option[Str].None {} } else { Option[Str].Some { value: path } },
                    _ => Option[Str].None {},
                },
            }
        },
    }
}

fn emit_out(text: Str) ~> Bool {
    match cli.print(text) {
        cli.WriteResult.Written {} => true,
        cli.WriteResult.Failed {} => false,
    }
}

fn report(counts: Counts) ~> cli.Exit {
    if emit_out("bytes=") {
        if cli.number(false, counts.bytes) {
            if emit_out(" lines=") {
                if cli.number(false, counts.lines) {
                    if emit_out("\n") { cli.Exit.Success {} } else { cli.Exit.Failure {} }
                } else { cli.Exit.Failure {} }
            } else { cli.Exit.Failure {} }
        } else { cli.Exit.Failure {} }
    } else { cli.Exit.Failure {} }
}

fn read_all(handle: HostHandle, acc: Counts) ~> ReadOutcome {
    match file.read(handle) {
        HandleResult.StaleHandle {} => ReadOutcome.Stale {},
        HandleResult.Ok { value: let chunk } => match chunk {
            List[os.Byte].Empty {} => ReadOutcome.Done { counts: acc },
            List[os.Byte].Item { ... } => read_all(handle, count_chunk(chunk, acc)),
        },
    }
}

fn visit(path: Str) ~> cli.Exit {
    let handle = file.open(path);
    let outcome = read_all(handle, Counts { bytes: 0, lines: 0 });
    match file.close(handle) {
        HandleResult.StaleHandle {} =>
            if cli.error("file-reader: stale file handle\n") { cli.Exit.Usage {} } else { cli.Exit.Failure {} },
        HandleResult.Ok { ... } => match outcome {
            ReadOutcome.Stale {} =>
                if cli.error("file-reader: stale file handle\n") { cli.Exit.Usage {} } else { cli.Exit.Failure {} },
            ReadOutcome.Done { counts: let counts } => report(counts),
        },
    }
}

fn main(args: List[Str]) ~> cli.Exit {
    match target_path(args) {
        Option.Some { value: let path } => visit(path),
        Option.None {} =>
            if cli.error("usage: file-reader [PATH|-]\n") { cli.Exit.Usage {} } else { cli.Exit.Failure {} },
    }
}

fn test_count_chunk_bytes_and_lines() -> Bool {
    let counts = count_chunk([65u8, 10u8, 66u8, 10u8, 67u8], Counts { bytes: 0, lines: 0 });
    if counts.bytes == 5, counts.lines == 2 { true } else { false }
}

fn test_target_path_parsing() -> Bool {
    let ok_default = match target_path(["file-reader"]) {
        Option.Some { value: let p } => p == "-",
        _ => false,
    };
    let ok_dashdash = match target_path(["file-reader", "--", "-"]) {
        Option.Some { value: let p } => p == "-",
        _ => false,
    };
    let ok_extra = match target_path(["file-reader", "a", "b"]) {
        Option.None {} => true,
        _ => false,
    };
    if ok_default, ok_dashdash, ok_extra { true } else { false }
}
