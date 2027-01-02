import cli;

fn main(args: List[Str]) ~> cli.Exit {
    match cli.print("Hello from basic-cli!\n") {
        cli.WriteResult.Written {} => cli.Exit.Success {},
        cli.WriteResult.Failed {} => cli.Exit.Failure {},
    }
}

fn test_exit_codes() -> Bool {
    if cli.exit_code(cli.Exit.Success {}) == 0, cli.exit_code(cli.Exit.Failure {}) == 1,
    cli.exit_code(cli.Exit.Usage {}) == 2, cli.exit_code(cli.Exit.Status { code: 124 }) == 124 { true } else { false }
}

fn test_write_result_default_match() -> Bool {
    let written = cli.WriteResult.Written {};
    let failed = cli.WriteResult.Failed {};
    let ok = if written { true } else { false };
    let fail = if failed { false } else { true };
    if ok, fail { true } else { false }
}
