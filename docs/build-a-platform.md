# Build a Platform: Step-by-Step Guide

`basic-cli` is Spore's reference platform repository. This guide walks through
every step used to build `basic-cli` and shows how to follow the exact same
structure when designing your own Spore platform (for CLI, HTTP services,
event loops, embedded runtimes, or C/Python host embedding).

Before starting, review [Architecture](architecture.md) for the trust model and
[Host Integration](host-integration.md) for how hosts bind to your platform's
external operations.

---

## Overview: The 8-Step Platform Blueprint

1. [Declare the platform manifest (`spore.toml`)](#step-1-declare-the-platform-manifest)
2. [Define the private host boundary (`src/native.sp`)](#step-2-define-the-private-host-boundary)
3. [Write the pure contract adapter (`src/bridge.sp`)](#step-3-write-the-pure-contract-adapter)
4. [Expose safe, typed public facades (`src/cli.sp`, `src/file.sp`)](#step-4-expose-safe-typed-public-facades)
5. [Separate pure logic from runtime effects (`src/command.sp`)](#step-5-separate-pure-logic-from-runtime-effects)
6. [Add cooperative async tasks (`src/jobs.sp`, `src/process.sp`, `src/clock.sp`)](#step-6-add-cooperative-async-tasks)
7. [Implement and bind a host provider](#step-7-implement-and-bind-a-host-provider)
8. [Wire three-tier tests, CI gates, and OIDC publishing](#step-8-three-tier-verification-ci-and-publishing)

---

## Step 1: Declare the Platform Manifest

Every Spore platform starts with `type = "platform"` in [spore.toml](../spore.toml):

```toml
[package]
name = "basic-cli"
version = "0.0.1-alpha.4"
type = "platform"

[platform]
contract-module = "bridge"
adapter-function = "connect"
host-module = "native"
exposes = ["cli", "command", "file", "jobs", "process", "clock"]
target = "spore-basic-cli-v1"
```

What each field enforces at compile time:

| Field | Role in `basic-cli` | Design Rule |
| --- | --- | --- |
| `type = "platform"` | Marks the package as a platform boundary | Applications select at most one direct platform dependency via `[project].platform` |
| `host-module` | Points to `src/native.sp` | **Never** list `host-module` inside `exposes`; only platform internals may import it |
| `exposes` | Public modules (`cli`, `command`, `file`, `jobs`, `process`, `clock`) | Forms the entire API surface an application can import |
| `contract-module` + `adapter-function` | `bridge.connect` | Compiler checks `connect(app_main) -> Exports` structurally against every app entry |
| `target` | `"spore-basic-cli-v1"` | Host providers verify `(package, version, module, target)` via `Origin` before linking |

> **Tip for C/Python/Go host SDKs:** If your platform will also be hosted from C
> or FFI languages via `spore-cabi`, add `[platform.c-abi]` with a C symbol
> `prefix` (for example `[platform.c-abi]\nprefix = "my_pf"`). Any application
> targeting your platform then inherits `c-abi` output from `spore build` without
> repeating `[build] target = "c-abi"`.

---

## Step 2: Define the Private Host Boundary

Put all unimplemented host primitives in a single private module
([src/native.sp](../src/native.sp)) using explicit `pub extern fn ... ~> ...;`
declarations:

```spore
import os;

pub extern fn argv() ~> List[Str];
pub extern fn text(stderr: Bool, value: Str) ~> Bool;
pub extern fn open(path: Str) ~> HostHandle;
pub extern fn read(input: HostHandle) ~> HandleResult[List[os.Byte]];
pub extern fn close(input: HostHandle) ~> HandleResult[Unit];
```

Follow three rules when designing `native.sp`:

1. **Use `pub extern fn` explicitly.** Calling `spore audit` on any application
   reports zero implicit externals only when every bodyless host declaration uses
   the `extern` keyword.
2. **Stay strictly within Spore's closed ABI.** Only cross-boundary value types
   (`Unit`, `Bool`, `Int`, `Str`, `List[Str]`, `List[os.Byte]`, `HostHandle`,
   `HandleResult[A]`, and `numeric.F64` / `Option[A]` when using the C ABI SDK)
   are allowed on `extern fn` signatures. Internal VM objects, closures, and
   `Ref` cells never cross the boundary.
3. **Require `HandleResult[A]` whenever taking `HostHandle`.** Spore verifies at
   type-check time that any host operation accepting a `HostHandle` returns
   `HandleResult[...]`, ensuring stale or closed resources always have a typed
   failure branch (`HandleResult.StaleHandle`).

Organize operations into clear logical groups (`1. Arguments & interactive
terminal`, `2. Console output`, `3. Generational file handles`, `4. Cooperative
async jobs`) as shown in [src/native.sp](../src/native.sp).

---

## Step 3: Write the Pure Contract Adapter

Create the contract module named in `spore.toml` ([src/bridge.sp](../src/bridge.sp)):

```spore
import cli;
import native;

type Exports { pub field run: () ~> Int; }

fn connect(app: List[Str] ~> cli.Exit) -> Exports {
    Exports { run: () => cli.exit_code(app(native.argv())) }
}
```

Key invariants of `bridge.sp`:

- **`connect` is a pure function (`->`), not an effectful computation (`~>`).**
  The compiler invokes `connect` logically during assembly/linking; it must only
  construct and return the `Exports` record containing effectful closures (`() ~> Int`).
- **Defer all host calls inside exported closures.** `native.argv()` and `app(...)`
  run only when the host invokes `exports.run`, never during `spore check` or
  `spore test`.
- **Map domain types back to stable host types.** Here `cli.Exit` stays rich
  and typed inside Spore applications, while `Exports.run` translates it to `Int`
  at the edge via pure `cli.exit_code`.

---

## Step 4: Expose Safe, Typed Public Facades

Never leak raw booleans, sentinel strings, or low-level host conventions directly
to application authors. Wrap `native.*` primitives into small public modules with
explicit algebraic data types:

- **Typed domain outcomes ([src/cli.sp](../src/cli.sp))**:
  - `Exit` (`Success`, `Failure`, `Usage`, `Status { code }`) prevents magic exit numbers.
  - `WriteResult` (`Written`, `Failed`) makes write failures explicit.
  - `TextInput` (`Ready { value }`, `End`, `Failure`) separates an empty submitted
    line (`""` -> `fallback`) from EOF (`End`) and read errors (`Failure`).
- **Resource handle safety ([src/file.sp](../src/file.sp))**:
  - Exposes `open(path) ~> HostHandle`, `read(input) ~> HandleResult[List[os.Byte]]`,
    and `close(input) ~> HandleResult[Unit]`.
  - Document and enforce the semantic distinction: an empty `List[os.Byte]` inside
    `HandleResult.Ok` means EOF, whereas `HandleResult.StaleHandle` means an
    invalid or already-closed handle (demonstrated in [examples/file-reader](../examples/file-reader/)).

---

## Step 5: Separate Pure Logic from Runtime Effects

Notice how [src/command.sp](../src/command.sp) avoids importing `native` at all.
Instead, it splits command handling into two distinct stages:

1. **Pure decision construction (`prepare(root, args) -> Decision`)**:
   - Traverses the command tree, validates argument counts and UTF-8 / NUL
     rules, constructs `os.Path` values, and returns `Decision` (`Invoke`,
     `Help`, or `Usage`).
   - Because `prepare` is pure (`->`), applications can test complex CLI routing
     in `fn test_*() -> Bool` using `spore test` with **zero host grants**.
2. **Thin effectful interpreter (`run(root, args) ~> cli.Exit`)**:
   - Calls `prepare`, invokes the captured closure on `Decision.Invoke`, or
     writes help/usage text via `cli`, stopping immediately on the first failed
     write.

Use this pattern in every platform subsystem: make 80% of your logic pure `->`
data transformations, and keep `~>` strictly at the boundary.

---

## Step 6: Add Cooperative Async Tasks

For non-blocking concurrency (timers, subprocesses, network I/O, or concurrent
races), look at [src/jobs.sp](../src/jobs.sp), [src/process.sp](../src/process.sp),
and [src/clock.sp](../src/clock.sp):

1. **Define a request/reply type family (`jobs.Request`, `jobs.Reply`)**:
   ```spore
   pub type Request {
       cases {
           Capture { pub field command: Command; }
           Delay { pub field milliseconds: Int; }
       }
   }

   pub fn Reply(q: Request) -> Type {
       match q {
           Request.Capture { ... } => Outcome,
           Request.Delay { ... } => Bool,
       }
   }
   ```
2. **Restrict raw request constructors with scoped visibility.** `jobs.capture` uses
   `pub(process)` and `jobs.delay` uses `pub(clock)`, so only `process` and
   `clock` can create raw `jobs.Request` tasks while apps compose `task.Task.all`
   and `task.Task.race` freely.
3. **Implement `task.Driver[Request, Reply]` in `driver()`**:
   - `submit` / `submit_cleanup` kick off non-blocking host operations (`native.capture`,
     `native.sleep`) and track `(key, ticket)` pairs in a local `Ref`.
   - `wait_any` blocks on `native.wait_any()`, pops the completed ticket, reads its
     typed reply, calls `native.finish()`, and returns `task.Poll.Ready`.
   - `cancel` removes the ticket, asks `native.cancel(key)` to cancel, and
     returns either `AlreadyCompleted { reply }` or `Cancelled {}` so losing
     branches of `task.Task.race` are always cleaned up cleanly before the winner resumes.

See [examples/task-runner](../examples/task-runner/) for a minimal timeout race
between `process.capture` and `clock.after`.

---

## Step 7: Implement and Bind a Host Provider

Once your platform package checks out on its own, bind a host implementation using
whichever integration channel fits your host language:

| Host Integration Path | Best For | Where Details Live |
| --- | --- | --- |
| **1. Built-in / Rust provider (`sporec-driver::platform`)** | Embedding directly in Rust launchers (used by `basic-cli` itself) | [docs/host-integration.md](host-integration.md#rust-host-embedding) |
| **2. Pure Spore provider (`--host host.toml`)** | Rapid prototypes and audited stdout/worker profiles without writing Rust or C | [docs/host-integration.md](host-integration.md#spore-authored-provider) |
| **3. Universal C ABI SDK (`spore-cabi` + `spore.h`)** | C, C++, Python (`ctypes`), Go, Swift, or multi-instance host processes | [docs/host-integration.md](host-integration.md#c-abi-host-sdk) |

In all three paths, the host:

1. Loads the checked application (`Checked::load` / `spore_checked_load`).
2. Checks `Origin` `(package, version, module, target)` against what it implements.
3. Binds every `native` operation with matching closed ABI signatures and exports
   (`Exports.run`).
4. Enforces host security policies **in the host launcher**, never in `spore.toml`.

---

## Step 8: Three-Tier Verification, CI, and Publishing

Mirror `basic-cli`'s three verification tiers when shipping your own platform:

1. **Tier 1 — Static Type-Check & Audit (No Host Execution)**
   ```sh
   spore format --check src examples
   spore check examples/hello-app
   spore audit --json examples/hello-app
   ```
   Confirm `spore audit` succeeds with zero unresolved assumptions or unexpected
   implicit externals.
2. **Tier 2 — Pure Unit Tests under Zero Host Authority**
   ```sh
   spore test examples/hello-app
   spore test examples/commands
   spore test examples/file-reader
   spore test examples/task-runner
   ```
3. **Tier 3 — Real Host Boundary Tests on Relocated Binaries**
   Follow [tests/process.py](../tests/process.py): build executables with `spore build`,
   run them from a separate temp directory, and verify:
   - Exact stdout/stderr and exit codes across pipes and sockets.
   - PTY interactive prompt semantics (`--allow-terminal`).
   - Permission denials when `--allow-argv-read` or `--allow-argv-exec` is omitted.
   - Timeout cancellation (`124`) cleanly terminates child processes.
   - Compiling a bad app that tries `import native;` or calls a `~>` function from
     a pure `->` function fails `spore check`.

Wire those checks into [mise.toml](../mise.toml), [prek.toml](../prek.toml),
[.github/workflows/ci-static-checks.yml](../.github/workflows/ci-static-checks.yml),
and [.github/workflows/ci-tests.yml](../.github/workflows/ci-tests.yml). Once
your platform passes CI, [.github/workflows/cd-release.yml](../.github/workflows/cd-release.yml)
demonstrates OIDC release submission to the Spore Registry on pushing a `v*` tag.

---

## New Platform Checklist

- [ ] `spore.toml`: `type = "platform"`, `host-module`, `exposes`, `contract-module`, `adapter-function`, `target` set; `host-module` excluded from `exposes`.
- [ ] `src/native.sp`: all host primitives declared with explicit `pub extern fn`, closed ABI types, and `HandleResult` on `HostHandle` operations.
- [ ] `src/bridge.sp`: pure `connect(...) -> Exports` wrapping only deferred `~>` closures.
- [ ] Public facades (`src/*.sp`): domain ADTs wrapping raw host types; pure logic (`->`) separated from I/O (`~>`).
- [ ] Progressive `examples/`: at least minimal app, pure-logic test app, handle-lifecycle app (if applicable), and cooperative task app (if async).
- [ ] Real host integration tests (`tests/`), `mise run check`, CI workflows, and README/docs up to date.
