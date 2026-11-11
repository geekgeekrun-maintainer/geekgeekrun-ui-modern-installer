# Research: 安装 / 卸载生命周期钩子

**Feature**: [spec.md](spec.md) | **Date**: 2026-11-11

本文件记录 Phase 0 的决定。代码现状以 `master`（含 001 / 002）为准：页面回调（`WelcomeCreate`、`FinishCreate`、`un.ConfirmCreate`、
`un.DoneCreate`）运行在 NSIS 主线程上，也就是 `DuiInstaller.dll` 的界面线程；`Section "Install"` / `Section "Uninstall"` 运行在
NSIS 的工作线程上，插件用 `UiThreadDispatcher` 把调用转到界面线程。

## R1. 钩子在 12 个点的落点

| # | 钩子点 | 界面模式下的位置 | 静默模式（`/S`）下的位置 | 线程 |
|---|--------|------------------|--------------------------|------|
| 1 | `before_progress` | `WelcomeCreate`：`ShowWelcome` 返回 `next` 之后（失败时回到 `ShowWelcome` 循环） | `Section "Install"` 开头，紧接着执行 2 | 界面 / 工作 |
| 2 | `before_extract` | `Section "Install"` 开头，`stage.prepare` 之前 | 同左 | 工作 |
| 3 | `after_extract` | payload 之后、`stage.config` 之前 | 同左 | 工作 |
| 4 | `after_registry` | 卸载注册表项写完之后（快捷方式之前） | 同左 | 工作 |
| 5 | `finish_shown` | 插件在完成页可见后回调 `finish_shown`（新回调） | `.onInstSuccess` 中依次执行 5、6 | 界面 / 主 |
| 6 | `finish_closed` | `FinishCreate`：`ShowFinish` 返回之后、创建桌面快捷方式与“立刻启动”之前 | 同上 | 界面 / 主 |
| 7 | `un_before_progress` | `un.ConfirmCreate`：返回 `start` 之后（失败时回到确认页循环） | `Section "Uninstall"` 开头，紧接着执行 8 | 界面 / 工作 |
| 8 | `un_before_delete` | `Section "Uninstall"` 开头，删除之前 | 同左 | 工作 |
| 9 | `un_after_delete` | `un.DuiRemoveLogged` 之后 | 同左 | 工作 |
| 10 | `un_after_registry` | `DeleteRegKey` 之后 | 同左 | 工作 |
| 11 | `un_done_shown` | 插件在卸载完成页可见后回调 `un_done_shown`（新回调） | `un.onUninstSuccess` 中依次执行 11、12 | 界面 / 主 |
| 12 | `un_done_closed` | `un.DoneCreate`：`ShowUninstallDone` 返回之后、打开网址之前 | 同上 | 界面 / 主 |

- **Decision**: 钩子点 6 放在“创建桌面快捷方式 / 立刻启动”**之前**：打包者可以在产品首次启动前写入首次运行参数；上下文里已经有用户的选择。
  钩子点 12 放在打开网址之前，理由相同。
- **Decision**: 钩子点 5、11 发生在插件的模态页面内部，脚本拿不到这个时机，所以插件新增两个回调名（沿用 `RegisterCallback`），
  在页面第一次绘制完成后通过 `Defer` 调用脚本函数（与现有 `validate` 回调同一机制，运行在界面线程）。
- **Rationale**: 页面回调与区段之外，NSIS 没有其它能精确对应这些时刻的位置；静默模式没有页面，用安装 / 卸载成功回调与区段开头补齐顺序，
  满足 FR-023 “全部按顺序执行”。

## R2. 运行命令：新增无界面插件 `HookRunner.dll`，不用 nsExec

- **Decision**: 在本仓库新增一个很小的 NSIS 插件 `HookRunner.dll`（C++17、`/MT`、不依赖 Duilib），只负责“启动进程 → 收集结果”。
  所有“何时运行、运行什么、结果怎么处理”的逻辑仍在 NSIS 脚本里（原则 I）。
