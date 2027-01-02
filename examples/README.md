# Progressive Examples

These four applications form a step-by-step ladder across the capabilities of
`basic-cli`. Each level only imports the public modules it needs, pairs pure
unit tests (`spore test`) with runtime execution (`spore run` / `spore build`),
and requires explicit host permission flags for OS resources.

| Level | Example | Modules Used | Host Grants Needed | What It Demonstrates |
| --- | --- | --- | --- | --- |
| 1 | [hello-app](hello-app/) | `cli` | None | Minimal entry, typed exit codes (`Exit`), `WriteResult` handling, pure `test_exit_codes` |
| 2 | [commands](commands/) | `cli`, `command` | `--allow-terminal` (optional, for `prompt`) | Separating pure `command.prepare` routing tests from effectful `command.run`, `--` literal args, PTY prompt |
| 3 | [file-reader](file-reader/) | `cli`, `file`, `os`, `numeric` | `--allow-argv-read` | Generational `HostHandle` streaming, EOF vs `HandleResult.StaleHandle`, closing handles safely |
| 4 | [task-runner](task-runner/) | `cli`, `clock`, `jobs`, `process`, `task` | `--allow-argv-exec '1,:::'` | Racing a subprocess (`process.capture`) against a cancellable timer (`clock.after`) on `task.Driver` |

## Run Every Level

```sh
# Level 1: Minimal CLI & unit test
spore check examples/hello-app
spore audit examples/hello-app
spore test examples/hello-app
spore run examples/hello-app

# Level 2: Declarative command tree & terminal prompt
spore check examples/commands
spore audit examples/commands
spore test examples/commands
spore run examples/commands -- build --output dist src

# Level 3: Explicit file / stdin streaming
spore check examples/file-reader
spore audit examples/file-reader
spore test examples/file-reader
spore run --allow-argv-read examples/file-reader -- README.md

# Level 4: Process + timeout racing
spore check examples/task-runner
spore audit examples/task-runner
spore test examples/task-runner
spore run --allow-argv-exec '1,:::' examples/task-runner -- 2000 /bin/echo hello
```
