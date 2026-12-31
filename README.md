# basic-cli

`basic-cli` 0.0.1-alpha.4 is a Unix command-line platform for [Spore](https://github.com/spore-lang/spore).
Applications and the platform are Spore modules. The matching Unix provider
ships in the `spore` executable. Applications and the platform share that
provider. This replaces the bootstrap `uses [...]` package.

## Try it

Use [Spore 0.0.1-alpha.6](https://github.com/spore-lang/spore/releases/tag/v0.0.1-alpha.6)
with [basic-cli 0.0.1-alpha.4](https://github.com/spore-lang/basic-cli/blob/40a54f355f2f81a2a200896a77c4f03e5e714bdb/spore.toml).
Spore 0.0.1-alpha.3 through 0.0.1-alpha.5 can check the source and run
pure tests, but their Unix providers require the previous platform release.
Upgrade the compiler and platform together when building an existing application.

The examples use the platform in this checkout. The command parser compares
Unicode scalar sequences without normalizing case or combining marks.
Install the [pinned compiler](mise.toml) and try both the parser and the Unix provider.

```sh
mise install --locked github:spore-lang/spore
mise exec -- spore check examples/commands
mise exec -- spore test examples/commands
mise exec -- spore run examples/hello-app
```

With the matching `spore` on `PATH`, run these commands from this repository.

```sh
spore check examples/hello-app
spore test examples/commands
spore run examples/commands -- build --output dist 'src tree'
spore build examples/commands --allow-terminal -o target/tool
target/tool inspect --help
target/tool inspect src --label ''
python3 tests/process.py
```

The `build` **subcommand of the example** just displays the decoded paths
in declaration order. `spore build` compiles the application to a native
executable for this host. Copy the executable to another directory and
run it without a compiler, source checkout or package cache.

## Write an application

Copy the [hello manifest](examples/hello-app/spore.toml) and adjust the path
to this repository. The selected private `main` takes the complete `List[Str]`
and returns `cli.Exit` using `~>`. `spore run` uses the package name as
argv[0]; a built executable preserves its invocation name. Non-UTF-8 argv is
rejected with status 2. The [pure adapter](src/bridge.sp) constructs a closure;
it does not read arguments or invoke `main` during checking or linking.

- [cli](src/cli.sp) writes text, numbers and arbitrary bytes, flushes the
  selected stream and reports failure. `Success`, `Failure` and `Usage` map
  to 0, 1 and 2. `Status` supports specific application codes (0–255).
- [command](src/command.sp) consumes each node name, routes to the first
  matching child and binds required or optional positional and named
  values in declaration order. `--` makes later tokens literal. `prepare`
  returns a diagnostic, help or a deferred call. Only `run` performs I/O.
  When printing help, it stops at the first failed write and returns
  `cli.Exit.Failure`. See [the command tree](examples/commands/src/main.sp).
- [file](src/file.sp) reads chunks of up to 4096 bytes using instance-local
  handles. An empty successful read means EOF. A stale handle has a distinct
  result. Open and read errors stop the invocation with status 2.
- [process](src/process.sp), [jobs](src/jobs.sp) and [clock](src/clock.sp)
  share a task driver. Compose captures and cancellable delays with
  `task.Task.all` or `task.Task.race`, then use `jobs.execute`. A finished
  process reports termination, input delivery, retained bytes, truncation
  and EOF independently. A timer returns false if no worker is available.

## Permissions

Checking and testing require no host authority. On `spore run` or `spore build`
the launcher accepts these independent opt-ins, disabled by default:

| Option | Grant |
| --- | --- |
| `--allow-argv-read` | stdin (`-`) and file paths exactly present in user arguments |
| `--allow-terminal` | prompts using `/dev/tty`, never redirected stdin; only a submitted empty line chooses the default |
| `--allow-argv-exec '1,:::'` | skip one user argument, split at exact `:::` tokens and grant each absolute command vector once |

The application cannot grant itself access by editing its manifest. Review the
whole application and platform before granting access. Commands receive empty
stdin and environment, no implicit shell, and the current working directory.
The provider retains up to 64 KiB per stream and waits for direct children on
cancellation. Neither file resolution nor child execution is sandboxed.

## Relationship to the specification

[The design proposal](spec/README.md) is not executable source. This version
uses an explicit parameter schema, handler name and Spore closure, not
compiler-generated bindings for arbitrary typed handlers. `Auto` reads the
explicit handler name. The compiler checks the actual application entry,
module visibility, purity and ABI, not every schema invariant in the proposal.
There is no implicit handler adaptation or automatic single-command root.
The old directory, write and environment effects are not silently enabled.

`spore test` exercises pure decisions; [process tests](tests/process.py) run
an actual relocated executable, check the arguments observed by handlers,
exercise a pseudo-terminal and reject illegal imports and pure I/O.
