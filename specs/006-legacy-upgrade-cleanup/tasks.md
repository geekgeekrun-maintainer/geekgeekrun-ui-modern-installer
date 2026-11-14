# Tasks: 单包多范围安装与升级前旧版本清理

**Input**: Design documents from `/specs/006-legacy-upgrade-cleanup/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: 包含。宪法原则 V 要求每个 feature 附带可自动执行的冒烟与契约测试，spec 的 SC-001…SC-009 也逐条要求自动化断言。

**Organization**: 按 spec 的 6 个用户故事分组，每个故事有独立的验收方式。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、无未完成依赖）
- **[Story]**: 所属用户故事（US1…US6）
- 所有路径相对仓库根

## Path Conventions

单一 NSIS + C++ 插件项目：`installer/`（脚本）、`ui/`（插件与皮肤）、`scripts/`（构建）、`tests/`、`docs/`。

---

## Phase 1: Setup（共享素材）

**Purpose**: 新增文案与测试夹具。都是纯增量，不改动现有行为。

- [X] T001 [P] 在 `installer/lang/English.nsh` 追加 `stage.legacy`、`legacy.note`、`path.locked`、`scope.all`、`scope.current`、`err.elevate`、`err.pathlocked`、`err.legacy` 八个 LangString（英文，取值见 data-model §6）
- [X] T002 [P] 在 `installer/lang/SimpChinese.nsh` 追加同八个 LangString（简体中文，取值见 data-model §6）
- [X] T003 [P] 新建 `tests/fixtures/legacy/uninstall-ok.nsi`：最小 NSIS 卸载器，`Section` 内 `DeleteRegKey` 删除自身测试键、写一个 `cleaned.txt` 标记文件，退出码 0
- [X] T004 [P] 新建 `tests/fixtures/legacy/uninstall-fail.nsi`：`SetErrorLevel 1` 后 `Quit`（不删键），用于「返回非零」分支
- [X] T005 [P] 新建 `tests/fixtures/legacy/uninstall-hang.nsi`：`Sleep 90000` 后删除键，用于「超时」分支
- [X] T006 新建 `tests/fixtures/legacy/build.ps1`：把 T003–T005 三个 `.nsi` 编成 `dist/fixtures/uninstall-{ok,fail,hang}.exe`（调用 `Toolchain.psm1` 的 `Get-MakeNsisExe`）。第四种「文件缺失」不编造——测试直接把注册项的 `UninstallString` 指向不存在的路径

**Checkpoint**: 文案与夹具就绪，可以开始改脚本。

---

## Phase 2: Foundational（阻塞所有故事）

**Purpose**: 把编译期 `INSTALL_MODE` 换成运行期 `$InstallScope`，并让构建/测试跟上。**这一阶段完成前任何用户故事都无法独立验证。**

**⚠️ CRITICAL**: 现有测试全部依赖 `setup-user-*.exe`，本阶段结束前测试会暂时失败，属预期。

- [X] T007 [P] 新建 `installer/include/InstallScope.nsh`：声明 `Var InstallScope`、`Var InstallScopeUi`、`Var InstallScopeParam`、`Var UninstRoot`、`Var ShellCtx`；实现 `DuiScopeApply`（按 `$InstallScope` 设 `SetShellVarContext`、`SetRegView 64`、`StrCpy $UninstRoot`、缺省 `$INSTDIR`）
- [X] T008 `installer/installer.nsi`：删除全部 `INSTALL_MODE` 编译期分支——`RequestExecutionLevel` 固定 `user`（第 60–68 行）、`UNINST_ROOT` 改 `$UninstRoot`、两处 `SetShellVarContext`（`.onInit` 与 `un.onInit`）、`FinishCreate` 里的 Notepad/Explorer 分支改为按 `$InstallScope` 判断；`!include "include\InstallScope.nsh"`
- [X] T009 [P] `scripts/build.ps1`：移除 `-InstallMode` 参数、`$OutName` 的 `-user` 后缀与 `/DINSTALL_MODE=` 传递；同步更新文件头示例
- [X] T010 [P] `scripts/test.ps1`：移除 `-InstallMode user` 调用与 `setup-user-*` 文件名（第 24、41、44 行）
- [X] T011 [P] `tests/smoke/helpers/Smoke.psm1`：`Get-TestInstaller` 改为返回 `setup-hooks*.exe`（去掉 `-user`），文件头注释同步
- [X] T012 [P] `tests/smoke/helpers/Smoke.psm1`：新增 `New-LegacyFixture`、`Remove-LegacyFixture`、`Get-LegacyKeyPath`（默认根 `HKCU:\Software\ABCDTest3\Legacy`），导出到 `Export-ModuleMember`
- [X] T013 `installer/include/InstallScope.nsh`：实现 `DuiScopeWriteRecord`（写 `InstallScope` 值）与 `un.DuiScopeRead`（HKLM→HKCU，`InstallLocation` 与 `$INSTDIR` 一致才采信，否则按路径前缀推断）——依赖 T007
- [X] T014 `installer/installer.nsi`：写卸载注册项时调用 `DuiScopeWriteRecord`；`un.onInit` 改为 `Call un.DuiScopeRead` + `DuiScopeApply`
- [X] T015 [P] `ui/src/plugin/exports.cpp` + `ui/src/plugin/App.h`：新增 `GetInstallScope` 导出（暂时恒返回 `current`），`App::kVersion` 置 `2.2.0`
- [X] T016 `installer/installer.nsi`：`WelcomeCreate` 里 `ShowWelcome` 返回 `next` 之后 `DuiInstaller::GetInstallScope` → `Pop $InstallScope`——依赖 T015

**Checkpoint**: 单包可构建、测试恢复通过；范围恒为 `user`。机器级安装能力暂时缺席（由 US3 补回）。

---

## Phase 3: User Story 1 - 全新安装默认装给当前用户，全程不提权 (Priority: P1) 🎯 MVP

**Goal**: 干净机器上双击即装，零 UAC，默认路径在用户目录，只对当前用户可见。

**Independent Test**: 标准用户账户运行 `dist\setup.exe`，全程无 UAC；装完后文件在 `%LOCALAPPDATA%\Programs\abcd`、卸载项在 HKCU、快捷方式只在当前用户。

- [X] T017 [P] [US1] 新建 `tests/smoke/InstallScope.Tests.ps1` 的 US1 用例块：默认范围 `current`、`$env:ABCD_SCOPE_TEST` 未设时无提权、默认路径为 `$env:LOCALAPPDATA\Programs\abcd`、`InstallScope` 注册值为 `current`、快捷方式位置
- [X] T018 [US1] `installer/include/InstallScope.nsh`：`DuiScopeApply` 的缺省 `$INSTDIR` 按范围取值（user → `$LOCALAPPDATA\Programs\${PRODUCT_DIR}`；machine → `$PROGRAMFILES64\${PRODUCT_DIR}`）
- [X] T019 [US1] `installer/installer.nsi` + `InstallScope.nsh`：`InstallDir` 保留编译期默认值仅作「未给 `/D=`」的基线；`DuiScopeInit` 比较 `.onInit` 入口的 `$INSTDIR` 与该默认值——不同即说明调用方给了 `/D=`（实现时证实 `${GetParameters}` 无法可靠区分，因为两者都直接落在 `$INSTDIR`），记入 `$ScopeUserDir` 并在解析路径时优先采用
- [X] T020 [US1] `tests/smoke/Silent.Tests.ps1`：按单包用户级更新前置条件与断言（不再找 `setup-user-hooks.exe`）
- [X] T021 [US1] 构建四个包并走查 quickstart §2；检测耗时实测 0 ms（<15.6 ms 的 tick 分辨率），见 [manual-walkthrough.md](manual-walkthrough.md)。不弹 UAC 一项需在非提权会话确认

**Checkpoint**: US1 独立可用——但此时安装包**只能是用户级**，机器级由 US3 补回，发布前两者必须一起到位。

---

## Phase 4: User Story 2 - 升级：跟随旧版范围，一次点击完成 (Priority: P1)

**Goal**: 检出旧版本 → 锁定范围与路径 → 静默清理 → 原地安装新版。

**Independent Test**: 用测试夹具伪造机器级与用户级两种旧版本，各跑一次安装，检查范围、位置、旧版残留、配置、浏览器。

- [X] T022 [P] [US2] `installer/include/Legacy.nsh`：实现 `DuiLegacyDetect`，两个正交维度都要覆盖——**来源**（`LEGACY_UNINST_KEYS` / `LEGACY_PRODUCT_KEYS`）与**范围**（HKLM / HKCU）；HKLM 优先；`DisplayName` 为空视为不存在；读失败按「无旧版本」继续；输出 `$LegacyFound` 与 `$LegacyCount`；`TEST_HOOKS` 支持 `ABCD_LEGACY_UNINST_KEY` / `ABCD_LEGACY_PRODUCT_KEY` / `ABCD_LEGACY_EXE` 覆盖
- [X] T023 [US2] `installer/include/Legacy.nsh`：实现 `DuiLegacyCleanup`——`taskkill /F /IM <exe> /FI "USERNAME eq ..."`、`CopyFiles` 卸载器到 `$PLUGINSDIR\old-uninstaller.exe`、`ShellExecuteExW` + `WaitForSingleObject(60000)` + `GetExitCodeProcess`、**子进程结束后复核卸载注册项**（仍在即判 `failed`）、`dead-key` 分支、结果累积到 `$LegacyLog`（格式见 data-model §4）；**本次安装为机器级时，还要再查一次 HKCU 的用户级记录并清理**（FR-007）
- [X] T024 [US2] `installer/installer.nsi`：`Section "Install"` 内**仅当 `$LegacyFound == "1"`** 才插入 `${DuiStage} stage.legacy`（双旧版时文字追加 `(n/2)`）+ `Call DuiLegacyCleanup`，位置严格在 `${DuiHook} before_extract` 之后、`FileOpen $DuiLog` 之前；随后**重算** `$CreatedInstDir`；`FileWrite $DuiLog "$LegacyLog"`——依赖 T022、T023
- [X] T025 [US2] `installer/include/InstallScope.nsh`：`DuiScopeInit` 中「命中旧版本 → `$InstallScope` 与 `$INSTDIR` 取旧版本记录、忽略参数、写一行 `; scope param ignored (legacy upgrade)` 到 `$LegacyLog`」
- [X] T026 [US2] `installer/installer.nsi`：`DuiAgreementCheck` 在命中旧版本时直接 `StrCpy $R9 "skip"`
- [X] T027 [P] [US2] `ui/skin/welcome.xml`：新增 `lbl_path_locked`（`GText`，`visible="false"`，位于 `path_box` 下方）
- [X] T028 [US2] `ui/src/app/WelcomePage.cpp` + `ui/src/app/WelcomePage.h`：实现路径锁定——`edit_path` 只读、`btn_browse` 置灰且不可点、`lbl_path_locked` 显示原因；`Enter()` 时按锁定状态决定是否允许编辑
- [X] T029 [US2] `ui/src/plugin/exports.cpp` + `ui/src/plugin/App.{h,cpp}`：新增 `SetInstallPathLocked <1|0> <reason>` 导出并转给 `WelcomePage`
- [X] T030 [US2] `installer/installer.nsi`：`WelcomeCreate` 在 `ShowWelcome` 之前按检测结果调用 `DuiInstaller::SetInstallPathLocked`——依赖 T029
- [X] T031 [US2] `installer/include/InstallScope.nsh` + `installer/installer.nsi`：新增 `DuiValidateLockedPath`（盘符存在 / `$INSTDIR` 存在 / 剩余空间 / **父目录**写探针，**不得写进 `$INSTDIR`**）并在 `.onInit` 的 `$LegacyFound == "1"` 分支调用；结果非 `ok` → `MessageBox "$(err.pathlocked)"`（静默不弹）+ `SetErrorLevel 5` + `Quit`，旧版本保持原样。不要复用 `DuiValidate`——它会往 `$INSTDIR` 写探针、并把非空目录判成 `nonempty`（FR-032，见 contracts/nsis-integration-delta.md §3a）
- [X] T032 [P] [US2] `tests/contract/scope.nsi` + `tests/contract/Contract.Tests.ps1`：断言 `GetVersion` 返回 `2.2.0`、`SetInstallPathLocked` 后 `ShowWelcome` 返回 `next` 时 `$INSTDIR` 未变
- [X] T033 [P] [US2] `tests/smoke/LegacyUpgrade.Tests.ps1` 成功路径用例：旧版注册项消失、配置保留、浏览器未打开、只剩一个条目、范围与路径跟随旧版
- [X] T034 [US2] 已确认：`un.onInit` → `un.DuiScopeRead` 读记录 → 机器级走 `un.DuiScopeEnsureElevated` + `SetShellVarContext all`，静默卸载不给任何参数也能找对 hive。`Uninstall.Tests.ps1` 新增机器级用例（安装 `/allusers` → 静默卸载 → HKLM 项与文件消失、HKCU 无残留），提权下 10/10

**Checkpoint**: US1 + US2 成立——全新安装与升级两条主路径都能独立验证。

---

## Phase 5: User Story 3 - 范围选择界面只在被显式请求时出现 (Priority: P1)

**Goal**: 默认不出现任何范围 UI；`/allusers`、`/currentuser`、`/choose-install-scope`、`ABCD_SHOW_INSTALL_SCOPE_UI` 才生效；需要时自举提权。

**Independent Test**: 分别以无参数、`/allusers`、`/currentuser`、`/choose-install-scope` 运行，记录界面是否出现、默认选项与最终范围。

- [X] T035 [P] [US3] `installer/include/InstallScope.nsh`：解析 `/allusers`、`/currentuser`、`/choose-install-scope`、环境变量 `ABCD_SHOW_INSTALL_SCOPE_UI`、内部标记 `/ABCDELEVATED`（优先级见 data-model §2）
- [X] T036 [US3] `installer/include/InstallScope.nsh`：实现 `DuiScopeElevate`——`IsUserAnAdmin` 检测、`${GetParameters}` 重建命令行（抽出 `/D=` 重新放末尾）、`ExecShell "runas"`、失败 `SetErrorLevel 4` + `Quit`；`TEST_HOOKS` 支持 `ABCD_SCOPE_TEST=all|current`（伪造已提权）与 `ABCD_SCOPE_TEST=deny`（伪造用户拒绝提权）
- [X] T037 [US3] `installer/installer.nsi`：`.onInit` 第一句 `Call DuiScopeInit`（内部按需 `DuiScopeElevate`），保证在 `DuiPreflight` 之前——依赖 T035、T036
- [X] T038 [US3] `installer/installer.nsi`：`un.onInit` 在 `$InstallScope == machine` 且未提权时调用 `un.DuiScopeElevate`
- [X] T039 [P] [US3] `ui/skin/welcome.xml`：新增 `scope_row`（`HorizontalLayout`，`visible="false"`）内含 `radio_scope_all` / `radio_scope_current` 两个单选，置于路径区上方。
  单选用的是新增的 `VectorOption` 控件——`OptionUI` 不是注册标签，解析器会静默跳过（有高度、没内容）
- [X] T040 [US3] `ui/src/app/WelcomePage.cpp`：范围单选逻辑——默认选中项、切换时按「当前值 == 上次写入的默认值」判定是否覆盖路径（FR-031）、`ScopeSelection()` 访问器
- [X] T041 [US3] `ui/src/plugin/exports.cpp` + `ui/src/plugin/App.{h,cpp}`：新增 `SetScopeSelector <1|0> <all|current>` 导出；`GetInstallScope` 改为返回真实选择——依赖 T040
- [X] T042 [US3] `installer/installer.nsi`：`WelcomeCreate` 在 `ShowWelcome` 之前按需调用 `DuiInstaller::SetScopeSelector`——依赖 T041
- [X] T043 [P] [US3] `tests/smoke/InstallScope.Tests.ps1` 的 US3 用例块：无开关不出现、开关出现且默认 `current`、`/allusers` 生效、`/currentuser` 生效、有旧版本时参数被忽略且日志有记录、**`ABCD_SCOPE_TEST=deny` 时退出码 4 且旧版本夹具零改动**（SC-009）
- [X] T044 [US3] `tests/contract/scope.nsi`：`SetScopeSelector` + `GetInstallScope` 往返断言（未设置时返回 `current`）

**Checkpoint**: 三种范围来源全部就位；单包可完整替代原来的两个包。

---

## Phase 6: User Story 4 - 在确认之前取消，旧版本毫发无损 (Priority: P2)

**Goal**: 用户点「开始安装」之前，安装程序对旧版本只读；取消、关窗、preflight 拒绝都不改动旧版本。

**Independent Test**: 在装有旧版本的机器上分别取消、关闭窗口、伪造 preflight 拒绝，逐项比对文件/注册项/快捷方式数量。

- [X] T045 [P] [US4] `tests/smoke/LegacyUpgrade.Tests.ps1` 新增三用例：欢迎页点「取消」、点右上角关闭、`ABCD_FAKE_RAM_MB=512` 触发 preflight 拒绝——均断言旧版注册项、目录、快捷方式数量不变
- [X] T046 [US4] `installer/installer.nsi` + `installer/include/Legacy.nsh`：加注释性约束——`DuiLegacyDetect` 只读注册表，任何 `taskkill`/`Delete`/`ExecShell` 只能出现在 `DuiLegacyCleanup` 中，且 Section 之外无人调用
- [X] T047 [US4] 复核结果见 [oninit-exit-points.md](oninit-exit-points.md)；顺带修正 退出码 5 的路径探测会残留空目录。原任务：人工复核 `.onInit` 顺序：`DuiScopeInit`（提权 → 只读探测 → 锁定路径校验）→ `DuiPreflight`；确认每个提前退出点（4、5、3）之后旧版本都未被触碰

**Checkpoint**: 破坏性动作的边界被明确锁定。

---

## Phase 7: User Story 5 - 升级过程对用户可见、可理解 (Priority: P2)

**Goal**: 欢迎页说明「将自动卸载旧版本、保留配置、位置不变」；路径控件只读且读屏可读；进度页有独立阶段文字。

**Independent Test**: 走完一次升级，检查欢迎页文案、路径控件状态与读屏属性、进度页阶段文字，期间拖动窗口。

- [X] T048 [P] [US5] `ui/src/app/WelcomePage.cpp`：`lbl_path_locked` 显示 `SetInstallPathLocked` 传入的原因文本（空字符串时不显示），并随语言切换重取
- [X] T049 [US5] `installer/installer.nsi`：`WelcomeCreate` 把 `$(legacy.note)` 作为 `SetInstallPathLocked` 的第二个参数传入——依赖 T030
- [X] T050 [US5] `ui/src/app/WelcomePage.cpp` + `ui/src/a11y/AccessibleWindow.cpp`：路径锁定时 `edit_path` 的 `Description` 暴露原因、`btn_browse` 暴露 `STATE_UNAVAILABLE`
- [X] T051 [P] [US5] `tests/smoke/UiFlow.Tests.ps1`：升级包下断言 `lbl_path_locked` 可见且文本匹配、`edit_path` 不可编辑（发送按键后文本不变）
- [X] T052 [US5] `tests/smoke/LegacyUpgrade.Tests.ps1`：断言 `stage.legacy` 在 `.nsi` 源码里先于 `stage.extract`
  —— **只覆盖了源码顺序**。`SetStage` 实收的文案与双旧版的 `(n/m)` 仍未断言，由 T064 补上

**Checkpoint**: 升级路径在界面上是「可解释的」，不是一段无声的卡顿。

---

## Phase 8: User Story 6 - 旧版本清理不掉时，静默失败并继续安装 (Priority: P2)

**Goal**: 四种失败（返回非零 / 超时 / 无法终止 / 程序缺失）都不弹框、不改退出码、只落日志，新版照常装好。

**Independent Test**: 分别用四个夹具触发四种结局，断言新版安装成功、退出码 0、无提示框、日志有对应行。

- [X] T053 [P] [US6] `tests/smoke/LegacyUpgrade.Tests.ps1` 四个失败用例：`uninstall-fail.exe`（返回 1）、`uninstall-hang.exe`（60 秒超时，用 `-Skip` 标记慢用例）、`UninstallString` 指向不存在的文件（`dead-key`）、旧版主程序进程占位无法结束
- [X] T054 [US6] `installer/include/Legacy.nsh`：审查全部失败分支——不得 `Abort`、不得 `SetErrorLevel`、不得 `MessageBox`；每个分支都要 `StrCpy $LegacyLog "$LegacyLog; legacy <source> <hive> <reason>$\r$\n"` 并 `DetailPrint`
- [X] T055 [US6] `installer/installer.nsi`：`.onInstFailed` 在 `$LegacyFound == "1"` 时改用 `$(err.legacy)` 文案（FR-043）；静默模式只设退出码不弹框
- [X] T056 [P] [US6] 静默升级用例——`/S` 且清理失败时退出码 0、无窗口、日志有 `; legacy` 行。
  实际落在 `tests/smoke/LegacyUpgrade.Tests.ps1`（该文件整组都以 `/S` 运行），`Silent.Tests.ps1` 只覆盖全新安装

**Checkpoint**: 升级成功率优先于清理彻底性的策略被自动化验证。

---

## Phase 9: Polish & Cross-Cutting Concerns

**Purpose**: 文档、契约同步、DPI 与体积门禁。

- [X] T057 [P] `docs/plugin-contract.md`：升到 2.2.0，新增三个函数（`SetInstallPathLocked`、`SetScopeSelector`、`GetInstallScope`）与四个控件名
- [X] T058 [P] `docs/hooks.md`：钩子点 2 的状态补一句「旧版本仍在，清理发生在其后」；`install_mode` 说明改为运行期取值
- [X] T059 [P] `README.md`：删掉 `-InstallMode` 的所有示例，补「单包 + `/allusers`」用法
- [X] T060 [P] `tests/smoke/run-in-sandbox.ps1`：把 `InstallScope.Tests.ps1`、`LegacyUpgrade.Tests.ps1` 加入沙箱运行清单（慢用例除外）
- [X] T061 DPI 检查：路径锁定态与范围单选行在**真实 200%**（系统 DPI 192）下各一张，结论见
  [dpi-result.md](dpi-result.md)。另实测运行中改缩放 200%→150%→200%，`WM_DPICHANGED` 两个方向都正确重排；截图不入库，多显示器拓扑本身未覆盖
- [X] T062 体积报告：`scripts/size-report.ps1` 跑一次，确认 UI 增量在 3 MB 预算内，记录到本 feature 的本地核对说明（不入库）
- [X] T063 [P] 按 [quickstart.md](quickstart.md) 逐节走查：改了测试命令（`-Tag Scope` 与 `ABCD_NO_ELEVATION_TESTS` 都不存在）、补了 PowerShell 7 要求、`/choose-install-scope` 的提权前置、两个新测试钩子与三条退出码排障
- [X] T064 [US5] `ABCD_STAGE_LOG` 记录钩子（`App::SetStage` 追加 UTF-8 行），`LegacyUpgrade.Tests.ps1` 用两条用户级记录（`New-LegacyFixture -Second`）在 UI 模式下断言阶段文字含 `(1/2)`、`(2/2)`（FR-026）。单条记录按设计不带计数
- [X] T065 [US2] `tests/smoke/Agreement.Tests.ps1`：命中旧版本时点「开始安装」直接进入进度页，
  协议窗口全程不出现（SC-006）。此前只有「安装标志存在时跳过协议」的用例，升级路径没有覆盖
- [X] T066 [US1] FR-007 覆盖：`ABCD_LEGACY_UNINST_KEY_HKLM` 测试钩子 + `New-LegacyFixture -Machine`，
  用例造「机器级旧版 + 用户级旧版」两份记录，断言机器级安装把两份都清掉、用户级目录不再有产品。
  提权会话下实跑通过；这轮还借此发现检测读的是 32 位注册表视图，已改为 `SetRegView 64`
- [X] T067 [F2] `DuiValidateLockedPath` 拒绝盘符根与系统目录（`$WINDIR`/`$SYSDIR`/`$PROGRAMFILES*`/`$COMMONFILES*`
  及 Windows 目录子树）。此前只有用户键入的路径受 `DriveRootOnly` 约束，锁定路径没有
- [X] T068 [F1] `DuiLegacyCleanOne` 先 `taskkill`（不带 `/F`）再强制，符合 FR-024「先尝试正常关闭」
- [X] T069 [F3] `Rollback.Tests.ps1` 新增升级回滚用例：`TEST_HOOKS` 记录 `.onInstFailed` 选用的文案，
  断言为 `err.legacy`（FR-043）。`Remove-TestInstall` 同时清 HKLM 卸载项，`Remove-ScratchKey`
  带 `reg.exe` 后备（PowerShell 偶尔拒绝删除这些键）

> `/speckit-analyze` **不是**本阶段的任务：它在 `/speckit-tasks` 之后、`/speckit-implement` **之前**执行
> （见宪法「开发流程与质量门禁」）。本 feature 已于 2026-11-13 跑过一次，发现的问题已修入本清单。

---

## Dependencies & Execution Order

### Phase Dependencies

```text
Phase 1 Setup ──► Phase 2 Foundational ──┬─► US1 (P1) ─┐
                                          ├─► US2 (P1) ─┤
                                          ├─► US3 (P1) ─┼─► Polish
                                          ├─► US4 (P2) ─┤
                                          ├─► US5 (P2) ─┤
                                          └─► US6 (P2) ─┘
