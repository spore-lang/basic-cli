# Pure contract adapter (`[platform].contract-module = "bridge"`).
# Wraps the application entry in an effectful `Exports.run` thunk without
# performing host I/O during type-checking or linking.
import cli;
import native;

type Exports { pub field run: () ~> Int; }

fn connect(app: List[Str] ~> cli.Exit) -> Exports {
    Exports { run: () => cli.exit_code(app(native.argv())) }
}
