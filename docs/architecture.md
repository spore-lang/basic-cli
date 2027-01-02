# Platform Architecture

`basic-cli` follows Spore's strict three-party trust boundary: **Application**,
**Platform**, and **Host Provider**. Neither the application nor platform
metadata can elevate its own OS privileges.

## Three-Party Trust Model

```text
+-----------------------------------------------------------------------+
| 1. Application (e.g. examples/commands, examples/file-reader)         |
|    - Selects platform = "basic-cli" in spore.toml                     |
|    - Imports only modules listed in [platform].exposes                |
|    - Cannot import `native` or forge `Origin`                         |
+-----------------------------------+-----------------------------------+
                                    | typed Spore calls (pure -> & effectful ~>)
                                    v
+-----------------------------------------------------------------------+
| 2. Platform (`basic-cli` in src/)                                     |
|    Public Facades (in [platform].exposes):                            |
|      cli       command       file       process       clock           |
|        \          |            |            \         /               |
|         \         |            |             v       v                |
|          \        |            |        jobs (task.Driver[Req,Rep])   |
|           \       v            |           /                          |
|            +--> [cli] <--------+----------+                           |
|                   |                                                   |
|    Contract Adapter (pure ->):    Private Host Boundary (not exposed):|
|      bridge.sp (Exports.run)  -->   native.sp (21 pub extern fn)      |
+-----------------------------------+-----------------------------------+
                                    | closed ABI boundary (SporeOrigin check)
                                    v
+-----------------------------------------------------------------------+
| 3. Host Provider (Unix launcher / Rust embed / C ABI / Spore provider)|
|    - Matches SporeOrigin (package, version, module, target)           |
|    - Enforces explicit capability grants (--allow-argv-read, etc.)    |
|    - Owns SporeResourceTable (HostHandle generations & lease drain)   |
|    - Schedules async Poll/Wake completions and translates Exports.run |
+-----------------------------------------------------------------------+
```

## Module Dependency Map

Every file inside [src/](../src/) has one narrow responsibility:

| Module | Visibility | Imports | Responsibility |
| --- | --- | --- | --- |
| [native.sp](../src/native.sp) | Private (`host-module`) | `os` | Declares all 21 `pub extern fn` host boundaries on closed ABI types |
| [bridge.sp](../src/bridge.sp) | Contract (`contract-module`) | `cli`, `native` | Pure `connect(app) -> Exports` wrapping `Exports { run: () ~> Int }` |
| [cli.sp](../src/cli.sp) | Exposed | `native`, `os` | Typed `Exit`, `WriteResult`, `TextInput`, console streams, TTY prompts |
| [command.sp](../src/command.sp) | Exposed | `cli`, `os` | Pure `prepare(root, args) -> Decision` & effectful `run(root, args) ~> Exit` |
| [file.sp](../src/file.sp) | Exposed | `native`, `os` | Streaming `HostHandle` wrapper (`open`, `read`, `close`) |
| [jobs.sp](../src/jobs.sp) | Exposed | `os`, `native`, `task` | `Request`/`Reply` family, `Outcome`, `task.Driver` loop, `execute` |
| [process.sp](../src/process.sp) | Exposed | `jobs`, `os`, `task` | Public command builder, deferred `capture`, immediate `run` |
| [clock.sp](../src/clock.sp) | Exposed | `jobs`, `task` | Cancellable `after(ms)` timer task |

## Static Compiler Guarantees

When an application depends on `basic-cli`, `spore check` enforces four invariants
before any code runs:

1. **Private host encapsulation:** `[platform].host-module = "native"` is
   excluded from `exposes`. Any application writing `import native;` is rejected
   at type-check time (verified in [tests/process.py](../tests/process.py)).
2. **Pure vs. effectful separation (`->` vs. `~>`):** All host primitives use
   `~>`. Pure proof obligations and `fn test_*() -> Bool` functions cannot call
   `native.*` or `cli.*` directly; `spore test` executes with zero host authority.
3. **Closed cross-boundary ABI:** Only closed data types (`Unit`, `Bool`, `Int`,
   `Str`, `List[Str]`, `List[os.Byte]`, `HostHandle`, `HandleResult[A]`) cross
   `native.sp` and `Exports`. Internal closures, `Ref` cells, and VM heaps stay
   isolated inside the instance.
4. **Origin-checked linking & host-enforced capabilities:** `spore.toml` cannot
   grant file, terminal, or subprocess permissions. Only the host launcher grants
   them explicitly (`--allow-argv-read`, `--allow-terminal`, `--allow-argv-exec`,
   `--allow-output-file`) after verifying `Origin { package: "basic-cli", module: "native", target: "spore-basic-cli-v1", ... }`.