```

- **Setup**：无依赖。
- **Foundational**：依赖 Setup 的 T001/T002（LangString 被 T024 之后的阶段文字用到）；**阻塞全部故事**。
- **US1–US6**：都只依赖 Foundational。US4/US5/US6 的**测试**依赖 US2 的实现，但可在 US2 完成后立刻写。
- **Polish**：依赖全部故事完成（T057 需要三个导出全部落地）。

### 关键路径（单人顺序执行）

```text
T001→T002→T007→T008→T013→T014→T015→T016          (Foundational)
→ T018→T019→T017                                   (US1)
→ T022→T023→T024→T025→T026→T029→T030→T031→T033     (US2 核心)
→ T035→T036→T037→T040→T041→T042                    (US3 核心)
→ T027/T028（US2 界面）→ T048/T049/T050（US5）
→ T053/T054/T055（US6）→ T045（US4）→ Polish
```

### 故事内的依赖

| 故事 | 内部依赖 |
|------|----------|
| US1 | T018、T019 先于 T017 才能通过 |
| US2 | T022 先于 T023；T024 依赖两者；T029 先于 T030；T029 先于 T031 之后的界面断言；T031 独立于界面链路 |
| US3 | T035 先于 T036；T036 先于 T037/T038；T040 先于 T041；T041 先于 T042/T043 |
| US5 | 依赖 US2 的 T030（锁定接口）与 T027（`lbl_path_locked` 控件） |
| US6 | 依赖 US2 的 T023（清理实现） |

### 并行机会

- **Phase 1**：T001–T005 全部 `[P]`（五个独立文件）。
- **Phase 2**：T007 / T009 / T010 / T011 / T012 / T015 可并行；T008 依赖 T007；T013 依赖 T007；T016 依赖 T015。
- **US2 期间三条线**：T022（`Legacy.nsh`）、T027（`welcome.xml`）、T033（`LegacyUpgrade.Tests.ps1`）可同时开。
- **插件层不可并行**：T027→T028→T029（路径锁定）与 T039→T040→T041（范围选择）改同一批文件
  （`ui/skin/welcome.xml`、`WelcomePage.cpp`、`exports.cpp`），按 US2 → US3 顺序做。
- **测试与实现并行**：T017、T033、T043 可以先写测试（红）再实现。

### Parallel Example: Phase 4 (US2)

```bash
# 阶段内可同时启动的三条线（互不相同文件）：
Task: "T022 DuiLegacyDetect in installer/include/Legacy.nsh"
Task: "T027 lbl_path_locked in ui/skin/welcome.xml"
Task: "T033 LegacyUpgrade.Tests.ps1 成功路径用例"

