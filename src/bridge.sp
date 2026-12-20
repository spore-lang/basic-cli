import cli;
import native;

type Exports { pub field run: () ~> Int; }

fn connect(app: List[Str] ~> cli.Exit) -> Exports {
    Exports { run: () => cli.exit_code(app(native.argv())) }
}
