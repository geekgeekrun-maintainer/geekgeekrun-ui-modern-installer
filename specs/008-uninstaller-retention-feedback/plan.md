# Implementation Plan: 卸载程序的保留配置确认与卸载后反馈

**Branch**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/008-uninstaller-retention-feedback/spec.md`

## Summary

五处卸载体验改造：

1. **保留选项**：确认页复选框文案改为“保留所有程序配置和用户记录”（产品分支为“求职记录”）。用户试图取消勾选时，先在窗口内弹出确认对话框；“取消”是渐变主按钮与默认按钮。只有按“确认”才真正取消勾选。
2. **数据清除**：未勾选时，卸载器在配置阶段递归删除产品数据目录。geekgeekrun 通过产品配置把 `$PROFILE\.geekgeekrun` 列入 `dataDirs`；主分支不硬编码该路径。
3. **卸载前停止产品**：用户确认开始卸载后，删除任何文件之前先以无界面方式运行 `geekgeekrun --uninstall`。该命令自己完成“优雅停止所有进程 → 等待 5 秒 → `taskkill /F /IM geekgeekrun.exe`”；安装器限时等待它退出（默认 60 秒），命令失败或超时时安装器自己执行一次 taskkill 兜底。交互与静默卸载都执行；运行中检查保留为兜底。
4. **过程页改为占位插图**：卸载过程页移除调查表单与“下一步”，改为“期待再见!”占位插图 + 进度条 + 状态文字；进度到 100% 后自动进入完成页。旧的 `POST /uninstall_survey` 与相关代码一并移除。
5. **卸载后反馈**：完成页新增默认勾选的“我期望反馈卸载原因”；只有勾选并点击“关闭”时，才用默认浏览器打开产品配置的 GitHub 讨论页，并按 issue #137 的格式在正文底部预填 footer：`版本号：<version>(<buildVersion>)`、`提交：<buildHash 前 6 位>`、`操作系统信息: <系统> / <版本> / <架构>`。版本/构建号/提交来自产品 `build-info.json`，由打包脚本注入。

插件契约升级到 **3.0.0（MAJOR）**：`ShowUninstallDone` 不再等待“下一步”、不再发送问卷；新增 `SetUninstallFeedbackEnabled`、`GetUninstallFeedback`、`WaitMs`。原有的 HTTP 问卷契约退役。

## Technical Context

**Language/Version**: NSIS 3.13（Unicode，LogicLib / WinVer / x64）；C++17（DuiInstaller 插件）；PowerShell 7 + Pester ≥ 5.5

**Primary Dependencies**: 无新增第三方库。预卸载用 `kernel32!CreateProcessW` / `GetExitCodeProcess`（复用 `Legacy.nsh` 的 CreateProcess 模式）；`WaitMs` 复用插件的模态消息循环；编码复用 `shlwapi::UrlEscapeW`；系统信息复用 `WinVer` 宏。

**Storage**: 无数据库。涉及 `%USERPROFILE%` 下的产品数据目录与安装标记文件；路径来自产品配置。

**Testing**:
- 契约测试：`tests/contract/Contract.Tests.ps1`（3.0.0、三个新导出）、`tests/contract/uninstall-feedback.nsi`、`tests/contract/ProductConfig.Tests.ps1`（预卸载/反馈/footer 定义）。
- 冒烟测试：`tests/smoke/Uninstall.Tests.ps1`（预卸载顺序、过程页无问卷/自动完成、无 HTTP POST、数据保留/删除、反馈 URL 与 footer）。
- 现有套件更新：`Hooks.Tests.ps1`（无“下一步”）、`RunningApp.Tests.ps1`（兜底对话框移到过程页）。
- DPI：`scripts/dpi-screens.ps1` 增加占位过程页与完成页复选框截图位。

**Target Platform**: Windows 10 1809+ / Windows 11；x64 与 ARM64（x64 模拟）。

**Project Type**: 桌面安装器（NSIS 脚本 + C++ 插件 + DuiLib XML 皮肤）。

**Performance Goals**:
- 预卸载命令通常约 5 秒后自行退出；安装器等待上限默认 60 秒，超时后兜底 taskkill 并进入删除阶段。
- 等待命令退出期间窗口保持响应（`WaitMs` 消息泵）。
- 进度到 100% 后约 1–2 秒内自动显示完成页。
- 静默卸载的退出码与现有行为一致。

**Constraints**:
- 启动进程 MUST 走 `CreateProcess`（`Exec` / `kernel32!CreateProcessW`），MUST NOT 用 shell（工程约定 §1）。
- 静默运行 MUST NOT 加载 UI、显示对话框或打开网页。
- 预卸载命令 MUST NOT 删除文件；所有删除仍由卸载器执行。
- NSIS 字符串上限约 1024 字符：预填正文必须控制长度并优先保留 footer。
- 插件 UI 增量预算 ≤ 3 MB（原则 III）。
- 主分支不得出现产品名、产品 URL、“求职记录”或 `--uninstall` 等产品专属值（工程约定 §4）。

**Scale/Scope**: 1 个 MAJOR 契约升级；3 个新导出；1 个预卸载 include；1 个占位过程页；1 个反馈复选框；4 个语言文件（DuiLib + NSIS 两套）；删除调查 UI/HTTP 代码；约 400–600 行代码与测试改动。

## Constitution Check

*GATE: 通过后进入 Phase 1；Phase 1 结束后复核。*

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 预卸载命令的启动/限时等待与兜底 taskkill 全在 NSIS（5 秒与主 taskkill 由产品命令执行）；删除数据、构造 URL、启动浏览器也在 NSIS；插件只呈现占位页、对话框与复选框，并提供消息泵等待 | ✅ |
| II. 稳定的插件契约 | `ShowUninstallDone` 语义变化（去掉 Next/问卷）→ MAJOR 3.0.0；新增 3 个导出；删除问卷 HTTP 契约；`docs/plugin-contract.md` 同步 | ✅ |
| III. 零运行时依赖与体积预算 | 不引第三方库；复用 Windows API 与既有插件；删除调查代码后体积不增 | ✅ |
| IV. 现代化且可访问的体验 | 占位页复用现有 hero/图标；对话框与复选框保留读屏/键盘；等待期间窗口保持响应；中英文案外置 | ✅ |
| V. 可重复构建与自动化验证 | `build.ps1` 一键构建；契约/冒烟测试覆盖预卸载顺序、无问卷、自动完成、数据删除与反馈 URL | ✅ |
| VI. HiDPI | 皮肤尺寸按 96 DPI 书写；不新增位图；占位页与对话框在 100%–250% 下检查 | ✅ |
| VII. 简单优先 | 复用现有对话框、复选框、数据删除、URL 编码与 `AdvanceTimer`；删除不再使用的问卷代码，避免死代码 | ✅ |

**Phase 1 设计后复核**：`research.md`（R1–R10）、`data-model.md` 与五份契约完成后重跑一次，七条原则结论不变。

**对既有 feature 的契约修订（必须记录，不算违规）**

| 项目 | 原约定 | 修订后 | 依据 |
|------|--------|--------|------|
| 卸载过程页 | 调查表单 + 进度条 + “下一步” | 占位插图 + 进度条 + 状态文字；无“下一步” | spec FR-040–046 |
| 问卷发送 | 点击“下一步”后 POST `127.0.0.1/uninstall_survey` | 不再收集/发送；HTTP 契约退役 | spec FR-043 |
| `ShowUninstallDone` | 等“下一步”→发送问卷→显示完成页 | 进度到 100% 后自动显示完成页；不发送问卷 | 契约 3.0.0 |
| 运行中检查 | 确认页点击“开始卸载”后弹对话框 | 预卸载步骤之后、过程页上弹对话框（兜底） | spec FR-054–056 |
| 静默运行中检查 | `un.onInit` 中执行 | `Section "Uninstall"` 的预卸载步骤之后执行 | spec FR-058 |
| 钩子点 7/8 | 7 在确认页，8 在删除前 | 7 仍在删除前；预卸载在 7 之后、8 之前 | spec FR-058 |

## Project Structure

### Documentation (this feature)

```text
specs/008-uninstaller-retention-feedback/
├── plan.md                       # 本文件
├── spec.md
├── research.md                   # Phase 0：R1–R10
├── data-model.md                 # 状态机、字段、预卸载配置、URL 参数
├── quickstart.md                 # 构建、走查、测试、排查
├── contracts/
│   ├── plugin-contract-delta.md  # v3.0.0：ShowUninstallDone 语义 + 3 个新导出
│   ├── nsis-integration-delta.md # 预卸载、过程页自动完成、URL
│   ├── pre-uninstall.md          # 预卸载命令的配置与执行顺序
│   ├── skin-resources-delta.md   # un_progress.xml、un_done.xml、语言键
│   └── product-config-delta.md   # 反馈 URL、dataDirs、build-info、预卸载
├── checklists/requirements.md
└── tasks.md                      # /speckit-tasks 生成
```

### Source Code (repository root)

```text
installer/
├── installer.nsi                 # 预卸载调用、运行中检查移动、DoneCreate、FeedbackUrl
├── include/
│   ├── PreUninstall.nsh          # 新：--uninstall + 超时等待 + 兜底 taskkill
│   └── RunningApp.nsh            # 复用；调用点移动
└── lang/
    ├── SimpChinese.nsh           # un.stage.stop、un.fb.*
    └── English.nsh

