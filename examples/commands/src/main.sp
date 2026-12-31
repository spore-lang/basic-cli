import cli;
import command;

static Values = List[command.Value];

fn text(s: Str) ~> Bool {
    match cli.print(s) { cli.WriteResult.Written {} => true, _ => false }
}

fn display(values: Values) ~> cli.Exit {
    match values {
        List[command.Value].Empty {} => cli.Exit.Success {},
        List[command.Value].Item { value: let v, rest: let tail } => {
            let ok = match v {
                command.Value.Missing {} => text("<missing>"),
                command.Value.Text { text: let s } => text(s),
                command.Value.Path { path: let p } => cli.write(false, p.bytes),
            };
            match ok {
                Bool.True {} when text("\n") => display(tail),
                _ => cli.Exit.Failure {},
            }
        },
    }
}

fn ask(values: Values) ~> cli.Exit {
    match cli.prompt("continue? ", "yes") {
        cli.TextInput.Ready { value: let s } => if text(s) { cli.Exit.Success {} } else { cli.Exit.Failure {} },
        cli.TextInput.End {} => cli.Exit.Usage {},
        cli.TextInput.Failure {} => cli.Exit.Failure {},
    }
}

fn tree() -> command.Command {
    let build = command.Handler.Function { name: "build", parameters: [
        command.Parameter { name: "source", named: false, optional: false, path: true },
        command.Parameter { name: "output", named: true, optional: false, path: true },
    ], call: display };
    let inspect = command.Handler.Function { name: "inspect", parameters: [
        command.Parameter { name: "label", named: true, optional: true, path: false },
        command.Parameter { name: "source", named: false, optional: true, path: true },
    ], call: display };
    command.Command { name: command.Name.Any {}, handler: command.Handler.Help {}, children: [
        command.Command { name: command.Name.Auto {}, handler: build, children: [] },
        command.Command { name: command.Name.Auto {}, handler: inspect, children: [] },
        command.Command { name: command.Name.Exact { text: "prompt" }, handler: command.Handler.Function { name: "ask", parameters: [], call: ask }, children: [] },
    ] }
}

fn main(args: List[Str]) ~> cli.Exit { command.run(tree(), args) }

fn rejected(args: List[Str]) -> Bool {
    match command.prepare(tree(), args) { command.Decision.Usage {} => true, _ => false }
}

fn test_root_name_must_match_before_routing() -> Bool {
    let root = command.Command { name: command.Name.Exact { text: "tool" }, handler: command.Handler.Help {}, children: [] };
    match command.prepare(root, ["other", "--help"]) {
        command.Decision.Usage {} => true,
        _ => false,
    }
}

fn test_no_ready_on_invalid_inputs() -> Bool {
    if rejected([]), rejected(["tool", "build", "x"]), rejected(["tool", "build", "", "--output", "y"]),
    rejected(["tool", "build", "x", "--output", "--help"]), rejected(["tool", "inspect", "--label"]),
    rejected(["tool", "inspect", "x", "--help"]), rejected(["tool", "inspect", "--label", "a", "--label", "b"]) { true } else { false }
}

fn test_only_paths_reject_nul() -> Bool {
    if rejected(["tool", "inspect", "src\0dir"]),
    rejected(["tool", "build", "src", "--output", "out\0"]),
    command.Decision.Invoke { ... } = command.prepare(tree(), ["tool", "inspect", "--label", "a\0b"]) {
        true
    } else { false }
}

fn test_option_names_match_exact_scalar_sequences() -> Bool {
    let handler = command.Handler.Function { name: "show", parameters: [
        command.Parameter { name: "é", named: true, optional: false, path: false },
    ], call: display };
    let root = command.Command { name: command.Name.Any {}, handler: handler, children: [] };
    if command.Decision.Invoke { ... } = command.prepare(root, ["tool", "--é", "🌱"]),
    command.Decision.Usage {} = command.prepare(root, ["tool", "--é", "🌱"]),
    command.Decision.Usage {} = command.prepare(root, ["tool", "--éx", "🌱"]),
    command.Decision.Usage {} = command.prepare(root, ["tool", "-é", "🌱"]) { true } else { false }
}
