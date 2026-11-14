# Tasks: 安装、重装、卸载前的运行中产品检查

**Input**: Design documents from `/specs/007-running-app-check/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: 包含。宪法原则 V 要求每个 feature 附带可自动执行的冒烟与契约测试，spec 的 SC-001…SC-004 要求逐条断言。

**Organization**: 按 spec 的 3 个用户故事分组；本文件为回填——任务均在 commit `45d90f7` 中完成，未完成项单独标出。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、无未完成依赖）
- **[Story]**: 所属用户故事（US1…US3）
- 所有路径相对仓库根

## Path Conventions

单一 NSIS + C++ 插件项目：`installer/`（脚本）、`ui/`（插件与皮肤）、`scripts/`（构建）、`tests/`、`docs/`。

---

## Phase 1: Setup（共享素材）

**Purpose**: 文案、第 4 个按钮槽、构建参数。都是纯增量，不改动现有行为。

- [X] T001 [P] 在 `ui/skin/lang/2052.xml` 追加 `product.running.title` / `body` / `un.body` / `waiting` 与 `running.btn.cancel` / `kill` / `quit` / `retry`
- [X] T002 [P] 在 `ui/skin/lang/1033.xml` 追加同八个键（英文）
- [X] T003 [P] 在 `ui/skin/dialogs.xml` 的按钮行末尾增加 `dlg_btn_3`（默认隐藏，由 `LayoutDialog` 按按钮数显示）
- [X] T004 [P] `scripts/build.ps1`：为 `demo` payload 定义 `--installer-request-quit` 并传 `/DPRODUCT_QUIT_ARGS=...`；其他 payload 不定义

**Checkpoint**: 文案与皮肤就绪，插件可以开始扩展对话框。

---

## Phase 2: Foundational（阻塞所有故事）

**Purpose**: 探测、对话框机制、插件导出与脚本宏。**这一阶段完成前任何用户故事都无法独立验证。**

- [X] T005 [P] `ui/src/plugin/App.cpp`：实现 `IsImageRunning`（`CreateToolhelp32Snapshot` + `Process32FirstW` / `NextW`，`_wcsicmp` 匹配映像名，`ProcessIdToSessionId` 限定当前会话）
- [X] T006 [P] `ui/src/plugin/exports.cpp` + `ui/src/plugin/DuiInstaller.def`：新增 `IsProductRunning <exeName>` → `running` / `gone`；`App::kVersion` 置 `2.3.0`
- [X] T007 `ui/src/app/InstallerWindow.{h,cpp}`：`DialogSpec` 增加 `poll`、`onButton` 与 `DialogClosedByPoll = -3`；`ShowDialog` 启动 / 停止 `kDialogPollTimer`（`SetTimer` 1 s，`WM_TIMER` 在 `HandleCustomMessage` 中处理）；`ActivateDialogButton` 在 `onButton` 返回 `false` 时保持对话框
- [X] T008 `ui/src/app/InstallerWindow.cpp`：`kDialogButtons = 4`，`LayoutDialog` 对 4 按钮卡片用 520 px；新增 `SetDialogBody`（动作发起后替换正文）
- [X] T009 `ui/src/plugin/App.cpp` + `exports.cpp`：`App::ShowRunningApp` 组装 4 按钮对话框（默认重试、取消为 cancelIndex、`poll = !IsImageRunning`），`onButton` 调回调并返回 `false`；导出 `ShowRunningApp`，静默时立即返回 `cancel`
- [X] T010 `ui/src/plugin/App.{h,cpp}`：`RegisterCallback` 识别 `running_quit` / `running_kill` 并存地址
- [X] T011 `installer/include/RunningApp.nsh`：实现 `DuiRunningAppDetect`、`DuiRunningAppStopSilent`、`DuiRunningAppEnsureSilent`、`DuiRunningAppPrompt`（含 `Sleep 500` 后重探测）

**Checkpoint**: 插件与宏可用；`installer.nsi` 尚未插入检查点。

---

## Phase 3: User Story 1 - 产品运行中执行安装或重装，先请用户关闭它 (Priority: P1) 🎯 MVP

**Goal**: 交互安装 / 重装时弹出运行中对话框；关闭产品、关闭程序、终止进程、取消四条路径正确。

**Independent Test**: 静默安装 → 启动产品 → 交互运行安装器点「开始安装」，逐条验证对话框行为（quickstart 手工走查 2–4）。

- [X] T012 [US1] `installer/installer.nsi`：`!include "include\RunningApp.nsh"`；`WelcomeCreate` 路径校验后插入 `DuiRunningAppPrompt`
- [X] T013 [US1] `installer/installer.nsi`：`Section "Install"` 的非静默分支开头再次 `DuiRunningAppPrompt`（欢迎页停留期间可能被重新启动）
- [X] T014 [US1] `installer/installer.nsi`：`.onGUIInit` 注册 `running_quit` / `running_kill`；实现 `DuiRunningAppQuit`（`PRODUCT_QUIT_ARGS` → `taskkill /IM`）与 `DuiRunningAppKill`（`taskkill /F /IM`）
- [X] T015 [US1] `demo-app/main.cpp`：`--installer-request-quit` 向已运行窗口投递 `WM_CLOSE` 后退出；`WM_CLOSE` 改为 `return DefWindowProcW(...)`（原先忽略关闭，产品无法优雅退出）
- [X] T016 [US1] `tests/smoke/RunningApp.Tests.ps1`：安装器三条用例（重试 / 取消、关闭程序、终止进程），UIA 驱动真实窗口

**Checkpoint**: MVP 可用——运行中安装被拦下，用户能选择三种处理方式或取消。

---

## Phase 4: User Story 2 - 产品运行中卸载，先请用户关闭它 (Priority: P1)

**Goal**: 卸载确认页与卸载节使用同一组宏与回调，文案为卸载措辞。

**Independent Test**: 安装后启动产品，运行卸载程序点「开始卸载」，点「终止进程」后继续，文件被删除（quickstart 手工走查 5）。

- [X] T017 [US2] `installer/installer.nsi`：`un.ConfirmCreate` 收到 `start` 之后与 `Section "Uninstall"` 非静默分支开头插入 `DuiRunningAppPrompt`
- [X] T018 [US2] `installer/installer.nsi`：`un.onGUIInit` 注册回调；实现 `un.DuiRunningAppQuit` / `un.DuiRunningAppKill`
- [X] T019 [US2] `tests/smoke/RunningApp.Tests.ps1`：卸载用例（终止进程 → 下一步 → 关闭，`abcd.exe` 被删除）

**Checkpoint**: 安装与卸载行为一致。

---

## Phase 5: User Story 3 - 静默运行不打扰用户，失败时明确失败 (Priority: P1)

**Goal**: `/S` 下先优雅退出、再 `taskkill`、再 `/F`；仍不能停止则退出码 6，且未写任何文件。

**Independent Test**: 静默安装 → 启动产品 → 静默重装；用 `--ignore-installer-request-quit` 覆盖 `/F` 兜底；断言退出码 6。

- [X] T020 [US3] `installer/installer.nsi`：`.onInit` 静默分支在 `DuiPreflight` 之后调用 `DuiRunningAppEnsureSilent`；`un.onInit` 同理
- [X] T021 [US3] `installer/include/RunningApp.nsh`：`DuiRunningAppEnsureSilent` 在仍运行时 `SetErrorLevel 6` + `Quit`（检查点位于任何写入之前）
- [X] T022 [US3] `demo-app/main.cpp`：测试专用 `--ignore-installer-request-quit` 让窗口拒绝 `WM_CLOSE`
- [X] T023 [US3] `tests/smoke/RunningApp.Tests.ps1`：静默三条用例（重装、`/F` 兜底、静默卸载）

**Checkpoint**: 三条用户故事全部可独立验证。

---

## Phase 6: Polish & Cross-Cutting

**Purpose**: 契约文档、回归与门禁项。

- [X] T024 [P] `tests/contract/running.nsi` + `tests/contract/Contract.Tests.ps1`：覆盖 `IsProductRunning`（运行 / 未运行）、`ShowRunningApp` 在静默下的 `cancel`、`GetVersion == 2.3.0`
- [X] T025 [P] `docs/plugin-contract.md`：v2.3.0 小节、回调表、退出码 6、皮肤与语言键
- [X] T026 回归：重跑两按钮对话框用例 `Rollback.Tests.ps1` 的 `*retry fails again*`，确认第 4 个按钮槽不影响既有对话框
- [X] T027 回填：`CLAUDE.md` 的 SPECKIT 指针改指 `specs/007-running-app-check/plan.md`；`.specify/feature.json` 指向 007
- [ ] T028 [P] DPI 矩阵截图（100/150/200/250 与跨显示器拖动）——功能实现时未做，回填时列为待办
- [ ] T029 [P] 英文界面（`/LANG=1033`）下人工确认运行中对话框文案

---

## Dependencies & Execution Order

```text
Phase 1 (T001–T004)
   ↓
