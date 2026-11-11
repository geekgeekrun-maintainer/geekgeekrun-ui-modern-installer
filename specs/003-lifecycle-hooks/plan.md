# Implementation Plan: 安装 / 卸载生命周期钩子

**Branch**: `003-lifecycle-hooks` | **Date**: 2026-11-11 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/003-lifecycle-hooks/spec.md`

## Summary

在安装与卸载流程的 12 个固定时刻执行打包者配置的命令，把安装信息交给命令，并按命令留下的返回值、stdout 与结构化结果决定继续、
提示、中止（必要时回滚）或交给打包者自己的处理函数。

技术路线（详见 [research.md](research.md)）：

- **NSIS 脚本是唯一的决策者**：新增 `installer/include/DuiHooks.nsh`，提供 `${DuiHook} <name>` 宏；它写上下文文件、调用运行器、
  读取结果、按配置的失败策略处理、写钩子日志，并调用打包者的处理函数。钩子配置是构建期的 `!define`（`installer/hooks.nsh`），
  未配置的钩子点在编译期就被排除。
- **新增无界面插件 `HookRunner.dll`**：只负责启动进程（隐藏窗口、Job 对象结束整棵进程树、超时、stdout / stderr 分开收集、编码转换、
  把上下文设为环境变量、结果文件转码），在界面线程上等待时持续处理窗口消息，保证窗口不“未响应”。静默模式也可以加载它。
- **`DuiInstaller.dll` 契约 1.1.0 → 1.2.0（只新增）**：`SetBusy`、`HookDialog`，以及 `finish_shown` / `un_done_shown` 两个回调名。
- **卸载可用的安装记录**：安装时写 `$INSTDIR\dui-hooks-state.ini`，卸载程序启动时复制到临时目录供全部卸载钩子使用。

## Technical Context

**Language/Version**: NSIS 3.13（Unicode）；C++17（MSVC 14.44，Win32/x86，`/MT`）；CMake 3.31；PowerShell 7（构建 / 测试脚本）

**Primary Dependencies**: 现有 `DuiInstaller.dll`（DuiLib_Ultimate @ `6c06c41` + 补丁 0001–0003）；新 `HookRunner.dll` 只依赖 Win32
（kernel32 / user32）与 `third_party/nsis-pluginapi`；doctest、Pester 5+

**Storage**: 文件——`$PLUGINSDIR\hooks\context.ini` / `result.ini`（每次执行）、`$INSTDIR\dui-hooks-state.ini`（安装记录）、
`%TEMP%\<产品>-setup-hooks.log` / `-uninstall-hooks.log`（钩子日志）；全部 UTF-16LE

**Testing**: doctest（HookRunner 纯逻辑）；Pester 契约测试（最小 .nsi 驱动 `HookRunner::Run`、`DuiInstaller::SetBusy/HookDialog`、新回调）；
Pester 冒烟（测试钩子配置跑完整安装 / 卸载，界面与静默各一遍）

**Target Platform**: Windows 10 1809+ / Windows 11 x64（安装器为 x86 进程）

**Project Type**: 桌面安装器（NSIS 脚本 + 原生 C++ 插件），新增一个原生 C++ 插件

**Performance Goals**: 未配置钩子时安装 / 卸载耗时变化 < 5%（SC-008）；任一钩子运行期间窗口对消息的响应 < 100 ms（SC-002）；
1 MB 输出不产生 > 1 s 的额外停顿（SC-006）；超时后 2 s 内结束整棵进程树（SC-005）

**Constraints**: 单个 exe、无运行库依赖；未配置钩子时安装包体积增量 ≤ 50 KB（实际为 0：不打包 HookRunner）；静默模式不加载 `DuiInstaller.dll`；
钩子命令以安装器权限运行；NSIS 字符串 1024 字符上限

**Scale/Scope**: 12 个钩子点；1 个新 NSIS 头文件 + 1 个配置头文件；1 个新插件（1 个导出）；`DuiInstaller` 新增 2 个导出 + 2 个回调名；
1 个对话框扩展到 3 个按钮；示例 3 个；新增测试约 25 项

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 何时执行、执行什么、失败如何处理、回滚，全部在 `DuiHooks.nsh` / `installer.nsi`；`DuiInstaller.dll` 只增加“忙碌状态、对话框、页面已显示的通知”，不执行命令、不写文件 / 注册表。静默模式仍不加载 `DuiInstaller.dll`（`${DuiHook}` 内的界面调用都包在 `${IfNot} ${Silent}`） | ✅ |
| I. （运行器） | 启动进程放在独立的无界面插件 `HookRunner.dll`，不放进 UI 插件；它只执行脚本给的命令行，不做任何决策 | ✅（见 Complexity Tracking） |
| II. 稳定的插件契约 | `DuiInstaller` 只新增导出与回调名 → MINOR 1.2.0，同步 `docs/plugin-contract.md`；`HookRunner` 契约 1.0.0 写入 `docs/hookrunner-contract.md`；区段内钩子在 NSIS 工作线程；页面钩子在界面线程上等待时由 HookRunner 处理消息，窗口不阻塞 | ✅ |
| III. 零运行时依赖与体积 | HookRunner `/MT`、只用系统 DLL；仅在配置了钩子时被打包（未配置时增量 0）；配置钩子时的增量由 `size-report.ps1` 输出，预计 < 120 KB，仍在 3 MB 预算内 | ✅ |
| IV. 现代化与可访问 | 新对话框按钮带快捷键（O / R / S / X）、读屏名称；忙碌状态有光标反馈；新增文案 zh-CN + en-US；不新增动画 | ✅ |
| V. 可重复构建与自动化验证 | `scripts/build.ps1 -Hooks <file>` 一条命令；新增契约测试与冒烟测试（含“静默安装 → 校验 → 静默卸载 → 无残留”）；对话框变更附 DPI 截图 | ✅ |
| VI. HiDPI | 只改动对话框层（3 按钮布局，按 96 DPI 书写）；忙碌光标为系统光标；截图覆盖 100% / 150% / 200% / 250% | ✅ |
| VII. 简单优先 | 不引入第三方插件；没有用 nsExec 的理由见 research R2 与 Complexity Tracking；配置用 `!define` 而非新格式 | ✅（有说明） |

**Gate 结论**: 通过（Phase 1 设计后复核：仍通过，见文末）。

## Project Structure

### Documentation (this feature)

```text
specs/003-lifecycle-hooks/
├── plan.md              # 本文件
├── research.md          # Phase 0
├── data-model.md        # Phase 1
├── quickstart.md        # Phase 1
├── contracts/
│   ├── hook-config.md           # 打包者配置约定（!define 名称、默认值、静默行为）
│   ├── hook-io.md               # 上下文 / 结果 / 环境变量 / 退出码约定（钩子命令的“接口”）
│   ├── hookrunner-contract.md   # HookRunner.dll 导出函数（1.0.0）
│   └── plugin-contract-delta.md # DuiInstaller.dll 1.1.0 → 1.2.0
├── checklists/requirements.md
└── tasks.md             # /speckit-tasks 生成
```

### Source Code (在现有结构上的增量)

```text
installer/
├── installer.nsi                 # 12 个钩子点调用 ${DuiHook}；静默时的补位；安装记录读写；HOOK_FILES_DIR 释放
├── hooks.nsh                     # 打包者配置（默认为空，只有注释示例）
├── hooks/
│   ├── test-hooks.nsh            # 测试用配置：12 个点都配置 tests/hooks/record-hook.ps1 之类的命令
│   └── examples/                 # 示例：主程序命令、reg.exe、批处理（docs 引用）
├── include/DuiHooks.nsh          # ${DuiHook} 宏、上下文 / 结果读写、策略处理、日志
└── lang/{English,SimpChinese}.nsh # hook.stage.default、hook.err.* 等 LangString