scripts/
├── build.ps1                     # PRODUCT_PRE_UNINSTALL_*、PRODUCT_BUILD/COMMIT、URL 定义
├── survey-listener.ps1           # 仅保留给“没有 POST”的负向测试
└── dpi-screens.ps1               # 占位过程页截图

ui/
├── skin/
│   ├── un_progress.xml           # 占位插图 + 进度条 + 状态，删除问卷/Next/GradientBar
│   ├── un_done.xml               # chk_feedback
│   └── lang/{2052,1033}.xml      # 删除问卷键；新增 un.progress.bye、un.fb.*
└── src/
    ├── app/
    │   ├── Pages.h               # ConfirmPage 对话框、DonePage 反馈
    │   ├── UninstallPages.cpp    # 删除问卷/Next；占位页状态
    │   ├── SurveyClient.{h,cpp}  # 删除
    │   └── InstallerWindow.h     # Page 注释
    ├── core/
    │   └── Survey.{h,cpp}        # 删除
    └── plugin/
        ├── App.h / App.cpp       # ShowUninstallDone 自动完成；WaitMs；反馈状态
        ├── exports.cpp           # 3 个新导出
        └── DuiInstaller.def      # 导出表

docs/
├── plugin-contract.md            # 3.0.0（MAJOR）
└── hooks.md                      # 如钩子点描述需补充预卸载顺序

