# Host Integration Reference

This document maps `basic-cli`'s exact host contract (`spore-basic-cli-v1`) and
shows how to host your own custom Spore platforms via Rust, a pure Spore
provider, or the C ABI SDK.

## 1. The `spore-basic-cli-v1` Contract

A host linking against `basic-cli` verifies:

- **Origin:** `package = "basic-cli"`, `version = "0.0.1-alpha.4"`, `module = "native"`, `target = "spore-basic-cli-v1"`
- **Export:** `run: () ~> Int` (returns `0..=255` exit status; non-UTF-8 `argv` or bad exit codes yield status `2`)

### Complete Operation Table (21 `pub extern fn` Operations)

| Group | Operation | Signature (`native.sp`) | Host Responsibility & Grant |
| --- | --- | --- | --- |
| **Args & TTY** | `argv` | `() ~> List[Str]` | Returns UTF-8 `argv` (`argv[0]` is app name); invalid UTF-8 rejects with exit status `2` |
| | `terminal` | `(label: Str) ~> List[Str]` | Requires `--allow-terminal`. Writes prompt to `/dev/tty`, reads submitted line: `["ok", line]` or `["end"]` on EOF or `[]` on denial/error |
| **Console** | `text` | `(stderr: Bool, value: Str) ~> Bool` | Writes UTF-8 text to stdout (`false`) or stderr (`true`) and flushes; returns `false` on write failure |
| | `integer` | `(stderr: Bool, value: Int) ~> Bool` | Formats decimal `Int` and writes/flushes to the selected stream |
| | `write` | `(stderr: Bool, value: List[os.Byte]) ~> Bool` | Writes raw bytes and flushes cleanly (unless `--output-file` redirects stdout until exit status `0`) |
| **Files** | `open` | `(path: Str) ~> HostHandle` | Requires `--allow-argv-read`. Opens literal argv file path or `-` (stdin); stops with status `2` if denied or missing |
| | `read` | `(input: HostHandle) ~> HandleResult[List[os.Byte]]` | Reads up to 4096 bytes (`[]` = EOF); stale handle returns `HandleResult.StaleHandle {}` |
| | `close` | `(input: HostHandle) ~> HandleResult[Unit]` | Retires handle generation and closes descriptor (`StaleHandle {}` if already closed) |
| **Async Jobs** | `capture` | `(tool: Str, args: List[Str], input: List[os.Byte]) ~> Int` | Queues child process (checked against `--allow-argv-exec` grants); returns positive key or negative on immediate deny/fail |
| | `sleep` | `(milliseconds: Int) ~> Int` | Registers cancellable timer worker; returns non-zero ticket key (`0` if unavailable) |
| | `wait_any` | `() ~> Int` | Blocks until the next pending job completes, returning its key |
| | `cancel` | `(key: Int) ~> Bool` | Cancels job; returns `true` if it already completed before cancellation (result still staged), `false` if cancelled |
| | `denied` | `() ~> Bool` | Inspects active completed job: true if rejected by host command grant |
| | `available` | `() ~> Bool` | Inspects active completed job: true if worker/timer resource was available |
| | `started` | `() ~> Bool` | Inspects active completed job: true if child process spawned |
| | `result` | `() ~> Int` | Exit code (`>= 0`) or negated signal (`-sig`) for the completed child process |
| | `written` | `() ~> Bool` | True if all stdin input bytes were delivered to the child |
| | `bytes` | `(stderr: Bool) ~> List[os.Byte]` | Captured stdout (`false`) or stderr (`true`) bytes (capped at 64 KiB per stream) |
| | `truncated` | `(stderr: Bool) ~> Bool` | True if captured stream exceeded the 64 KiB host buffer |
| | `eof` | `(stderr: Bool) ~> Bool` | True if stream reached EOF cleanly |
| | `finish` | `() ~> Unit` | Releases staged completion buffers/wait state after `jobs.sp` consumes them |

---

## 2. Hosting Your Own Platform

When you author a new platform (`type = "platform"`), choose one of Spore's
three supported host mechanisms:

### Option A: Rust Host Embedding (`sporec-driver::platform`)

Ideal for custom Rust binaries, CLI launchers, and services (like `basic-cli`'s
built-in provider in Spore's `spore-batch` crate):

1. Check the app and platform: `let checked = Checked::load(project_root)?;`
2. Verify `Origin` matches your target protocol.
3. Build `Bindings` with `.export(...)` and `.operation(...)`, using `Resources`
   for generational `HostHandle` management and `Wake` tokens for `Poll::Pending`
   completions.
4. Link and run: `let program = checked.link(&origin, bindings)?;` then
   `let mut inst = program.instantiate(state)?;`.

### Option B: Pure Spore Provider (`--host host.toml`)

Ideal for lightweight stdout/CLI platforms without native host code (for example
Spore's `examples/write-cli`):

1. Configure `host.toml` (`[provider]` pointing to your platform path, `target`,
   `provider.sp`, and `factory = "provide"`).
2. Implement `provide` returning the compiler-derived `ports.Provider` record.
3. Run with `spore run app --host host.toml` or bundle via `spore build app --host host.toml`.

### Option C: Universal C ABI SDK (`spore-cabi` / `spore.h`)

Ideal for embedding Spore platform apps in C, C++, Python (`ctypes`), Go, or
Swift without exposing Spore's internal VM representations:

1. Declare `[platform.c-abi]` with `prefix = "<prefix>"` in your platform's
   `spore.toml`.
2. Run `spore build` in the platform or consumer application directory to emit
   `target/cabi/spore.h`, `<prefix>_host.h`, `spore-cabi.pc`, and
   `cabi-manifest.json`.
3. In C/C++, populate `<Prefix>HostOps`, call `<prefix>_register_bindings`,
   validate `<prefix>_expected_origin(NULL)` with `spore_checked_link`, and invoke
   `<prefix>_start_<export>` / `spore_instance_call_sync` / `spore_instance_resume`.
   Dynamic runtimes whose FFI callbacks cannot return structs by value (such as
   Python `ctypes`) register operations via `spore_bindings_add_operation_out`.