Phase 2 (T005–T011)
   ├─→ US1 (T012–T016)  ─┐
   ├─→ US2 (T017–T019)  ─┼─→ Phase 6 (T024–T029)
   └─→ US3 (T020–T023)  ─┘
```

- **不变量**：T005（探测）必须先于 T009（对话框轮询）与 T011（宏）；T007–T008（对话框机制）必须先于 T009。
- US1、US2、US3 之间无代码依赖，但共用 `RunningApp.Tests.ps1`，**必须串行执行**（套件共用 HKCU 卸载项与 `%TEMP%` 路径）。
- T026 必须在 T008 之后（第 4 按钮槽改变了对话框布局）。

### Parallel Opportunities

- T001–T004 可并行（语言文件、皮肤、构建脚本互不相干）。
- T005 与 T006 可并行；T007 与 T008 同文件，串行。
- T024 与 T025 可并行（测试与文档）。

## Implementation Strategy

**MVP**: Phase 1 → Phase 2 → US1，即「运行中的安装被拦下并能处理」。

**增量**: US2 复用 US1 的宏与对话框（只加卸载侧插入点与回调），US3 复用探测（只加静默停止序列）。
按 spec 三条故事均为 P1，交付时三条一起验收。

## 完成情况

- 已实现并提交：commit `45d90f7`（17 files, +630/−23）。
- 自动化：契约 13/13；`RunningApp.Tests.ps1` 7/7（连续两轮）；Rollback 回归 1/1。
- 未完成：T028（DPI 截图）、T029（英文文案人工确认）。