- **为什么不用 NSIS 自带的 nsExec**（原则 VII 要求说明）:
  1. **界面线程不能被阻塞（原则 II、FR-021）**：页面钩子点在界面线程上执行。nsExec 只是等待子进程，不会替调用线程处理窗口消息，
     命令运行超过约 5 秒窗口就会被系统判为“未响应”。HookRunner 在调用线程拥有窗口时用 `MsgWaitForMultipleObjectsEx` 一边等一边处理消息，
     窗口照常拖动、重绘；在工作线程上则直接等待。
  2. **超时要结束整棵进程树（FR / SC-005）**：nsExec 超时只结束直接子进程，批处理启动的子进程会留下来。HookRunner 把子进程放进
     Job 对象（`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`），超时或安装器退出时整棵树一起结束。
  3. **stdout / stderr 分开、大输出不卡（FR-012、FR-014、SC-006）**：两个管道由读线程持续排空，保留开头供脚本使用、截断到 64 KB 写日志。
  4. **编码（FR-014）**：输出按“UTF-16 BOM → 合法 UTF-8 → 系统 OEM 代码页”依次判定后转成 Unicode，脚本拿到的是可读文字。
  5. **把上下文同时放进环境变量**：批处理读 INI 不方便，HookRunner 把上下文每一项设为子进程的 `DUI_HOOK_<KEY>` 环境变量。
- **静默模式**：`HookRunner.dll` 不是界面插件，静默时加载它不违反原则 I（原则 I 约束的是 UI 插件）。
- **只在配置了钩子时打包**：NSIS 只把被调用到的插件打进安装包。钩子调用都包在 `!ifdef` 里，没有任何钩子配置时安装包里没有
  `HookRunner.dll`，体积不变（FR-025）。
- **Spike 结果（T014，2026-11-11，`tests/contract/spike-page-wait.nsi`）**: 在完成页回调（界面线程）里等待一个约 10 秒的命令，
  每 200 ms 向窗口 `SendMessageTimeout(WM_NULL, SMTO_ABORTIFHUNG, 1000 ms)` 并检查 `IsHungAppWindow`：

  | 方式 | 采样 | ≥ 100 ms 或超时 | 系统判为“未响应” | 最长 |
  |------|------|-----------------|------------------|------|
  | `nsExec::Exec` | 23 | 23 | 18 | 1021 ms（超时） |
  | `HookRunner::Run` | 43 | 1 | 0 | 224 ms（命令刚启动时） |

  结论：nsExec 在界面线程上会让窗口“未响应”，HookRunner 的消息处理等待满足原则 II / FR-021。
  Job 对象在本机由 Pester（PowerShell 7，位于 Windows Terminal 的 Job 内）启动安装器时可正常分配，超时用例结束了整棵进程树（T013）。
- **Alternatives considered**: ExecDos（第三方，仍不处理消息循环）；把运行逻辑放进 `DuiInstaller.dll`（静默模式不能加载 UI 插件，
  而静默也要执行钩子）；`ExecWait` + 输出重定向到文件（同样阻塞界面线程，且拿不到 stderr 分离与超时）。

## R3. 钩子配置：构建期的 NSIS 头文件

- **Decision**: 打包者在 `installer/hooks.nsh`（默认空）里用 `!define` 为每个钩子点配置；`installer.nsi` 在 `!ifdef HOOKS_FILE`
  时包含指定文件（`scripts/build.ps1 -Hooks <path>`）。每个钩子点的配置项：

  | 名称 | 含义 | 默认 |
  |------|------|------|
  | `HOOK_<name>_CMD` | 命令行（可用 NSIS 变量：`$INSTDIR`、`$SYSDIR`、`$DuiHookCtx`、`$DuiHookResult`、`$DuiHookDir`） | 未定义 = 不执行 |
  | `HOOK_<name>_TIMEOUT` | 超时（毫秒） | 区段内 120000；页面 15000 |
  | `HOOK_<name>_OK` | 成功返回值，逗号分隔 | `0` |
  | `HOOK_<name>_ONFAIL` | `abort` / `ignore` / `ask` | 区段内 `abort`；页面 `ignore`（FR-016） |
  | `HOOK_<name>_STAGE` | 进度页阶段文字所用的 LangString 名称 | `hook.stage.default` |
  | `HOOK_<name>_KEEP` | 需要保留到后续钩子与卸载的结果键，逗号分隔 | 空 |
  | `HOOK_<name>_HANDLER` | 打包者自己的处理函数名（卸载钩子需以 `un.` 开头） | 未定义 |
  | `HOOK_FILES_DIR` | 随安装包 / 卸载程序携带的辅助文件目录（全局） | 未定义 |

