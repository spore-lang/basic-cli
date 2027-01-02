# Declarative command tree: keeps pure routing (`prepare -> Decision`) separate
# from effectful execution (`run ~> cli.Exit`) so apps can unit-test under zero grants.
import cli;
import os;

pub type Name {
    cases {
        Any;
        Exact { pub field text: Str; }
        Auto;
    }
}

pub type Parameter {
    pub field name: Str;
    pub field named: Bool;
    pub field optional: Bool;
    pub field path: Bool;
}

pub type Value {
    cases {
        Missing;
        Text { pub field text: Str; }
        Path { pub field path: os.Path; }
    }
}

pub type Handler {
    cases {
        Help;
        Function {
            pub field name: Str;
            pub field parameters: List[Parameter];
            pub field call: List[Value] ~> cli.Exit;
        }
    }
}

pub type Command {
    pub field name: Name;
    pub field handler: Handler;
    pub field children: List[Command];
}

pub type Decision {
    cases {
        Usage;
        Help { pub field node: Command; pub field path: List[Str]; }
        Invoke { pub field invoke: () ~> cli.Exit; }
    }
}

fn label(node: Command) -> Str {
    match node.name {
        Name.Any {} => "*",
        Name.Exact { text: let s } => s,
        Name.Auto {} => match node.handler {
            Handler.Function { name: let s, ... } => s,
            Handler.Help {} => "",
        },
    }
}

fn matches(node: Command, token: Str) -> Bool {
    match node.name {
        Name.Any {} => true,
        _ => if label(node) != "" { label(node) == token } else { false },
    }
}

fn dash(token: Str) -> Bool {
    match (Str.scalars(token), Str.scalars("-")) {
        (List.Item { value: let first, ... }, List.Item { value: let mark, ... }) => first == mark,
        _ => false,
    }
}

fn option(token: Str, name: Str) -> Bool {
    let expected = List.append(Str.scalars("--"), Str.scalars(name));
    same(Str.scalars(token), expected, (x, y) => x == y)
}

fn same[A: Type](xs: List[A], ys: List[A], equal: (A, A) -> Bool) -> Bool {
    match (xs, ys) {
        (List.Empty {}, List.Empty {}) => true,
        (List.Item { value: let x, rest: let left }, List.Item { value: let y, rest: let right }) =>
            if equal(x, y) { same(left, right, equal) } else { false },
        _ => false,
    }
}

type Flag { pub field key: Str; pub field text: Str; }
type Args { pub field ok: Bool; pub field positions: List[Str]; pub field flags: List[Flag]; }

fn scan(args: List[Str]) -> Args {
    match args {
        List[Str].Empty {} => Args { ok: true, positions: [], flags: [] },
        List[Str].Item { value: let s, rest: let rest } => {
            if s == "--" { Args { ok: true, positions: rest, flags: [] } } else if dash(s) {
                match rest {
                    List[Str].Item { value: let text, rest: let tail } when (s != "--help", Bool.False {} = dash(text)) => {
                        let next = scan(tail);
                        Args { ok: next.ok, positions: next.positions, flags: List[Flag].Item { value: Flag { key: s, text: text }, rest: next.flags } }
                    },
                    _ => Args { ok: false, positions: [], flags: [] },
                }
            } else {
                let next = scan(rest);
                Args { ok: next.ok, positions: List[Str].Item { value: s, rest: next.positions }, flags: next.flags }
            }
        },
    }
}

type Pick { pub field found: Bool; pub field text: Str; pub field rest: List[Flag]; }
fn take(flags: List[Flag], name: Str) -> Pick {
    match flags {
        List[Flag].Empty {} => Pick { found: false, text: "", rest: [] },
        List[Flag].Item { value: let f, rest: let rest } => if option(f.key, name) {
            Pick { found: true, text: f.text, rest: rest }
        } else {
            let next = take(rest, name);
            Pick { found: next.found, text: next.text, rest: List[Flag].Item { value: f, rest: next.rest } }
        },
    }
}

fn no_nul(text: Str) -> Bool {
    match Str.scalars("\0") {
        List.Item { value: let nul, ... } => List.every(Str.scalars(text), c => c != nul),
        _ => false,
    }
}

static Call = List[Value] ~> cli.Exit;

fn prepend(call: Call, value: Value) -> Call {
    vs => call(List[Value].Item { value: value, rest: vs })
}

fn bind(params: List[Parameter], positions: List[Str], flags: List[Flag], call: Call) -> Decision {
    match params {
        List[Parameter].Empty {} => if List[Str].Empty {} = positions, List[Flag].Empty {} = flags {
            Decision.Invoke { invoke: () => call([]) }
        } else { Decision.Usage {} },
        List[Parameter].Item { value: let p, rest: let tail } => {
            let pick = if p.named { take(flags, p.name) } else {
                match positions {
                    List[Str].Empty {} => Pick { found: false, text: "", rest: flags },
                    List[Str].Item { value: let s, ... } => Pick { found: true, text: s, rest: flags },
                }
            };
            let xs = if p.named { positions } else {
                match positions { List[Str].Empty {} => List[Str].Empty {}, List[Str].Item { rest: let rest, ... } => rest }
            };
            if pick.found {
                if p.path {
                    if pick.text != "", no_nul(pick.text) {
                        let path = Value.Path { path: os.Path.from_text(pick.text) };
                        bind(tail, xs, pick.rest, prepend(call, path))
                    } else { Decision.Usage {} }
                } else { bind(tail, xs, pick.rest, prepend(call, Value.Text { text: pick.text })) }
            } else if p.optional {
                bind(tail, xs, pick.rest, prepend(call, Value.Missing {}))
            } else { Decision.Usage {} }
        },
    }
}

