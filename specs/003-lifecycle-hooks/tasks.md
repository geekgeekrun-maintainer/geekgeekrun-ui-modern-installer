---

description: "Task list for 003-lifecycle-hooks"
---

# Tasks: 安装 / 卸载生命周期钩子

**Input**: Design documents from `specs/003-lifecycle-hooks/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: 包含。Constitution V 要求每个 feature 附带冒烟测试与插件契约测试，spec 的 SC-001–SC-008 也只能靠自动化验证。
每个用户故事内先写测试（应先失败），再实现。

**Organization**: 按用户故事分组；US1、US2 为 P1（MVP），US3、US4 为 P2，US5 为 P3。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、不依赖未完成的任务）
- **[Story]**: 所属用户故事（US1–US5）

## Path Conventions

- NSIS：`installer/`；新插件：`hookrunner/`；UI 插件：`ui/src/`、`ui/skin/`；测试：`tests/`；脚本：`scripts/`；文档：`docs/`

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: 新插件工程、构建开关与配置入口

- [X] T001 新建 `hookrunner/CMakeLists.txt`（目标 `HookRunner`，SHARED，Win32，`/MT`，Unicode，链接 kernel32 / user32，包含 `third_party/nsis-pluginapi`）与 `hookrunner/HookRunner.def`（导出 `Run`、`GetVersion=HrGetVersion`），并在根 `CMakeLists.txt` 中 `add_subdirectory(hookrunner)`
- [X] T002 在 `scripts/build.ps1` 中新增 `-Hooks <path>` 参数：存在时把 `/DHOOKS_FILE=<绝对路径>` 传给 makensis、把 `build/.../HookRunner.dll` 复制到 makensis 插件目录（与 `DuiInstaller.dll` 同一方式），输出文件名追加 `-withhooks`（与现有 `-TestHooks` 产生的 `-hooks` 后缀区分），并在 `scripts/Toolchain.psm1` 中登记新 DLL 路径
- [X] T003 [P] 新建 `installer/hooks.nsh`：只含注释的配置模板（12 个钩子点名称、每个配置项示例与默认值，见 contracts/hook-config.md）
- [X] T004 [P] 在 `installer/lang/SimpChinese.nsh`、`installer/lang/English.nsh` 中新增 LangString：`hook.stage.default`（“正在执行安装任务” / “Running setup tasks”）、`un.hook.stage.default`、`hook.err.generic`（未提供 message 时的通用失败提示）、`hook.err.timeout`、`hook.err.start`
- [X] T005 [P] 在 `ui/skin/lang/2052.xml`、`ui/skin/lang/1033.xml` 中新增 `hook.dlg.title`、`hook.dlg.title_ask`、`hook.btn.ok`（确定(&O) / &OK）、`hook.btn.retry`（重试(&R)）、`hook.btn.skip`（跳过(&S) / &Skip）、`hook.btn.exit`（退出(&X) / E&xit）

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: 运行器、`${DuiHook}` 宏骨架、UI 插件的对话框与忙碌状态、测试用钩子——所有用户故事都依赖

**⚠️ CRITICAL**: 本阶段完成前不开始任何用户故事

### HookRunner 纯逻辑（先测试）

- [X] T006 [P] 单元测试 `tests/unit/test_hookrunner_decode.cpp`：UTF-16LE BOM、UTF-8 BOM、无 BOM 合法 UTF-8（中文）、非法 UTF-8 回落 OEM 代码页（用 936 编码的“中文”字节）、截断到 1000 字符不切断代理对、空输入
- [X] T007 [P] 单元测试 `tests/unit/test_hookrunner_ini.cpp`：结果文件 UTF-8（有 / 无 BOM）、UTF-16LE、ANSI 统一转为 UTF-16LE + BOM 后内容不变；`[context]` 生成 `DUI_HOOK_<KEY>` 环境块（键名大写、`-` 与空格转 `_`、值含 `=`、`%`、`&`、中文原样）、与父进程环境合并且不重复
- [X] T008 [P] 实现 `hookrunner/src/core/TextDecode.{h,cpp}`（使 T006 通过）
- [X] T009 [P] 实现 `hookrunner/src/core/IniNormalize.{h,cpp}` 与 `hookrunner/src/core/ContextEnv.{h,cpp}`（使 T007 通过），并把 `hookrunner/src/core/*.cpp` 加入 `tests/unit/CMakeLists.txt`

### HookRunner 进程执行

- [X] T010 实现 `hookrunner/src/Process.{h,cpp}`：`CREATE_SUSPENDED | CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT`、`SW_HIDE`、加入 `KILL_ON_JOB_CLOSE` Job 后恢复；stdout / stderr 两个管道各一个读线程，各保留 64 KB、超出继续读取丢弃；超时后 `TerminateJobObject`；调用线程拥有可见窗口时用 `MsgWaitForMultipleObjectsEx` + `PeekMessage/TranslateMessage/DispatchMessage` 等待，否则 `WaitForMultipleObjects`（contracts/hookrunner-contract.md）
- [X] T011 实现 `hookrunner/src/exports.cpp`：`Run`（按契约出栈 6 个参数；执行前删除结果文件；设置 `DUI_HOOK_CONTEXT`、`DUI_HOOK_RESULT` 与上下文环境变量；退出后转码结果文件；把命令行、耗时、stdout、stderr 追加写入日志文件（UTF-16LE）；按契约顺序压入 状态 / 返回值 / stdout 开头）与 `GetVersion`（`1.0.0`）
- [X] T012 [P] 测试命令 `tests/hooks/`：`echo-env.cmd`（把 `%DUI_HOOK_INSTALL_DIR%` 等写入结果文件）、`spawn-tree.cmd`（启动一个长时间运行的子进程后自身也睡眠）、`big-output.ps1`（输出 1 MB 文本到 stdout、64 KB 到 stderr）、`utf8-result.ps1`（写 UTF-8 无 BOM 的中文结果文件）、`exit-code.cmd <n>`
- [X] T013 契约测试 `tests/contract/hookrunner.nsi` + `tests/contract/Contract.Tests.ps1` 新增 `Describe 'HookRunner'`：返回值透传；超时 3 秒时 5 秒内返回 `timeout` 且 `spawn-tree.cmd` 的子进程不再存在；1 MB 输出不卡且日志中 stdout ≤ 64 KB；工作目录与参数含中文 / 空格 / `&` / `%`；不存在的程序返回 `error:2`；UTF-8 结果文件可被 `ReadINIStr` 读出中文；安装器自身环境变量未被修改；子进程的完整性级别与安装器进程相同（FR-020）
- [X] T014 Spike（research R2）：`tests/contract/spike-page-wait.nsi` 在页面回调中分别用 `nsExec::Exec` 与 `HookRunner::Run` 运行 30 秒命令，用 `SendMessageTimeout(WM_NULL, 100 ms)` 采样窗口响应并记录是否被判“未响应”；同时验证从带 Job 的父进程（`Start-Process` 于 Windows Terminal）启动时 Job 仍可分配；结论写回 `specs/003-lifecycle-hooks/research.md` R2

### DuiInstaller 1.2.0：对话框与忙碌状态

- [X] T015 在 `ui/src/app/InstallerWindow.cpp` / `ui/skin/dialogs.xml` 中把对话框按钮槽位从 2 扩展到 3（`dlg_btn_0..2`，默认按钮为主样式，其余描边样式，右对齐、间距 12），并保持现有 1 / 2 按钮对话框外观不变
- [X] T016 在 `ui/src/app/InstallerWindow.{h,cpp}` 中实现忙碌状态：`SetBusy(bool)` 记录并禁用当前页面可交互控件、关闭 / Esc / Alt+F4 请求延后到 `SetBusy(false)` 时处理一次、窗口内光标为 `IDC_APPSTARTING`、拖动与最小化不受影响
- [X] T017 在 `ui/src/plugin/App.{h,cpp}` 与 `ui/src/plugin/exports.cpp` 中新增导出 `SetBusy`（任意线程，转到界面线程）与 `HookDialog <mode> <message>`（`info` → `ok`；`ask` → `retry|skip|exit`；Esc / 对话框关闭按钮的映射见 contracts/plugin-contract-delta.md）；`App::kVersion` 改为 `1.2.0`
- [X] T018 契约测试 `tests/contract/hook-ui.nsi` + `Contract.Tests.ps1`：`GetVersion` = `1.2.0`；`HookDialog ask` 三个按钮经 UIA 点击分别返回 `retry/skip/exit`，Esc 返回 `exit`；`HookDialog info` 返回 `ok`；`SetBusy 1` 期间首页“开始安装(I)”不可用、关闭请求在 `SetBusy 0` 后才触发

### `${DuiHook}` 宏骨架

- [X] T019 新建 `installer/include/DuiHooks.nsh`：变量 `$DuiHookCtx $DuiHookResult $DuiHookDir $DuiHookLog $DuiHookStatus $DuiHookExit $DuiHookOutput $DuiHookDecision`；钩子点表（名称 → 序号、`install/uninstall`、`page/section`、默认超时与策略）；编译期校验（`ONFAIL` 取值、卸载 `HANDLER` 必须 `un.` 前缀、只有其它项无 `CMD` 时 `!warning`）；所有调用包在 `!ifdef HOOK_<name>_CMD` 中，未配置时不生成任何代码
- [X] T020 在 `installer/include/DuiHooks.nsh` 中实现上下文写入：先写 UTF-16LE BOM 再 `WriteINIStr` 生成 `$PLUGINSDIR\hooks\context.ini` 的 `[context]` 段（data-model §3 中与本钩子点相关的基础键：hook、hook_index、flow、silent、program、cmdline、install_dir、install_mode、language、product_name/version、agreed、work_dir、hook_dir、result_file、log；未确定的写 `unknown`）
- [X] T021 在 `installer/include/DuiHooks.nsh` 中实现执行与默认判定：确定工作目录（`$INSTDIR` 存在则用之，否则 `$PLUGINSDIR\hooks`）、调用 `HookRunner::Run`、按 `_OK` 列表与结果文件 `action` 判定成功 / 失败、按 `ONFAIL`（静默时 `ask`→`abort`）得出 `$DuiHookDecision`，结果文件 `action=abort` 时不论策略一律为 `abort`；界面模式下 `ask` 调用 `DuiInstaller::HookDialog ask`（`retry` 重新执行、`skip` 继续、`exit` 中止）；所有 `DuiInstaller::*` 调用都在 `${IfNot} ${Silent}` 内
- [X] T022 在 `installer/installer.nsi` 中包含 `DuiHooks.nsh` 与 `!ifdef HOOKS_FILE` 时的 `!include "${HOOKS_FILE}"`；`.onInit` / `un.onInit` 中创建 `$PLUGINSDIR\hooks`、初始化钩子日志路径（`$TEMP\${PRODUCT_NAME}-setup-hooks.log` / `-uninstall-hooks.log`）并写本次运行的分隔头；`HOOK_FILES_DIR` 定义时释放到 `$PLUGINSDIR\hooks\bin`（安装程序与卸载程序各自携带）
- [X] T023 [P] 测试钩子 `tests/hooks/record-hook.ps1`：把收到的上下文（文件与环境变量各一份）追加写入 `%TEMP%\abcd-hooks-record.txt`；支持 `ABCD_HOOK_FAIL=<name>`（返回 1）、`ABCD_HOOK_EXIT=<name>:<n>`、`ABCD_HOOK_SLEEP=<name>:<秒>`、`ABCD_HOOK_RESULT=<name>:<key>=<value>;...`（写结果文件）、`ABCD_HOOK_ABORT=<name>:<message>`（写 `action=abort` 与 `message`）
- [X] T024 [P] 测试配置 `installer/hooks/test-hooks.nsh`：12 个钩子点都配置 `"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$DuiHookDir\record-hook.ps1" <name>`，`HOOK_FILES_DIR` 指向 `tests/hooks`；`after_extract` 的超时设为 5000（供 T026 超时用例），其余用默认值；`after_extract` 的处理函数见 T048；`scripts/build.ps1 -TestHooks` 时可用 `-Hooks installer/hooks/test-hooks.nsh`；`tests/smoke/helpers/Smoke.psm1` 新增 `Get-TestInstaller -Hooks`（返回 `dist/setup-user-hooks-withhooks.exe`）、`Read-HookRecord`、`Clear-HookRecord`

**Checkpoint**: 运行器可用、宏可在任一位置调用、UI 插件 1.2.0 就绪——可以开始用户故事

---

## Phase 3: User Story 1 - 在安装过程的关键时刻执行命令并据结果决定是否继续 (Priority: P1) 🎯 MVP

**Goal**: 钩子点 2、3、4 在安装进度页上执行，失败按策略中止并回滚

**Independent Test**: 用测试配置安装，分别让 2 / 3 / 4 成功、返回非零、超时，检查顺序、阶段文字、回滚与退出码（quickstart §2–§3）

### Tests for User Story 1 ⚠️

- [X] T025 [P] [US1] 冒烟测试 `tests/smoke/Hooks.Tests.ps1` `Describe 'Install section hooks'`：界面安装后记录中依次出现 `before_extract`、`after_extract`、`after_registry` 各一次；`after_extract` 时安装目录已有 `abcd.exe` 而卸载注册表项尚不存在、`after_registry` 时注册表项已存在
- [X] T026 [P] [US1] 冒烟测试（同文件）：`ABCD_HOOK_FAIL` 分别为 2、3、4 时进程退出码为 2、安装目录 / 卸载注册表项 / 开始菜单快捷方式均不存在（复用 Rollback 测试的断言）；`ABCD_HOOK_SLEEP=after_extract:60` 且该点超时配置 5 秒时 7 秒内结束、无残留 powershell 子进程；进度页在钩子运行时显示配置的阶段文字；`ABCD_HOOK_SLEEP=after_registry:10` 期间每 500 ms 对窗口 `SendMessageTimeout(WM_NULL)` 均 < 100 ms（SC-002 区段钩子部分）

### Implementation for User Story 1

- [X] T027 [US1] 在 `installer/installer.nsi` 的 `Section "Install"` 中调用 `${DuiHook} before_extract`（`stage.prepare` 之前）、`${DuiHook} after_extract`（payload 之后、`stage.config` 之前）、`${DuiHook} after_registry`（卸载注册表项写完后），执行前用 `${DuiStage}` 显示 `HOOK_<name>_STAGE`
- [X] T028 [US1] 在 `installer/include/DuiHooks.nsh` 中实现区段内钩子的 `abort`：界面模式用 `DuiInstaller::HookDialog info` 显示 `message`（缺省为 `hook.err.*`）后 `Abort`，静默模式直接 `Abort`；确认现有 `.onInstFailed` 回滚覆盖钩子点 2（日志为空）、3、4 的状态，并 `SetErrorLevel 2`
- [X] T029 [US1] 验证未配置钩子时无变化：不带 `-Hooks` 构建的 `setup-user.exe` 与本 feature 之前体积一致、`$PLUGINSDIR` 中没有 `HookRunner.dll`（在 `tests/smoke/Silent.Tests.ps1` 中新增断言），现有全部测试通过

**Checkpoint**: 安装区段钩子完整可用、可独立演示

---

## Phase 4: User Story 2 - 在卸载过程的关键时刻执行命令 (Priority: P1)

**Goal**: 钩子点 8、9、10 在卸载进度页上执行，并拿到安装时记录的信息

**Independent Test**: 安装后运行卸载，检查 8–10 的顺序、上下文中的安装记录、钩子点 8 中止时不删除任何内容（quickstart §2）

### Tests for User Story 2 ⚠️

- [X] T030 [P] [US2] 冒烟测试 `tests/smoke/Hooks.Tests.ps1` `Describe 'Uninstall section hooks'`：记录中依次出现 `un_before_delete`（此时 `abcd.exe` 仍存在）、`un_after_delete`（已不存在、注册表项仍在）、`un_after_registry`（注册表项已删除）；上下文 `install_dir`、`install_mode`、`agreed` 与安装时一致
- [X] T031 [P] [US2] 冒烟测试（同文件）：`ABCD_HOOK_FAIL=un_before_delete` 时卸载退出码 2，产品文件、注册表项、快捷方式都还在；`ABCD_HOOK_FAIL=un_after_delete` 时退出码 2，文件已删除而注册表项仍在；`ABCD_HOOK_FAIL=un_after_registry` 时退出码 2，文件与注册表项均已删除、`un_done_shown` 未执行；卸载完成后 `$INSTDIR\dui-hooks-state.ini` 不存在

### Implementation for User Story 2

- [X] T032 [US2] 在 `installer/include/DuiHooks.nsh` 与 `installer/installer.nsi` 中实现安装记录（data-model §5）的 `[install]` 段（`[kept]` 段由 T046 补充）：钩子点 4 之后写 `$INSTDIR\dui-hooks-state.ini`（UTF-16LE）并在 `dui-install.log` 中记为 `F|dui-hooks-state.ini`；钩子点 5、6 之后更新 `desktop_shortcut`、`finish_action`
- [X] T033 [US2] 在 `un.onInit` 中把 `$INSTDIR\dui-hooks-state.ini` 复制到 `$PLUGINSDIR\hooks\state.ini`；卸载钩子的上下文写入从副本取 `install_dir` 等键（文件缺失时这些键为 `unknown`，并写日志）
- [X] T034 [US2] 在 `Section "Uninstall"` 中调用 `${DuiHook} un_before_delete`（删除之前）、`${DuiHook} un_after_delete`（`un.DuiRemoveLogged` 之后）、`${DuiHook} un_after_registry`（`DeleteRegKey` 之后），执行前用 `${DuiUnStage}` 显示阶段文字；`abort` → `Abort`（`un.onUninstFailed`）、`SetErrorLevel 2`；区段末尾删除 `dui-hooks-state.ini`

**Checkpoint**: US1 + US2 = 安装 / 卸载对称的区段钩子（MVP）

---

## Phase 5: User Story 3 - 页面相关时刻的短命令 (Priority: P2)

**Goal**: 钩子点 1、5、6、7、11、12 在页面上执行（窗口保持响应、忙碌状态），静默时按顺序补位（FR-023）

**Independent Test**: 测试配置下走完界面安装与卸载，12 个点按顺序各一次；钩子点 1 失败留在首页；10 秒页面钩子期间窗口响应（quickstart §2、§4、§5）

### Tests for User Story 3 ⚠️

- [X] T035 [P] [US3] 契约测试 `tests/contract/hook-ui.nsi` 补充：注册 `finish_shown` 后 `ShowFinish` 在完成页可见后调用回调一次、回调结束前 `ShowFinish` 不返回；`un_done_shown` 同理；回调函数内调用 `SetBusy 1`、`HookDialog info`、`SetBusy 0` 后，`ShowFinish` / `ShowUninstallDone` 仍压入正确的返回值（重入，contracts/plugin-contract-delta.md）；未注册时行为不变
- [X] T036 [P] [US3] 冒烟测试 `tests/smoke/Hooks.Tests.ps1` `Describe 'Page hooks'`：界面安装 + 卸载后记录中 12 个钩子名按 1–12 顺序各出现一次；`finish_closed` 的上下文含 `desktop_shortcut`、`finish_action`；`un_before_progress` 起含 `keep_config`
- [X] T037 [P] [US3] 冒烟测试（同文件）：`ABCD_HOOK_ABORT=before_progress:<文字>` 时显示该文字的对话框、确定后仍在首页且安装目录不存在；取消该变量后再次“开始安装”可完成安装，记录中 `before_progress` 出现两次；`ABCD_HOOK_SLEEP=before_progress:10` 期间每 500 ms 对窗口 `SendMessageTimeout(WM_NULL)` 均 < 100 ms、“开始安装(I)”不可用；`ABCD_HOOK_SLEEP=finish_shown:5` 期间点击“完成安装”不立即生效，记录中 `finish_closed` 在 `finish_shown` 之后；卸载侧 `ABCD_HOOK_SLEEP=un_done_shown:5` 期间点击“关闭”不立即生效，`un_done_closed` 在 `un_done_shown` 之后；`ABCD_HOOK_ABORT=un_before_progress:<文字>` 时显示该文字、确定后仍在卸载确认页且产品未被删除，再次“开始卸载”可完成卸载；界面模式下 `ABCD_HOOK_ABORT=finish_closed:<文字>` 与 `ABCD_HOOK_ABORT=un_done_closed:<文字>` 时显示该文字且退出码为 3（页面钩子点默认策略为 ignore，结果文件的 abort 请求仍生效）
- [X] T038 [P] [US3] 冒烟测试（同文件）`Describe 'Silent hooks'`：`/S` 安装 + `/S` 卸载后 12 条记录全部出现、顺序不变、每条 `silent=1`、`agreed=1`、`finish_action=finish`；`ABCD_HOOK_ABORT=before_progress:x` 时静默安装退出码 2 且什么都没写入；`ABCD_HOOK_ABORT=finish_closed:x` 时退出码 3 且产品已安装；`ABCD_HOOK_ABORT=un_done_closed:x` 时静默卸载退出码 3 且产品已卸载；`ABCD_HOOK_FAIL=before_progress`（只返回非零、策略 ignore）时静默安装正常完成；正常静默卸载后安装目录、卸载注册表项、快捷方式、`dui-hooks-state.ini` 均不存在，安装器的 `$PLUGINSDIR` 已清理，只有钩子日志按设计保留在 %TEMP%（Constitution V 无残留）

### Implementation for User Story 3

- [X] T039 [US3] 在 `ui/src/plugin/App.cpp` 中实现回调触发：`ShowFinish` / `ShowUninstallDone` 在完成页首次绘制后 `Defer` 调用已注册的 `finish_shown` / `un_done_shown`（每次显示最多一次，用现有 `nsis::CallFunction` 机制）；在 `ui/src/plugin/NsisBridge.{h,cpp}` 中为回调提供保存 / 恢复插件接口全局状态（栈指针、变量区、`extra`、父窗口）的作用域对象，`CallFunction` 前后使用，保证回调内再次调用本插件后外层返回值正确
- [X] T040 [US3] 在 `installer/include/DuiHooks.nsh` 中实现页面钩子包装：界面模式下执行前 `DuiInstaller::SetBusy 1`、结束后 `SetBusy 0`；`abort` 按 research R6（1、7 返回 “stay”；5、6、11、12 显示提示并 `SetErrorLevel 3`）
- [X] T041 [US3] 在 `installer/installer.nsi` 中接入安装侧页面钩子：`WelcomeCreate` 改为 `${Do}` 循环（`ShowWelcome` → `${DuiHook} before_progress` → 中止时继续循环）；`.onGUIInit` 注册 `finish_shown` 回调（函数内 `${DuiHook} finish_shown`）；`FinishCreate` 在 `ShowFinish` 返回后、创建桌面快捷方式与“立刻启动”之前执行 `${DuiHook} finish_closed`
- [X] T042 [US3] 在 `installer/installer.nsi` 中接入卸载侧页面钩子：`un.ConfirmCreate` 循环（`ShowUninstallConfirm` → `${DuiHook} un_before_progress`）；`un.onGUIInit` 注册 `un_done_shown`；`un.DoneCreate` 在打开网址之前执行 `${DuiHook} un_done_closed`
- [X] T043 [US3] 在 `installer/installer.nsi` 中实现静默补位（FR-023）：静默时 `Section "Install"` 开头先执行 `before_progress` 再 `before_extract`，`.onInstSuccess` 依次执行 `finish_shown`、`finish_closed`；卸载同理（区段开头 `un_before_progress`，`un.onUninstSuccess` 依次 `un_done_shown`、`un_done_closed`）；静默上下文的用户选择取默认值（data-model §3）

**Checkpoint**: 12 个钩子点全部可用（界面与静默）

---

## Phase 6: User Story 4 - 用安装信息驱动命令，并根据命令留下的信息做后续处理 (Priority: P2)

**Goal**: 完整上下文（含前序结果与保留值）、结构化结果、处理函数覆盖决定

**Independent Test**: 用含 `&`、`%`、`^`、中文的安装路径安装与卸载，核对上下文与结果传递（quickstart §2）

### Tests for User Story 4 ⚠️

- [X] T044 [P] [US4] 冒烟测试 `tests/smoke/Hooks.Tests.ps1` `Describe 'Context and results'`：安装路径 `%TEMP%\测试 目录\A&B %PATH%^x\abcd` 时 12 条记录中 `install_dir`（文件与环境变量两份）逐字符一致；`ABCD_HOOK_RESULT=after_extract:keep.license_id=XYZ;note=中文` 后 `after_registry` 上下文 `[kept] license_id=XYZ`、`[results] after_extract.note=中文`，卸载钩子也能读到 `license_id`
- [X] T045 [P] [US4] 冒烟测试（同文件）：`ABCD_HOOK_ABORT=after_registry:自定义提示` 时对话框显示“自定义提示”；`ABCD_HOOK_EXIT=after_extract:3` 配合测试配置中的处理函数（返回值 3 视为继续并设置重启标记）时安装成功；`big-output.ps1` 作为钩子时安装无额外 1 秒以上停顿；“询问”策略（FR-016）：`ABCD_HOOK_FAIL=after_extract` 且 `ABCD_HOOK_DECISION=ask`（由测试处理函数把决定改为 ask）时出现“重试 / 跳过 / 退出”对话框，分别验证：重试（第二次运行前清除失败变量 → 成功）→ 安装完成、跳过 → 安装完成且 `[results]` 中 `after_extract.status=failed`、退出 → 回滚且退出码 2；`ABCD_HOOK_ABORT` 在策略为 ignore 的页面钩子点上仍导致中止

### Implementation for User Story 4

- [X] T046 [US4] 在 `installer/include/DuiHooks.nsh` 中维护运行内结果：每次执行后把 `<hook>.status`、`<hook>.exit_code` 与结果文件的其它键写入 `$PLUGINSDIR\hooks\run.ini` 的 `[results]`，把 `keep.*` 与 `HOOK_<name>_KEEP` 列出的键写入 `[kept]`；写上下文时把这两段复制进 `context.ini`；卸载时 `[kept]` 先从安装记录载入；安装记录写入 / 更新时包含 `[kept]`
- [X] T047 [US4] 在 `installer/include/DuiHooks.nsh` 中补全上下文键：`desktop_shortcut`、`finish_action`（钩子点 6 起，来自 `ShowFinish` 结果）、`keep_config`（钩子点 7 起）、`uninstaller_original`；`message` 用于所有提示对话框
- [X] T048 [US4] 在 `installer/include/DuiHooks.nsh` 中实现处理函数：默认判定后若定义了 `HOOK_<name>_HANDLER` 则 `Call` 它，处理函数可改写 `$DuiHookDecision`；`installer/hooks/test-hooks.nsh` 中为 `after_extract` 配置示例处理函数（返回值 3 → 继续 + `SetRebootFlag true`；环境变量 `ABCD_HOOK_DECISION=ask` 时把决定改为 `ask`，供 T045 测试“询问”策略）
- [X] T049 [US4] 在 `demo-app/main.cpp` 中新增 `abcd.exe --hook <context.ini> <result.ini>` 命令行模式（不创建窗口）：读取 `install_dir`、`hook`，写结果文件 `keep.first_run=1` 与 `message`，返回 0；用于 docs 示例“执行主程序中的命令”

**Checkpoint**: 钩子可编程能力完整

---

## Phase 7: User Story 5 - 排查钩子问题 (Priority: P3)

**Goal**: 钩子日志足以定位问题

**Independent Test**: 让一个钩子失败、一个钩子启动失败，查看日志（quickstart §2 第 4 步）

### Tests for User Story 5 ⚠️

- [X] T050 [P] [US5] 冒烟测试 `tests/smoke/Hooks.Tests.ps1` `Describe 'Hook log'`：一次界面安装后 `%TEMP%\ABCD-setup-hooks.log` 有 6 条记录，每条含钩子名、命令行、耗时、状态、返回值、stdout / stderr、结果文件内容、默认决定与最终决定；把某钩子命令配置为不存在的程序时记录中出现 `error:2` 与可读原因

### Implementation for User Story 5

- [X] T051 [US5] 在 `installer/include/DuiHooks.nsh` 中写钩子日志的记录头与尾（钩子名、序号、时间、命令行、工作目录 / 结果文件内容、默认决定、处理函数是否覆盖、对话框选择），与 `HookRunner` 写入的 stdout / stderr 段组成一条完整记录（data-model §6）；`error:<n>` 时追加 `FormatMessage` 文本

**Checkpoint**: 全部用户故事完成

---

## Phase 8: Polish & Cross-Cutting Concerns

- [X] T052 [P] 面向打包者的文档 `docs/hooks.md`（FR-026）：钩子点时刻表、配置项、上下文 / 结果约定、失败策略与退出码、静默行为、9–12 不能使用主程序、管理员权限、常见问题；写明钩子配置在构建期确定、最终用户无法通过命令行 / 外部文件 / 注册表修改（FR-006），钩子命令以安装器的权限与完整性级别运行（FR-020）；附示例 `installer/hooks/examples/`：`main-exe.nsh`（`abcd.exe --hook`）、`system-exe.nsh`（`reg.exe` 写入 / 删除一个值）、`batch.nsh` + `cleanup.bat`
- [X] T053 [P] 同步契约文档：`docs/plugin-contract.md` 升级到 1.2.0（SetBusy、HookDialog、两个回调名）；新建 `docs/hookrunner-contract.md`（复制并定稿 contracts/hookrunner-contract.md）
- [X] T054 [P] DPI 截图：`HookDialog ask`（3 按钮）与 `info`、忙碌状态下的首页，100% / 150% / 200% / 250%，存入 `specs/003-lifecycle-hooks/review/`
- [X] T055 [P] 更新 `README.md`：钩子功能简介、`-Hooks` 构建参数、指向 `docs/hooks.md`
- [X] T056 体积与性能核对：`scripts/size-report.ps1` 记录未配置钩子（增量 0）与配置钩子时的增量，并把 `HookRunner.dll` 单独列为“钩子运行器”，不计入 Constitution III 的 UI 开销预算；无钩子构建的安装 / 卸载耗时与本 feature 前对比（SC-008，< 5%），结果写入 `specs/003-lifecycle-hooks/review/README.md`
- [ ] T057 运行 `scripts/test.ps1` 全量（unit + contract + smoke，含 001 / 002 已有测试），按 quickstart.md 手动走一遍 §2–§5，记录结果；另请一名未参与开发的人只按 `docs/hooks.md` 为钩子点 3 和 8 配好“注册 / 反注册”命令并验证，记录用时（SC-009，目标 ≤ 30 分钟）

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**：无依赖
- **Foundational (Phase 2)**：依赖 Setup；阻塞所有用户故事
- **US1 (Phase 3)**、**US2 (Phase 4)**：依赖 Foundational；US2 的安装记录（T032）写在安装流程中，需要 T027 已接入钩子点 4；T032 只写 `[install]` 段，`[kept]` 段在 US4 的 T046 中补充（SC-007 的“保留值”部分在 T046 完成后由 T044 验证）
- **US3 (Phase 5)**：依赖 Foundational；与 US1 / US2 修改同一个 `installer.nsi`，建议在 US1、US2 之后
- **US4 (Phase 6)**：依赖 US1–US3 的接入点（上下文补全与结果传递横跨全部钩子点）
- **US5 (Phase 7)**：依赖 Foundational；可与 US4 并行（只改日志部分）
- **Polish (Phase 8)**：依赖所需的用户故事完成

### Within Each Phase

- 测试任务先写并确认失败，再实现
- `hookrunner/src/core` → `Process` → `exports` → 契约测试
- UI 插件：对话框槽位（T015）→ 忙碌状态（T016）→ 导出（T017）→ 契约测试（T018）
- `DuiHooks.nsh`：骨架（T019）→ 上下文（T020）→ 执行与判定（T021）→ 接入（T022）

### Parallel Opportunities

- Setup：T003、T004、T005
- Foundational：T006 + T007 → T008 + T009；T012、T023、T024 与 HookRunner 实现并行；UI 插件（T015–T018）与 HookRunner（T010–T014）并行
- 各用户故事内带 [P] 的测试任务可并行编写
- Polish：T052–T055

## Parallel Example: Foundational

```text
并行 A：T006 → T008 → T010 → T011 → T013 → T014   （HookRunner）
并行 B：T015 → T016 → T017 → T018                 （DuiInstaller 1.2.0）
并行 C：T012、T023、T024                          （测试命令与测试配置）
随后：T019 → T020 → T021 → T022
```

## Implementation Strategy

### MVP First（US1 + US2）

1. Phase 1 + Phase 2
2. Phase 3（US1）→ 验证安装区段钩子与回滚
3. Phase 4（US2）→ 验证卸载区段钩子与安装记录
4. **停下来验证**：此时已能在安装 / 卸载中注册、反注册产品组件

### Incremental Delivery

1. + US3：页面钩子与静默补位（12 个点全部可用）
2. + US4：完整上下文、结果传递、处理函数
3. + US5：日志
4. Polish：文档、截图、体积与性能核对

## Notes

- 所有 `DuiInstaller::*` 调用必须在 `${IfNot} ${Silent}` 内（Constitution I）；`HookRunner::*` 静默时也会调用
- 未配置任何钩子时不得生成任何钩子相关代码、不得打包 `HookRunner.dll`（FR-025）
- 冒烟测试只操作测试自己创建的安装目录、注册表项与临时文件，结束时清理

## Implementation Notes

- **T007 / T009**：上下文 / 结果的纯逻辑合并在 `hookrunner/src/core/HookIni.{h,cpp}`（段解析、环境变量名、环境块、列表拆分、结果合并），
  没有拆成 `IniNormalize` 与 `ContextEnv` 两个文件；转码由 `TextDecode` + `exports.cpp` 完成。
- **结果传递（T046）**：NSIS 无法枚举 INI 键，因此 `HookRunner` 新增导出 `MergeResult`（contracts/hookrunner-contract.md 已补充）；
  `[results]` / `[kept]` 由它写入 `$PLUGINSDIR\hooks\run.ini`，上下文文件是 run.ini 的副本再写 `[context]`。
- **区段内中止（T028）**：`DuiInstaller::HookDialog` 增加 `fatal` 模式（提示后按下 NSIS 隐藏的“取消”，与 `AskRetry → exit` 相同），
  否则界面模式下 `.onInstFailed` / `un.onUninstFailed` 不会运行。
- **处理函数（T048）**：配置文件在钩子变量与语言加载之前被包含，处理函数与 LangString 改为写在 `!macro DuiHookHandlers` 中，
  由 `installer.nsi` 在变量就绪后展开（docs/hooks.md、contracts/hook-config.md 已说明）。
- **测试钩子（T023）**：`record-hook.ps1` 增加 `ABCD_HOOK_ABORT_ONCE`：安装器的环境在启动时固定，测试无法在运行中“取消变量”，
  “中止后再次点击成功”改用一次性中止。
- **测试文件**：契约用例放在新文件 `tests/contract/Hooks.Contract.Tests.ps1`（`Contract.Tests.ps1` 只改了版本号）。
- **修复已有缺陷**：`installer.nsi` 中 `DuiWroteKey` / `DuiWroteShortcut` / `DuiRootLogged` 声明在 `.onInstFailed` 之后，
  NSIS 把它们当作未知变量忽略，注册表写入之后的回滚不会删除卸载注册表项与开始菜单快捷方式（makensis 一直有 2 条 6000 号警告）。
  已把声明移到前面；钩子点 4 中止的回滚测试覆盖了这一点。
- **Spike（T014）**：结论见 research R2（nsExec 18/23 次“未响应”，HookRunner 0 次）。
- **T057**：`scripts/test.ps1` 全量已运行（review/README.md）；quickstart §2–§5 的场景由 `Hooks.Tests.ps1` 自动覆盖。SC-009 已用替代方式测过一次：一个没有本次开发上下文的 agent，只允许读 README 与 `docs/hooks.md`（及其链接的示例），
  用 `reg.exe` 在钩子点 3 / 8 配好注册 / 反注册，构建、静默安装、静默卸载并验证，用时约 1 分钟（增量构建）。由此修正了 5 处文档缺口
  （见 review/README.md）。替代测试不等于真人测试，任务保持未勾选，等一名真人打包者复核。