# 以下必须等前面完成（同一文件或显式依赖）：
#   T023 DuiLegacyCleanup —— 与 T022 同为 Legacy.nsh
#   T028 WelcomePage.cpp  —— 需要 T027 的控件名
#   T029 exports.cpp      —— 需要 T028 的接口
#   T030 installer.nsi    —— 需要 T029 的导出
```

---

## Implementation Strategy

### MVP 的边界（重要）

**US1 单独完成时，安装包只能装用户级**——机器级能力要等 US3。因此：

- 仅供内部验证的 MVP：US1（T017–T021）。
- **可发布的最小增量：US1 + US3**（T017–T021 + T035–T044）。这两块合起来等价于「原来两个包的并集」。
- US2 才是本 feature 的主价值，建议 US1+US2+US3 一起交付。

### 增量交付顺序

0. **开工前**：若尚未跑过 `/speckit-analyze`，先补跑（只读，检查 spec ↔ plan ↔ tasks ↔ contracts 的一致性）。
1. Setup + Foundational → 单包可构建，范围恒为 user。
2. US1 → 验证默认零提权。
3. US3 → 补回机器级与参数控制。
4. US2 → 升级清理（本 feature 的核心价值）。
5. US4/US5/US6 → 安全边界、可理解性、失败策略。
6. Polish → 文档、DPI、体积、一致性分析。

### 每个检查点都可以停

每个 Phase 末尾的 Checkpoint 都能独立演示；停在那里不会留下半成品功能。

---

## Notes

- `[P]` = 不同文件且无未完成依赖，可并行。
- 所有新 NSIS 逻辑进 `installer/include/`，`installer.nsi` 只做编排（与 003/005 的既有风格一致）。
- 清理相关的**所有**失败路径都必须走 `$LegacyLog`，不允许 `Abort`/`SetErrorLevel`/`MessageBox`——这是 FR-040/041 的硬约束。
  「提权被拒」（退出码 4）与「锁定路径校验失败」（退出码 5）是另外两条显式中止路径，不属于清理失败。
- 测试绝不允许触碰真实卸载注册项：一律通过 `ABCD_LEGACY_*` 环境变量指向 `HKCU\Software\ABCDTest3\Legacy`。
- 每次提交遵循 Conventional Commits；涉及界面的提交附 DPI 截图说明。
- [X] T070 [G2] 清理成功后按 FR-025 删除**空的**旧安装目录（`RMDir` 不带 `/r`，非空自然保留），
  并补用例：旧目录里放一个用户文件，升级后文件仍在、新版也装在同一目录
- [X] T071 [F6] 撤掉「读取失败的旧版记录」用例：Deny ACE 一旦落下就无法撤销（连安全描述符都读不到），
  会永久毒死测试键。行为本身与「无记录」同路径，已由常规用例覆盖；限制记入 [manual-walkthrough.md](manual-walkthrough.md)
