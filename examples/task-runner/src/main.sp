# Level 4 example: cooperative process + timeout racing with `jobs`, `process`, and `clock`.
import cli;
import clock;
import jobs;
import process;
import task;

static Q = jobs.Request;
static P = jobs.Reply;

fn parse_ms_digits(xs: List[Int], n: Int) -> Int {
    match xs {
        List[Int].Empty {} => n,
        List[Int].Item { value: let digit, rest: let rest } => {
            let next = n * 10 + digit - 48;
            if digit >= 48, digit <= 57, next <= 600000 { parse_ms_digits(rest, next) } else { 0 }
        },
    }
}

fn parse_ms(text: Str) -> Int {
    let codes = List.map[Scalar, Int](Scalar.to_int, Str.scalars(text));
    match codes {
        List[Int].Empty {} => 0,
        _ => parse_ms_digits(codes, 0),
    }
}

fn is_absolute(path: Str) -> Bool {
    match Str.scalars(path) {
        List[Scalar].Item { value: let first, ... } => Scalar.to_int(first) == 47,
        _ => false,
    }
}

fn complete(output: jobs.Output) -> Bool {
    if output.truncated { false } else { output.eof }
}

fn finish_outcome(outcome: jobs.Outcome) ~> cli.Exit {
    match outcome {
        jobs.Outcome.Denied {} =>
            if cli.error("task-runner: denied\n") { cli.Exit.Usage {} } else { cli.Exit.Failure {} },
        jobs.Outcome.Unavailable {} =>
            if cli.error("task-runner: worker unavailable\n") { cli.Exit.Failure {} } else { cli.Exit.Failure {} },
        jobs.Outcome.StartFailed {} =>
            if cli.error("task-runner: failed to start\n") { cli.Exit.Failure {} } else { cli.Exit.Failure {} },
        jobs.Outcome.Finished { status: let status, stdout: let out, stderr: let err, ... } => {
            let wrote_out = cli.write(false, out.bytes);
            let wrote_err = if wrote_out { cli.write(true, err.bytes) } else { false };
            if wrote_err, complete(out), complete(err) {
                match status {
                    jobs.Termination.Exited { code: let code } =>
                        if code == 0 { cli.Exit.Success {} } else { cli.Exit.Status { code: code } },
                    jobs.Termination.Signaled { signal: let n } => cli.Exit.Status { code: 128 + n },
                }
            } else { cli.Exit.Failure {} }
        },
    }
}

fn execute_with_timeout(timeout_ms: Int, tool: Str, cmd_args: List[Str]) ~> cli.Exit {
    let race = task.Task.race[Q, P, jobs.Outcome, Bool](
        process.capture(process.command(tool, cmd_args, [])),
        clock.after(timeout_ms),
    );
    match jobs.execute[Either[jobs.Outcome, Bool]](race) {
        Either.Left { value: let outcome } => finish_outcome(outcome),
        Either.Right { value: let elapsed } => if elapsed {
            if cli.error("task-runner: timed out\n") { cli.Exit.Status { code: 124 } } else { cli.Exit.Failure {} }
        } else {
            if cli.error("task-runner: timer unavailable\n") { cli.Exit.Usage {} } else { cli.Exit.Failure {} }
        },
    }
}

fn usage() ~> cli.Exit {
    if cli.error("usage: task-runner TIMEOUT_MS /abs/path/to/program [args...]\n") {
        cli.Exit.Usage {}
    } else {
        cli.Exit.Failure {}
    }
}

fn main(args: List[Str]) ~> cli.Exit {
    match args {
        List[Str].Item {
            rest: List[Str].Item {
                value: let ms_text,
                rest: List[Str].Item { value: let tool, rest: let cmd_args },
            },
            ...,
        } => {
            let timeout_ms = parse_ms(ms_text);
            if timeout_ms > 0, is_absolute(tool) {
                execute_with_timeout(timeout_ms, tool, cmd_args)
            } else {
                usage()
            }
        },
        _ => usage(),
    }
}

fn test_parse_ms_bounds() -> Bool {
    if parse_ms("250") == 250, parse_ms("600000") == 600000, parse_ms("600001") == 0,
    parse_ms("0") == 0, parse_ms("") == 0, parse_ms("-10") == 0 { true } else { false }
}

fn test_is_absolute_path() -> Bool {
    if is_absolute("/bin/echo") {
        if is_absolute("echo") { false } else if is_absolute("") { false } else { true }
    } else { false }
}
