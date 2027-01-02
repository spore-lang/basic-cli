# basic-cli

[English](README.md) | [简体中文](README.zh-CN.md)

`basic-cli` `0.0.1-alpha.4` 是 [Spore](https://github.com/spore-lang/spore)
官方的 Unix 命令行**标杆平台（Reference Platform）**仓库。无论你是用 Spore
编写命令行应用，还是希望参考一套完整规范工程来开发自己的新平台（CLI、服务、事件循环或 C/Python 宿主集成），都可以直接按本仓库的结构与步骤推进。

## 核心设计要点

- **严格三方边界**：私有宿主机边界（[src/native.sp](src/native.sp)）、纯函数契约适配器（[src/bridge.sp](src/bridge.sp)）与公开安全抽象模块（[src/](src/)）。
- **纯逻辑与副作用分离**：在零宿主权限下用 `spore test` 单测命令解析与参数校验；运行时 I/O 严格隔离在 `~>` 边界之后。
- **代次句柄与协作式并发**：基于 `HostHandle` / `HandleResult` 的安全流式读取（[src/file.sp](src/file.sp)），以及基于 `task.Driver` 的子进程与可取消定时器竞争调度（[src/jobs.sp](src/jobs.sp)）。
- **三层验证、CI 门禁与 OIDC 发版**：覆盖 `spore check` / `audit`、纯单测、`spore build` 独立可执行产物跨目录边界测试（[tests/process.py](tests/process.py)）以及向 Spore Registry 的 OIDC 自动发布流水线。

## 分层架构图

```text
应用层（`examples/*`）
  │ 只允许导入 `[platform].exposes`：cli, command, file, jobs, process, clock
  ▼
平台层（`basic-cli`：`spore.toml` + `src/`）
  ├── 纯契约适配：`src/bridge.sp` -> `Exports { run: () ~> Int }`
  ├── 公开门面：  `cli`、`command`、`file`、`process`、`clock`、`jobs`
  └── 私有宿主边界：`src/native.sp`（显式 `pub extern fn`，绝不放入 `exposes`）
  ▼
宿主提供者（`spore` 内置 `spore-basic-cli-v1`，或自定义 Rust / Spore / C ABI 宿主）
  ├── 校验平台来源 `Origin`（package, version, module, target）
  └── 执行显式命令行授权（--allow-argv-read / --allow-terminal / --allow-argv-exec）
```

延伸阅读（英文技术参考）：[架构设计](docs/architecture.md) · [宿主集成指南](docs/host-integration.md) · [完整 8 步搭建教程](docs/build-a-platform.md)

## 仓库目录结构

| 路径 | 职责说明 |
| --- | --- |
| [spore.toml](spore.toml) | 平台清单（声明 `type = "platform"`、`contract-module`、`host-module`、`exposes`、`target`） |
| [src/native.sp](src/native.sp) | 私有宿主边界（按 4 类能力分区的 21 个显式 `pub extern fn` 声明） |
| [src/bridge.sp](src/bridge.sp) | 纯适配函数 `connect`，将应用 `main: List[Str] ~> cli.Exit` 包装为 `Exports.run` |
| [src/cli.sp](src/cli.sp) | 类型安全的 `Exit`、`WriteResult`、`TextInput`、标准流输出与 `/dev/tty` 交互提示 |
| [src/command.sp](src/command.sp) | 命令树路由（纯函数 `prepare -> Decision` 与效应外壳 `run ~> Exit` 彻底分离） |
| [src/file.sp](src/file.sp) | 基于代次 `HostHandle` 的文件与标准输入流读取封装 |
| [src/jobs.sp](src/jobs.sp) | 共享 `task.Driver[Request, Reply]` 协作调度器（使用 `pub(process)` / `pub(clock)` 限定可见性） |
| [src/process.sp](src/process.sp) / [src/clock.sp](src/clock.sp) | 子进程输出捕获与可取消毫秒定时器 |
| [examples/](examples/README.md) | 4 级循序渐进示例（`hello-app` -> `commands` -> `file-reader` -> `task-runner`） |
| [tests/process.py](tests/process.py) | 独立产物跨目录边界实测（PTY、管道/数据报截断、权限拒绝、`audit --json`、超时终止） |
| [docs/](docs/build-a-platform.md) | 从零开发一个 Spore 平台的分步指南、架构与宿主对接文档 |
| [spec/](spec/README.md) | 早期历史 MLTT 规约提案存档（非可执行源码） |
| [mise.toml](mise.toml) / [prek.toml](prek.toml) / [.github/](.github/workflows/ci-tests.yml) | 锁定编译器工具链（`0.0.1-alpha.6`）、提交钩子、CI 与 OIDC 发版工作流 |

## 快速体验

当前 `basic-cli` `0.0.1-alpha.4` 匹配 [Spore `0.0.1-alpha.6`](https://github.com/spore-lang/spore/releases/tag/v0.0.1-alpha.6)
（`0.0.1-alpha.3` ~ `0.0.1-alpha.5` 对应早期平台版本）。安装 [mise.toml](mise.toml) 锁定的工具链后即可执行：

```sh
mise install --locked
mise exec -- spore format --check src examples
mise exec -- spore check examples/hello-app
mise exec -- spore audit examples/hello-app
mise exec -- spore test examples/hello-app
mise exec -- spore run examples/hello-app
```

也可以一键运行全量示例审计、测试与仓库静态检查：

```sh
mise run audit
mise run test
mise run check
```

将应用编译为脱离源码与编译器环境的独立原生可执行文件：

```sh
spore build examples/commands --allow-terminal -o target/tool
target/tool inspect --help
target/tool inspect src --label ''
```

## 一步一步做你自己的平台（8 步路线图）

如果你想参照 `basic-cli` 从零搭建自己的 Spore 平台，核心流程如下（每一步的完整代码拆解见 [docs/build-a-platform.md](docs/build-a-platform.md)）：

1. **第 1 步：编写平台清单（[spore.toml](spore.toml)）**
   配置 `type = "platform"`、`contract-module`、`adapter-function`、`host-module`、`exposes` 与 `target`。务必保证 `host-module` 不在 `exposes` 中；若需导出 C ABI 给 C/Python/Go 等宿主，额外添加 `[platform.c-abi]` 前缀。
2. **第 2 步：声明私有宿主边界（[src/native.sp](src/native.sp)）**
   全部底层原语必须写显式 `pub extern fn ... ~> ...;`，严格遵守封闭 ABI 类型集合，并在接受 `HostHandle` 时返回 `HandleResult[A]`。
3. **第 3 步：实现纯函数契约适配器（[src/bridge.sp](src/bridge.sp)）**
   确保 `connect` 本身是纯函数（`->`），只构造并返回包着效应闭包（`() ~> Int`）的 `Exports` 记录，绝不在链接/检查阶段触发 I/O。
4. **第 4 步：封装安全、强类型的公开门面（[src/cli.sp](src/cli.sp)、[src/file.sp](src/file.sp)）**
   用领域代数类型（`Exit`、`WriteResult`、`TextInput`、`HandleResult`）屏蔽裸布尔值、哨兵值和失效句柄风险。
5. **第 5 步：将纯决策逻辑与 I/O 外壳分离（[src/command.sp](src/command.sp)）**
   让路由解析、参数校验留在纯函数 `prepare(...) -> Decision` 中，使所有业务应用都能在不授予任何系统权限的前提下跑 `spore test`。
6. **第 6 步：基于 `task.Driver` 搭建协作式异步调度（[src/jobs.sp](src/jobs.sp)、[src/process.sp](src/process.sp)、[src/clock.sp](src/clock.sp)）**
   用依赖类型族 `Request`/`Reply` 建模请求与应答，并用 `pub(process)` / `pub(clock)` 对内部发包原语做最小可见性隔离。
7. **第 7 步：接入或实现宿主提供者（[docs/host-integration.md](docs/host-integration.md)）**
   按需选择 Rust `sporec-driver::platform` 嵌入、Spore `--host host.toml` 纯实现，或通过 `spore-cabi`（`spore.h` + `spore_bindings_add_operation_out`）接入 C/Python 等其他语言宿主。
8. **第 8 步：搭建三层验证、CI 门禁与 OIDC 发版**
   同时覆盖静态检查/零隐式外部审计（`check`/`audit`）、零权限纯单测（`test`）以及编译后独立二进制定向边界实测（[tests/process.py](tests/process.py)），并通过标签推送触发 [cd-release.yml](.github/workflows/cd-release.yml) OIDC 发布至 Spore Registry。

## 应用权限说明（Unix 提供者）

静态检查与纯单元测试（`spore check`、`spore test`）不需要任何系统权限。只有执行 `spore run` 或 `spore build` 时，启动器才按显式开关授予权限（默认全关）：

| 启动开关 | 授予的能力 | 对应示例 |
| --- | --- | --- |
| `--allow-argv-read` | 允许打开命令行参数里的字面文件路径，或用 `-` 读取标准输入 | [file-reader](examples/file-reader/) |
| `--allow-terminal` | 允许通过 `/dev/tty` 提示交互输入（不回退到重定向 stdin；空行选择默认值） | [commands](examples/commands/) |
| `--allow-argv-exec '1,:::'` | 跳过 1 个前置参数，按 `:::` 切分，按绝对路径顺序一对一放行子进程 | [task-runner](examples/task-runner/) |
| `--allow-output-file` | 允许调用方通过 `--output-file PATH --` 在退出码为 `0` 时原子落盘标准输出 | 任意 `basic-cli` 应用 |

应用无法通过修改清单自行提权。子进程默认拥有空标准输入、空环境变量、无隐式 shell，每个输出流最多缓冲 64 KiB，取消任务时宿主会等待直接子进程退出；路径解析与子进程本身不在 OS 沙箱中隔离。

## 与 `spec/` 目录的关系

[spec/](spec/README.md) 目录保留了早期的非可执行 MLTT 规约提案原稿供历史参考；面向当前工具链的可执行平台契约与工程实践，请以 [src/](src/)、[docs/](docs/build-a-platform.md) 与 [tests/process.py](tests/process.py) 为准。