- **Rationale**: 构建期确定、打进安装包，最终用户改不了（FR-006）；命令里可以直接写 NSIS 变量，不需要另外的占位符语法；
  未定义的钩子在编译期就被排除（FR-002、FR-025）。
- **Alternatives considered**: 运行时读取外部 `hooks.ini`（可被替换，违反 FR-006）；嵌入 INI 再在运行时解析（多一层解析，且仍需 NSIS 变量展开）。

## R4. 上下文文件与环境变量

- **Decision**: 每次执行前把上下文写到 `$PLUGINSDIR\hooks\context.ini`（UTF-16LE + BOM，先写 BOM 再 `WriteINIStr`，
  这样 Windows 的 INI API 以 Unicode 读写，任意字符原样保留），路径放在 `$DuiHookCtx`。键的列表见 [data-model.md](data-model.md) 与
  [contracts/hook-io.md](contracts/hook-io.md)。尚未确定的项写 `unknown`（FR-009）。
- **Decision**: HookRunner 读取 `[context]` 段，把每一项以 `DUI_HOOK_<KEY 大写>` 设为子进程环境变量（不影响安装器自身环境）。
- **Rationale**: 文件满足 FR-010（一个参数拿到全部信息、值不进命令行）；环境变量让批处理直接 `%DUI_HOOK_INSTALL_DIR%` 使用。
  Windows 路径中不可能出现双引号，但会出现 `&`、`%`、`^`、空格、中文：放在文件 / 环境变量中都不会被命令行解析。
- **Note**: spec 中验收示例的路径 `A "B"` 在 Windows 上不合法，已改为 `D:\测试 目录\A&B %PATH%\abcd`。

## R5. 结果文件与 stdout

- **Decision**: 命令把结构化结果写到 `$DuiHookResult`（`$PLUGINSDIR\hooks\result.ini`，执行前删除），`[result]` 段：
  `message`（给用户看的文字）、`action`（`continue` / `abort`）、`keep.<key>`（要保留的值），其它键原样提供。
  HookRunner 在返回前把结果文件统一转成 UTF-16LE（命令可以写 UTF-8 / UTF-8 BOM / UTF-16 / ANSI），脚本用 `ReadINIStr` 读取。
- **Decision**: HookRunner 返回给脚本：状态（`ok` / `timeout` / `error:<Win32 错误码>`）、返回值、stdout 开头（≤ 1000 字符，FR-014）；
  完整 stdout / stderr（各截断到 64 KB）由 HookRunner 直接写进钩子日志。
- **Rationale**: NSIS 默认字符串上限 1024 字符，结构化数据走文件最稳；stdout 主要给日志与简单判断。

## R6. 失败判定、策略与“中止”的落实

- **失败** = 启动失败、超时、返回值不在 `_OK` 列表、或 `result.action=abort`（FR-015）。其中 `result.action=abort` 是命令的明确请求，直接决定为 `abort`，不受 `ONFAIL` 影响（FR-016）。
- **ask**：界面模式用新的三按钮对话框（重试 / 跳过 / 退出）；静默模式按 `abort` 处理（FR-023）。
- **abort 的实现**（FR-017）：
  - 1：`MessageBox` 改为插件对话框显示 `message`，然后回到 `ShowWelcome`（`${Do}` 循环）；静默时在区段开头 `Abort`（此时日志为空，回滚无事可做）。
  - 2–4：`Abort` → 现有 `.onInstFailed` 回滚（与写入失败同一路径）。
  - 5、6：显示提示，`SetErrorLevel 3`，继续收尾退出（不回滚）。
  - 7：显示提示，回到确认页；静默时区段开头 `Abort`。
  - 8–10：`Abort` → `un.onUninstFailed`；8 时尚未删除任何内容。
  - 11、12：显示提示，`SetErrorLevel 3`。
  - 退出码约定：`2` = 被钩子（或其它错误）中止；`3` = 安装 / 卸载已完成但其后的钩子失败。