tests/
├── contract/
│   ├── Contract.Tests.ps1        # 3.0.0、新导出
│   ├── ProductConfig.Tests.ps1   # 预卸载/URL/footer 定义
│   └── uninstall-feedback.nsi
├── smoke/
│   ├── Uninstall.Tests.ps1       # 预卸载、无问卷、自动完成、数据、反馈
│   ├── Hooks.Tests.ps1           # 去掉“下一步”
│   └── RunningApp.Tests.ps1      # 兜底对话框位置
└── unit/
    └── test_survey.cpp           # 删除

README.md                         # 卸载章节
```

**Structure Decision**: 沿用现有单仓库结构；新增一个 `PreUninstall.nsh`，删除不再使用的问卷 UI/HTTP 代码。

## Phase 0：Research（已完成）

见 [research.md](research.md)。关键结论：

- **R1**：用 `SELECTCHANGED` 拦截取消勾选，覆盖鼠标、键盘与 UIA；用重入保护撤销/应用状态。
- **R2**：复用 `DialogSpec`；`{确认, 取消}`、`defaultIndex = cancelIndex = 1`，取消为渐变主按钮。
- **R3**：契约 3.0.0；`ShowUninstallDone` 改为自动完成；新增 `SetUninstallFeedbackEnabled` / `GetUninstallFeedback` / `WaitMs`；问卷 HTTP 退役。
- **R4**：完成页 `chk_feedback` 默认勾选；正文只有引言 + footer，不含调查答案或联系方式。
- **R5**：构建期生成 URL/构建信息定义；URL 追加 `title` / `body`；footer 按 issue #137。
- **R6**：数据目录走现有 `dataDirs`；geekgeekrun 配置为 `$PROFILE\.geekgeekrun`。
- **R7**：主分支只放通用文案；产品分支覆盖“求职记录”。
- **R8**：更新卸载/钩子/运行中检查测试；删除问卷测试；新增预卸载与自动完成测试。
- **R9**：预卸载命令用 `CreateProcessW` 启动，`GetExitCodeProcess` + `WaitMs` 限时等待；命令自己完成 5 秒与 taskkill，安装器只在超时/失败时兜底 taskkill。
- **R10**：进程页复用 `AttachUninstallProgress` 的自动 Next 机制；`ShowUninstallDone` 只负责 100% 动画与完成页切换。

## Phase 1：Design & Contracts（已完成）

- [data-model.md](data-model.md)：保留选择、对话框、预卸载配置、占位过程页、反馈预填、URL 参数、阶段职责。
- [contracts/plugin-contract-delta.md](contracts/plugin-contract-delta.md)：3.0.0 变更与三个新导出。
- [contracts/nsis-integration-delta.md](contracts/nsis-integration-delta.md)：预卸载调用顺序、过程页自动完成、`un.FeedbackUrl`。
- [contracts/pre-uninstall.md](contracts/pre-uninstall.md)：预卸载配置、等待/超时/taskkill 语义。
- [contracts/skin-resources-delta.md](contracts/skin-resources-delta.md)：过程页/完成页控件与语言键。
- [contracts/product-config-delta.md](contracts/product-config-delta.md)：预卸载、反馈 URL、dataDirs、build-info。
- [quickstart.md](quickstart.md)：构建、手动走查、测试与排查。

## Implementation Approach

### User Story 1（P1）：取消保留前的二次确认

1. **语言资源**：`ui/skin/lang/*.xml` 改 `un.keep`，新增 `un.clear.*`、`un.feedback`；`installer/lang/*.nsh` 新增 `un.fb.*` 与 `un.stage.stop`。
2. **插件确认页**（`Pages.h`、`UninstallPages.cpp`）：
   - `ConfirmPage::OnNotify` 增加 `SELECTCHANGED` 分支：`chk_keep` 变为未勾选时恢复勾选并 `ShowDialog`。
   - 重入保护 `suppressKeepNotify_`；确认后 `Selected(false, true)`。
   - 对话框 `DialogSpec`：两段正文、按钮 `{确认, 取消}`、`defaultIndex = 1`、`cancelIndex = 1`。
3. **布局**：在 100% / 150% / 200% 检查新文案不裁切；英文文案按需缩短。

### User Story 2（P1）：确认清除后删除数据

1. **NSIS**：`un.stage.config` 的 `$KeepConfig == "0"` 分支不变；安装标记删除不变。
2. **产品配置**：`dataDirs` 增加 `$PROFILE\.geekgeekrun`（geekgeekrun 打包侧）；`build.ps1` 已负责生成宏。
3. **静默**：`un.onInit` 的 `$KeepConfig = "1"` 不变。
4. **测试**：演示构建继续用 `$LOCALAPPDATA\ABCD` 验证删除；产品配置构建验证 `~/.geekgeekrun`。

### User Story 4（P1）：卸载前停止产品

1. **产品配置**（`scripts/build.ps1`）：
   - `preUninstallArgs`（字符串）、`preUninstallTimeoutMs`（默认 60000）。
   - 生成 `PRODUCT_PRE_UNINSTALL_ARGS` / `_TIMEOUT_MS`；args 为空时不生成，预卸载步骤整体跳过。
   - 5 秒等待与主 taskkill 是产品 `--uninstall` 命令的内部行为，不是安装器配置。
2. **NSIS include**（`installer/include/PreUninstall.nsh`）：
   - `Function un.DuiStopProduct`：`!ifdef PRODUCT_PRE_UNINSTALL_ARGS` 内执行。
   - 用 `CreateProcessW`（`CREATE_NO_WINDOW`）启动 `"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_PRE_UNINSTALL_ARGS}`。
   - 用 `GetExitCodeProcess` + `WaitMs 100`（静默用 `Sleep 100`）循环等待，直到退出或 `PRODUCT_PRE_UNINSTALL_TIMEOUT_MS`。
   - 启动失败、超时或非 0 退出码时，用 `CreateProcessW` 运行 `taskkill.exe /F /IM "${PRODUCT_EXE}"` 兜底，再等待约 1s。
   - 退出码 0 视为命令已自行完成 5 秒 + taskkill；所有失败只写详情日志，不中止。
3. **流程顺序**（`installer/installer.nsi`）：
   - `un.onInit` 移除静默 `DuiRunningAppEnsureSilent`。
   - `un.ConfirmCreate` 移除 `DuiRunningAppPrompt`；保留钩子点 7 与“暂不卸载”逻辑。
   - `Section "Uninstall"` 开头：静默钩子点 7 → `${DuiUnStage} un.stage.stop` → `Call un.DuiStopProduct` → 静默 `DuiRunningAppEnsureSilent` / 交互 `DuiRunningAppPrompt` → 钩子点 8 → 删除阶段。
4. **插件**：新增 `WaitMs <ms>`（UI 线程，消息泵；静默空操作），供预卸载命令的限时等待使用。
5. **测试**：产品配置夹具设置 `preUninstallArgs: "--installer-request-quit"`（演示产品已支持）与较小的 timeout；启动产品后卸载，断言产品在删除前退出、卸载完成；另测命令挂起/超时后兜底 taskkill 仍继续。

### User Story 5（P2）：过程页占位插图 + 自动完成

1. **皮肤**（`ui/skin/un_progress.xml`）：
   - 删除 `GradientBar` 标题条、调查表单、`btn_next`。
   - 新增 402px hero 容器：`ScaledImage hero.jpg` + `GText un.progress.bye` + `RecycleIcon`（复用确认页资源）；状态栏 74px，与设计参考一致。
   - 保留 `ShimmerProgress`、`lbl_status`；页面总高 490。
   - 添加 `un.progress.bye` 语言键（“期待再见!” / “See you again!”）。
2. **插件**（`Pages.h`、`UninstallPages.cpp`、`App.cpp`）：
   - `UninstallProgressPage` 删除 `CollectSurvey`、`WaitForNext`、`btn_next` 逻辑；`Complete()` 不再解锁 Next。
   - `ShowUninstallDone`：`uprogress_->Complete()`（进度到 100% 并等显示完成）→ `Detach` → `done_->Enter()`；不等待用户、不发送问卷。
   - `AttachUninstallProgress` 的 `AdvanceTimer` 保持不变：NSIS 区段结束时自动按 NSIS Next，进入 `un.DoneCreate`。
   - 删除 `core/Survey`、`app/SurveyClient`、`App::Shutdown` 的 `survey::WaitForPending`。
3. **清理**：
   - 删除 `tests/unit/test_survey.cpp` 与 CMake 条目。
   - 删除 `ui/skin/lang/*.xml` 中的 `un.survey.*`、`un.reason.*`、`un.contact.*`、`un.next`、`a11y.memo`、`a11y.combo_contact`、`a11y.edit_contact`。
   - 删除 `GradientBarUI`（若确认无其它使用）。
   - `scripts/survey-listener.ps1` 仅保留给“没有 POST”的负向测试。
4. **测试**：更新 `Walk-ToProgress`、自动完成、无“下一步”、无问卷/无 POST；Hooks 测试去掉“下一步”；RunningApp 测试适配兜底对话框在过程页。

### User Story 3（P2）：完成页可选反馈

1. **契约 3.0.0**：
   - `SetUninstallFeedbackEnabled(bool)`：显示/隐藏 `chk_feedback`。
   - `DonePage::FeedbackWanted()`；`GetUninstallFeedback` 压 `1|0`。
   - `WaitMs`（见 US4）。
   - 不新增 `GetUninstallSurveyText`；问卷摘要随调查移除。
2. **皮肤**：`un_done.xml` 增加 `chk_feedback`；`DonePage::Enter` 重置为勾选。
3. **NSIS**：
   - `un.DoneCreate` 按契约顺序读取反馈，`Close` 前完成。
   - 只有 `"${UNINSTALL_FEEDBACK}" == "1"` 且 `$UninstallFeedback == "1"` 时才 `Call un.FeedbackUrl` 并打开。
   - `un.FeedbackUrl` 用 `UNINSTALL_DONE_SEP` 拼接 `os/version/product/title/body`；正文为引言 + footer。
   - 测试构建只在真正打开时写 `%TEMP%\abcd-uninstall-url.txt`。
4. **构建**：`build.ps1` 生成 `UNINSTALL_DONE_SEP`、`UNINSTALL_FEEDBACK`、`PRODUCT_BUILD`、`PRODUCT_COMMIT`。

## Dependencies & Ordering

```text
US1（对话框 + 文案）              ── 独立，可先交付
US2（数据删除）                   ── 依赖产品配置，代码基本无改动
US4（预卸载 + WaitMs）            ── 依赖契约 3.0.0；与 US5 共用 installer.nsi
US5（过程页 + 自动完成 + 删问卷） ── 依赖 US4 的 WaitMs（可选，但同一契约版本）
US3（反馈 + footer）              ── 依赖 US5 的完成页自动切换
```

- US1 / US2 可并行验证。
- US4 与 US5 都改 `installer.nsi` / `App.cpp` / 契约，建议按 US4 → US5 → US3 顺序落地，最后统一更新测试。
- 契约 3.0.0 一次到位，避免中间版本。

## Risks & Mitigations

| 风险 | 影响 | 缓解 |
|------|------|------|
| `--uninstall` 挂起 | 卸载卡住 | 默认 60s 超时；超时后安装器兜底 taskkill 并继续；测试覆盖 |
| 等待命令退出时窗口冻结 | 看起来像卡死 | 新增 `WaitMs` 消息泵；测试断言窗口可最小化/拖动 |
| taskkill 杀掉其它实例 | 用户其它会话/窗口被结束 | 这是需求要求的“再杀一次”；`/F /IM` 只按镜像名，不删数据；失败回落到运行中对话框 |
| 移除问卷破坏既有测试/契约 | 回归与契约不一致 | MAJOR 3.0.0；删除/改写问卷测试与文档；全套回归 |
| 运行中对话框移动位置 | 现有测试/UX 变化 | 取消行为不变；只改出现页面；更新 RunningApp 测试 |
| 占位页在 200% 下遮挡进度条 | 布局回归 | 复用确认页 hero 布局；DPI 截图 |
| 自动完成后用户来不及看 100% | 体验突兀 | `Complete()` 保留约 1.2s 的填充/扫光动画后再切换 |
| `build-info.json` 未接入 | footer 缺少构建号/提交 | 产品打包脚本注入；缺少时省略对应部分，不阻塞 |
| 产品配置未设置预卸载参数 | 旧行为保留 | 这是向后兼容的默认；geekgeekrun 发布检查清单确认 |

## Complexity Tracking

无违反 Constitution 的设计。MAJOR 契约升级由 `ShowUninstallDone` 语义变化与问卷移除直接导致，已记录在契约修订表。

## Agent Context

`CLAUDE.md` 的 plan 指针保持为 `specs/008-uninstaller-retention-feedback/plan.md`，并继续链到 007–001 的计划。
