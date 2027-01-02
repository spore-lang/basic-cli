# basic-cli

[English](README.md) | [简体中文](README.zh-CN.md)

`basic-cli` `0.0.1-alpha.4` is the official Unix command-line **reference
platform** for [Spore](https://github.com/spore-lang/spore). Both application
authors learning typed CLI architecture and platform authors designing new
Spore platforms can use this repository as a working, verified template.

## Why Start Here?

`basic-cli` demonstrates the complete Spore platform lifecycle in one clean
checkout:

- **Strict three-party separation**: private `pub extern fn` host boundaries
  ([src/native.sp](src/native.sp)), pure contract adapter
  ([src/bridge.sp](src/bridge.sp)), and safe public modules ([src/](src/)).
- **Pure-vs-effectful split**: test CLI parsing and routing under zero host
  authority with `spore test`, while keeping host I/O behind explicit `~>` effects.
- **Generational resource handles & cooperative tasks**: streaming `HostHandle`
  reads ([src/file.sp](src/file.sp)) and `task.Driver` process/timer racing
  ([src/jobs.sp](src/jobs.sp)).
- **Three-tier verification & OIDC publishing**: static checks + `spore audit`,
  pure Spore unit tests, real relocated-binary tests ([tests/process.py](tests/process.py)),
  CI gates, and Registry release workflows.

## Architecture Overview

```text
Application (`examples/*`)
  │ imports only `[platform].exposes`: cli, command, file, jobs, process, clock
  ▼
Platform (`basic-cli`: `spore.toml` + `src/`)
  ├── Pure contract adapter: `src/bridge.sp` -> `Exports { run: () ~> Int }`
  ├── Public facades:        `cli`, `command`, `file`, `process`, `clock`, `jobs`
  └── Private host boundary: `src/native.sp` (`pub extern fn`, NOT in `exposes`)
  ▼
Host Provider (`spore` built-in `spore-basic-cli-v1`, or custom Rust/C ABI host)
  ├── Verifies `Origin` (`package`, `version`, `module`, `target`)
  └── Enforces explicit capability opt-ins (`--allow-argv-read`, `--allow-terminal`, ...)
```

Deep dive: [Platform Architecture](docs/architecture.md) · [Host Integration](docs/host-integration.md)

## Repository Map

| Path | Purpose |
| --- | --- |
| [spore.toml](spore.toml) | Platform manifest (`type = "platform"`, `contract-module`, `host-module`, `exposes`, `target`) |
| [src/native.sp](src/native.sp) | Private host boundary (`21` explicit `pub extern fn` primitives across 4 groups) |
| [src/bridge.sp](src/bridge.sp) | Pure contract adapter converting `List[Str] ~> cli.Exit` into `Exports { run: () ~> Int }` |
| [src/cli.sp](src/cli.sp) | Typed `Exit`, `WriteResult`, `TextInput`, console output, and TTY prompts |
| [src/command.sp](src/command.sp) | Declarative command router (`prepare -> Decision` pure; `run ~> Exit` effectful) |
| [src/file.sp](src/file.sp) | Generational `HostHandle` wrapper (`open`, `read`, `close`) |
| [src/jobs.sp](src/jobs.sp) | Shared `task.Driver[Request, Reply]` scheduler (`pub(process)` / `pub(clock)` scoped primitives) |
| [src/process.sp](src/process.sp) & [src/clock.sp](src/clock.sp) | Public subprocess capture and cancellable delay tasks |
| [examples/](examples/README.md) | 4-level progressive suite (`hello-app` -> `commands` -> `file-reader` -> `task-runner`) |
| [tests/process.py](tests/process.py) | Host boundary tests on relocated binaries (`spore build`), PTY, pipes, permissions, and audit JSON |
| [docs/](docs/build-a-platform.md) | Step-by-step platform construction, architecture, and host-binding guides |
| [spec/](spec/README.md) | Historical non-executable MLTT design proposal (preserved for reference) |
| [mise.toml](mise.toml), [prek.toml](prek.toml), [.github/](.github/workflows/ci-tests.yml) | Pinned compiler toolchain (`0.0.1-alpha.6`), hooks, CI workflows, and OIDC Registry CD |

## Quick Start

Use [Spore `0.0.1-alpha.6`](https://github.com/spore-lang/spore/releases/tag/v0.0.1-alpha.6)
with `basic-cli` `0.0.1-alpha.4` (`Spore 0.0.1-alpha.3` through `0.0.1-alpha.5`
target earlier platform versions). Install the [pinned toolchain](mise.toml) and
run all checks:

```sh
mise install --locked
mise exec -- spore format --check src examples
mise exec -- spore check examples/hello-app
mise exec -- spore audit examples/hello-app
mise exec -- spore test examples/hello-app
mise exec -- spore run examples/hello-app
```

With matching `spore` on `PATH`, explore the progressive [examples](examples/README.md)
and host boundary suite:

```sh
mise run audit
mise run test
mise run check
```

To build a standalone native binary and run it outside the checkout:

```sh
spore build examples/commands --allow-terminal -o target/tool
target/tool inspect --help
target/tool inspect src --label ''
```

`spore build` embeds the platform and selected permissions into `target/tool`; no
Spore compiler, checkout, or package cache is needed when copying the executable
elsewhere.

## Build Your Own Platform (Step-by-Step)

Want to build a custom platform by following `basic-cli` step by step? Read the
full walkthrough in [Build a Platform: Step-by-Step Guide](docs/build-a-platform.md):

1. **Declare `[package]` + `[platform]`** in [spore.toml](spore.toml) (`host-module` stays private, `exposes` lists public modules, `target` names the protocol).
2. **Define closed-ABI host primitives** with explicit `pub extern fn` in [src/native.sp](src/native.sp).
3. **Write a pure `connect` adapter** in [src/bridge.sp](src/bridge.sp) returning deferred `Exports` thunks.
4. **Wrap primitives in typed ADTs** ([src/cli.sp](src/cli.sp), [src/file.sp](src/file.sp)) instead of leaking raw booleans or sentinels.
5. **Split pure decision logic from I/O** ([src/command.sp](src/command.sp)) so `spore test` works without OS privileges.
6. **Compose async work via `task.Driver`** ([src/jobs.sp](src/jobs.sp), [src/process.sp](src/process.sp), [src/clock.sp](src/clock.sp)) with `pub(...)` scoped primitives.
7. **Bind a host provider** via Rust `sporec-driver`, `--host host.toml`, or the Universal C ABI SDK ([docs/host-integration.md](docs/host-integration.md)).
8. **Verify all three tiers** (`spore check`/`audit`, `spore test`, and real binary/host tests in [tests/process.py](tests/process.py)) and publish via OIDC ([cd-release.yml](.github/workflows/cd-release.yml)).

## Application Permissions (Unix Provider)

Checking and pure testing (`spore check`, `spore test`) require **no host
authority**. On `spore run` or `spore build`, capabilities are explicit,
independent launcher opt-ins (all disabled by default):

| Flag | Capability Granted | Example |
| --- | --- | --- |
| `--allow-argv-read` | Open `-` (stdin) and literal file paths passed on argv | [file-reader](examples/file-reader/) |
| `--allow-terminal` | Prompt via `/dev/tty` (never falls back to redirected stdin; empty line selects fallback) | [commands](examples/commands/) |
| `--allow-argv-exec '1,:::'` | Skip 1 app arg, split at `:::` tokens, allow each absolute command vector once | [task-runner](examples/task-runner/) |
| `--allow-output-file` | Let callers pass `--output-file PATH --` to persist stdout atomically on exit `0` | Any `basic-cli` app |

Applications cannot grant themselves access by editing `spore.toml`. Subprocesses
start with empty stdin, empty environment, no shell, and current working
directory; streams capture up to 64 KiB each and wait for direct children on
cancellation. Neither file resolution nor child execution is sandboxed.

## Relationship to `spec/`

[The design specification directory](spec/README.md) preserves the original
non-executable MLTT design proposal and is retained for historical reference. The
authoritative, compiler-verified contract and architecture for `0.0.1-alpha.4`
live in [src/](src/), [docs/](docs/build-a-platform.md), and [tests/process.py](tests/process.py).