hookrunner/                        # 新插件 HookRunner.dll
├── CMakeLists.txt
├── HookRunner.def
└── src/
    ├── exports.cpp               # Run
    ├── Process.{h,cpp}           # CreateProcess + Job + 管道读线程 + 超时 + 消息处理等待
    └── core/                     # 纯逻辑（可单测）
        ├── TextDecode.{h,cpp}    # UTF-16 BOM / UTF-8 / OEM 代码页判定与转换
        ├── IniNormalize.{h,cpp}  # 结果文件统一转 UTF-16LE
        └── ContextEnv.{h,cpp}    # [context] → DUI_HOOK_* 环境块

ui/src/
├── plugin/exports.cpp, App.{h,cpp}   # SetBusy、HookDialog；ShowFinish / ShowUninstallDone 中触发 finish_shown / un_done_shown
├── app/InstallerWindow.{h,cpp}       # busy 状态（禁用页面交互、关闭延后、IDC_APPSTARTING）；对话框 3 按钮
└── skin/dialogs.xml, lang/{1033,2052}.xml

demo-app/main.cpp                  # 新增 `--hook <context.ini> <result.ini>` 演示模式（读上下文、写结果）
CMakeLists.txt                     # add_subdirectory(hookrunner)
scripts/build.ps1                  # -Hooks <file>；把 HookRunner.dll 放进 makensis 插件目录
tests/
├── unit/test_hookrunner_*.cpp
├── contract/hookrunner.nsi, hook-ui.nsi, Contract.Tests.ps1（新增用例）
├── hooks/record-hook.ps1, slow-hook.cmd …   # 测试钩子命令
└── smoke/Hooks.Tests.ps1
docs/hooks.md                      # 面向打包者的说明（FR-026）
docs/plugin-contract.md            # 同步到 1.2.0
docs/hookrunner-contract.md
```

**Structure Decision**: 沿用“NSIS 脚本 + 原生插件”结构；运行器作为与 `ui/` 并列的独立 CMake 目标 `hookrunner/`，
因为它必须能在静默模式下加载，而 `DuiInstaller.dll` 不能。

## Phase 1 设计要点

- **数据**：上下文键、结果键、安装记录、钩子执行记录见 [data-model.md](data-model.md)。
- **契约**：打包者配置 [contracts/hook-config.md](contracts/hook-config.md)；命令接口 [contracts/hook-io.md](contracts/hook-io.md)；
  运行器 [contracts/hookrunner-contract.md](contracts/hookrunner-contract.md)；UI 插件增量 [contracts/plugin-contract-delta.md](contracts/plugin-contract-delta.md)。
- **端到端验证**：[quickstart.md](quickstart.md)。

## Constitution Check（Phase 1 设计后复核）

- I：`${DuiHook}` 宏内的界面调用全部在 `${IfNot} ${Silent}` 之内；契约测试“静默安装不释放 `DuiInstaller.dll`”沿用并扩展到配置了钩子的安装包。✅
- II：两个新导出、两个新回调名均为新增；`HookRunner::Run` 是新插件的 1.0.0。✅
- III：未配置钩子的构建中 `HookRunner.dll` 不在安装包内（冒烟测试检查 `$PLUGINSDIR` 文件列表）。✅
- 其余不变。✅

## Complexity Tracking

| 偏离 | 理由 | 更简单方案为何不可行 |
|------|------|----------------------|
| 新增插件 `HookRunner.dll`，而不用 NSIS 自带的 nsExec（原则 VII） | 页面钩子在界面线程上，必须边等边处理消息才能满足原则 II / FR-021；超时要结束整棵进程树（SC-005）；stdout / stderr 分开与编码转换（FR-012 / FR-014） | nsExec 不处理调用线程的消息、超时只结束直接子进程、只有合并输出；ExecDos 是第三方且同样不处理消息 |
| 运行器与 UI 插件分开（多一个 DLL） | 静默模式也要执行钩子，而原则 I 要求静默不加载 UI 插件 | 放进 `DuiInstaller.dll` 会让静默安装加载 UI 插件 |
| 上下文同时以文件和环境变量提供 | 文件满足 FR-010；环境变量让批处理无需解析 INI 即可使用 | 只给文件时批处理读取 UTF-16 INI 很麻烦，示例与打包者体验变差 |