fn action(node: Command, args: List[Str], path: List[Str]) -> Decision {
    match node.handler {
        Handler.Help {} => {
            let parsed = scan(args);
            if parsed.ok, List[Str].Empty {} = parsed.positions, List[Flag].Empty {} = parsed.flags {
                Decision.Help { node: node, path: path }
            } else { Decision.Usage {} }
        },
        Handler.Function { parameters: let ps, call: let call, ... } => {
            let parsed = scan(args);
            if parsed.ok { bind(ps, parsed.positions, parsed.flags, call) } else { Decision.Usage {} }
        },
    }
}

fn route(node: Command, args: List[Str], path: List[Str]) -> Decision {
    match args {
        List[Str].Empty {} => action(node, args, path),
        List[Str].Item { value: let token, rest: let rest } => {
            if token == "--help", List[Str].Empty {} = rest { Decision.Help { node: node, path: path } } else if dash(token) {
                action(node, args, path)
            } else {
                let found = List.induct[Command](_ => List[Command], [], (child, _, later) =>
                    if matches(child, token) { [child] } else { later }, node.children);
                match found {
                    List[Command].Empty {} => action(node, args, path),
                    List[Command].Item { value: let child, ... } => route(child, rest, List[Str].Item { value: token, rest: path }),
                }
            }
        },
    }
}

## Routing and decoding only capture the selected invocation. No I/O takes place here.
pub fn prepare(root: Command, args: List[Str]) -> Decision {
    match args {
        List[Str].Item { value: let token, rest: let tail } when matches(root, token) => route(root, tail, [token]),
        _ => Decision.Usage {},
    }
}

fn emit_all(parts: List[Str]) ~> cli.WriteResult {
    match parts {
        List[Str].Empty {} => cli.WriteResult.Written {},
        List[Str].Item { value: let part, rest: let tail } =>
            if cli.print(part) { emit_all(tail) } else { cli.WriteResult.Failed {} },
    }
}

fn print_path(path: List[Str]) ~> cli.WriteResult {
    match path {
        List[Str].Empty {} => cli.WriteResult.Written {},
        List[Str].Item { value: let name, rest: let tail } =>
            if print_path(tail) { emit_all([" ", name]) } else { cli.WriteResult.Failed {} },
    }
}

fn signature(params: List[Parameter]) ~> cli.WriteResult {
    match params {
        List[Parameter].Empty {} => cli.print("\n"),
        List[Parameter].Item { value: let p, rest: let tail } => {
            let left = if p.named { if p.optional { " [--" } else { " --" } } else if p.optional { " [" } else { " <" };
            let right = if p.named { if p.optional { " <value>]: " } else { " <value>: " } } else if p.optional { "]: " } else { ">: " };
            if emit_all([left, p.name, right, if p.path { "os.Path" } else { "Str" }]) { signature(tail) } else { cli.WriteResult.Failed {} }
        },
    }
}

fn describe(node: Command) ~> cli.WriteResult {
    match node.handler {
        Handler.Help {} => cli.print("\n"),
        Handler.Function { parameters: let ps, ... } => signature(ps),
    }
}

fn children(nodes: List[Command]) ~> cli.WriteResult {
    match nodes {
        List[Command].Empty {} => cli.WriteResult.Written {},
        List[Command].Item { value: let child, rest: let tail } =>
            if emit_all(["  ", label(child)]) {
                if describe(child) { children(tail) } else { cli.WriteResult.Failed {} }
            } else { cli.WriteResult.Failed {} },
    }
}

pub fn run(root: Command, args: List[Str]) ~> cli.Exit {
    match prepare(root, args) {
        Decision.Invoke { invoke: let f } => f(),
        Decision.Usage {} => if cli.error("invalid arguments; use --help\n") { cli.Exit.Usage {} } else { cli.Exit.Failure {} },
        Decision.Help { node: let node, path: let path } => {
            match cli.print("usage:") {
                cli.WriteResult.Failed {} => cli.Exit.Failure {},
                _ when (cli.WriteResult.Failed {} = print_path(path)) => cli.Exit.Failure {},
                _ when (cli.WriteResult.Failed {} = describe(node)) => cli.Exit.Failure {},
                _ when (cli.WriteResult.Failed {} = cli.print("commands (first match wins):\n")) => cli.Exit.Failure {},
                _ when children(node.children) => cli.Exit.Success {},
                _ => cli.Exit.Failure {},
            }
        },
    }
}