- **打包者处理函数**（FR-018）：默认判定之后调用 `HOOK_<name>_HANDLER`；处理函数可读取 `$DuiHookStatus`、`$DuiHookExit`、
  `$DuiHookOutput`、`ReadINIStr $DuiHookResult ...`，并把 `$DuiHookDecision` 改为 `continue` / `abort` / `ask` 覆盖默认决定。

## R7. 页面钩子期间的界面

- **Decision**: `DuiInstaller.dll` 新增 `SetBusy <1|0>`：当前页可交互控件暂不可用、关闭请求延后、显示“后台工作中”光标
  （`IDC_APPSTARTING`）；窗口仍可拖动、最小化（FR-022）。HookRunner 在界面线程上等待时持续处理消息，所以绘制、拖动、动画都正常。
- **Decision**: 新增 `HookDialog <mode> <message>`：`info` → “确定(O)”；`ask` → “重试(R)”“跳过(S)”“退出(X)”。对话框层从 2 个按钮扩展到 3 个。
- **Decision**: 区段内的钩子沿用进度页：执行前 `${DuiStage}` / `${DuiUnStage}` 显示 `HOOK_<name>_STAGE` 文字（FR-021）。

## R8. 卸载可用的安装信息

- **Decision**: 安装在钩子点 4 之后、5 之前把安装记录写到 `$INSTDIR\dui-hooks-state.ini`（UTF-16LE），钩子点 5、6 之后再更新
  （完成页选择、保留值）；该文件记入 `dui-install.log`，卸载时最后删除。卸载程序在 `un.onInit` 把它复制到 `$PLUGINSDIR\hooks\`，
  之后所有卸载钩子的上下文都从这份副本取值（钩子点 9 之后安装目录已被清空）。
- **Alternatives considered**: 写进卸载注册表项（钩子点 10 之后就不存在，且会让“应用和功能”的注册表项变杂）。

## R9. 辅助文件与工作目录

- **Decision**: `HOOK_FILES_DIR` 定义时，安装程序在 `.onInit`、卸载程序在 `un.onInit` 把该目录释放到 `$PLUGINSDIR\hooks\bin`
  （`$DuiHookDir`）；`$PLUGINSDIR` 在进程结束时自动删除。工作目录：`$INSTDIR` 存在时用它，否则用 `$PLUGINSDIR\hooks`（FR-019）。

## R10. 钩子日志

- **Decision**: 钩子日志写到 `%TEMP%\<产品名>-setup-hooks.log` / `%TEMP%\<产品名>-uninstall-hooks.log`（UTF-16LE，追加，每次运行有分隔头），
  路径也放进上下文（`log`）。
- **Rationale**: `dui-install.log` 是回滚与卸载依赖的文件清单（`F|`、`D|` 行），只在安装区段内打开，钩子点 1、5、6 时不可写；
  卸载结束后安装目录被删除，日志需要留在安装目录之外才能用于排查（US5）。spec 的 Assumptions 已同步更新。

## R11. 测试策略

- **单元（doctest）**：HookRunner 的纯逻辑——输出解码、结果文件转码、环境变量名生成、上下文键校验。
- **契约（Pester + 最小 .nsi）**：`HookRunner::Run` 的返回值 / 超时结束整棵进程树 / 1 MB 输出 / 中文与 `&%` 路径 / UTF-8 结果文件；
  `DuiInstaller::SetBusy`、`HookDialog`、新回调。
- **冒烟（Pester，测试钩子配置 `installer/hooks/test-hooks.nsh`）**：12 个点按顺序各一次（界面与静默）、上下文值正确、
  钩子点 3 中止触发回滚、钩子点 8 中止不删除任何内容、卸载钩子拿到安装时记录与保留值、页面钩子 10 秒期间窗口响应
  （`SendMessageTimeout(WM_NULL)` < 100 ms）、未配置钩子时与现有测试结果一致。
- **示例（docs）**：主程序命令（`abcd.exe --hook`，demo 程序新增一个读上下文、写结果的命令行模式）、系统程序（`reg.exe`）、批处理各一个。
