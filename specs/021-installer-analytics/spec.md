# Feature Specification: 安装 / 卸载程序 GA4 埋点

**Feature Branch**: `geekgeekrun`

**Created**: 2026-12-19

**Status**: Draft

**Input**: User description: "GeekGeekRun 安装/卸载程序（NSIS Modern UI 与 NSIS Native UI）增加 gtag/GA4 埋点上报；client_id 与 node-machine-id 一致，公共参数与 App 的 getCommonParams() 一致，CI 构建阶段注入 measurement_id / api_secret。"

参考实现：[D:\repos\geekgeekrun\packages\ui\src\main\utils\gtag\index.ts]（标题文件）以及同目录的
`Analytics.ts`、`GtagPlugin.ts`；事件参数与时机契约见
[contracts/analytics-events.md](contracts/analytics-events.md)。

## Context

- 产品 App 使用 GA4 Measurement Protocol（`https://www.google-analytics.com/mp/collect`）上报事件，
  公共参数由 `getCommonParams()` 提供，`client_id` 由 `node-machine-id` 生成（Windows 上为
  `MachineGuid` 小写去空白后的 SHA-256）。
- 安装器由 NSIS + `DuiInstaller.dll`（C++/DuiLib 插件）构成，分为 Modern UI、原生 NSIS 兜底 UI 与
  静默模式；卸载器同样有 Modern UI 与原生 UI。安装器/卸载器不是 Electron/JS 环境，不能直接运行
  `gtag/index.ts`，需要在插件内实现协议等价的上报。
- 产品 CI（`.github/workflows/release-ui.yml`）在构建时通过仓库 secrets 注入
  `VITE_APP_GTAG_MEASUREMENT_ID` 与 `VITE_APP_GTAG_API_SECRET`，本地开发并不知道这两个值。
- 现有 12 个生命周期钩子（[003-lifecycle-hooks](../003-lifecycle-hooks/spec.md)）可以挂外部命令，
  但无法原生捕获协议窗口的“未勾选完就点接受/拒绝/接受”细节，也没有失败/取消回调，且外部进程同步等待
  会让上报与网络问题耦合；本特性采用插件内的专用上报实现，hooks 保持原职责。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 安装漏斗与协议交互埋点（Priority: P1）

产品团队希望在 Modern UI 安装程序中看到：安装器启动、协议被接受/拒绝/未读完就点击接受、安装成功、
安装失败、用户取消，以及对应的界面模式、安装范围、安装类型和干净安装选择。用户勾选完协议点击接受时，
即便还有条款未勾选，也能区分出“未读完就接受”的行为。

**Why this priority**: 协议与安装漏斗是本次埋点的核心价值，覆盖现代 UI 主流程。

**Independent Test**: 用注入测试 key 与本地 mock 端点的测试安装包走完 Modern UI 流程，分别制造未勾选
点击接受、拒绝、接受、完成、钩子中止失败和取消退出，核对请求事件名、顺序、公共参数与事件参数。

**Acceptance Scenarios**:

1. **Given** 已注入 `measurement_id` / `api_secret` 的测试构建，**When** 打开 Modern UI 安装程序，
   **Then** 收到一条 `installer_started`，`ui_mode=modern`，并带 `install_scope`、`install_type`。
2. **Given** 协议窗口已显示，**When** 用户在仍有条款未勾选时点击“我已经阅读…”，**Then** 收到
   `installer_agreement_read_not_finished`（含 `unchecked_count`）；全部勾选并点击接受后再收到
   `installer_agreement_accepted`。
3. **Given** 协议窗口已显示，**When** 用户点击“我不同意”/关闭/Esc，**Then** 只收到
   `installer_agreement_declined`；无论随后选择留在欢迎页还是确认退出，都不发 `installer_cancelled`。
4. **Given** 安装区段成功完成，**When** 离开安装区段进入完成页，**Then** 收到
   `installer_install_completed`，含 `clean_install` 与 `duration_msec`。
5. **Given** Modern 完成页已显示，**When** 用户点击“立刻启动”或“完成安装”，**Then** 收到
   `installer_finish_clicked`，`finish_action` 对应动作（`launch` / `finish`），`open_website`
   为点击时“访问项目主页”复选框状态（0/1）；点击 X / Esc / Alt+F4 或 `WM_CLOSE` 被忽略，不产生事件。
6. **Given** 安装区段因钩子或写入失败进入回滚，**When** `.onInstFailed` 执行，**Then** 收到
   `installer_install_failed`，带 `failure_reason` 与 `duration_msec`。
7. **Given** 预检发现操作系统/CPU/内存不满足要求，**When** 安装器按原行为提示（或静默退出码 3），
   **Then** 仍收到 `installer_started` 与 `installer_install_failed`，`failure_reason` 标明具体预检项。

---

### User Story 2 - 原生 NSIS UI 与静默模式同样覆盖（Priority: P1）

Modern UI 初始化失败或设置 `USE_NSIS_NATIVE_UI=1` 时使用原生向导；企业部署或自动化使用 `/S`。
两种场景必须使用同一套事件与参数，且 `ui_mode` 正确区分 `native` / `silent`。

**Why this priority**: 原生兜底与静默安装是真实存在的安装路径，不能出现埋点盲区或错误模式。

**Independent Test**: 分别用 `USE_NSIS_NATIVE_UI=1`、`ABCD_FORCE_UI_FAIL=1` 和 `/S` 构建/运行安装与
卸载，核对事件名、`ui_mode` 与协议事件缺失规则，并确认静默模式仍不打开浏览器或启动产品。

**Acceptance Scenarios**:

1. **Given** 原生 UI 安装，**When** 走完欢迎 → 目录 → 选项 → 安装完成并点击“完成(F)”，**Then**
   `installer_started` 与 `installer_install_completed` 的 `ui_mode=native`，且不出现任何协议事件；
   按下完成时收到 `installer_finish_clicked`：`finish_action` 为 `launch`（勾选“安装完成后启动”）或
   `finish`（未勾选），`open_website` 为“访问项目首页”复选框状态（0/1）。
2. **Given** 原生 UI 在欢迎/目录/选项页取消并确认退出，**When** 安装器退出，**Then** 收到
   `installer_cancelled`，`ui_mode=native`、`cancel_stage` 对应页面。
3. **Given** 静默安装 `/S`，**When** 安装成功或失败，**Then** 收到
   `installer_started`（`ui_mode=silent`）及 `installer_install_completed` 或
   `installer_install_failed`；不出现协议/取消事件，不打开浏览器、不启动产品。
4. **Given** 静默卸载 `/S`，**When** 卸载成功，**Then** 收到 `uninstaller_completed`
   （`ui_mode=silent`，默认 `clean_uninstall=0`），不打开反馈网页；无完成页交互事件。

---

### User Story 3 - 卸载程序事件（Priority: P1）

产品团队希望在 Modern UI 与原生 UI 卸载中看到卸载完成、点击反馈链接、选择清除配置；静默卸载至少
能看到卸载完成。

**Why this priority**: 与安装对称，覆盖卸载留存/清除配置与卸载调查转化。

**Independent Test**: 分别在 Modern UI 与原生 UI 卸载中保留配置、清除配置、点击/不点击反馈复选框，
核对事件与参数；静默卸载核对 `uninstaller_completed`。

**Acceptance Scenarios**:

1. **Given** Modern 或原生 UI 卸载完成页出现，**When** 用户点击显式关闭/完成按钮（Modern“关闭(C)” /
   Native“完成(F)”），**Then** 收到 `uninstaller_feedback_clicked`（`ui_mode` 对应模式），
   `feedback_checked` 为点击时“反馈卸载原因”复选框状态（0/1）；为 1 时打开反馈链接，为 0 时只退出。
2. **Given** 用户在卸载确认页取消勾选保留配置并确认，**When** 卸载清理配置并完成，**Then** 先收到
   `uninstaller_cleared_config`（`clean_uninstall=1`），再收到 `uninstaller_completed`（`clean_uninstall=1`）。
3. **Given** 用户保留配置，**When** 卸载完成且不勾选反馈并点击关闭/完成，**Then** 收到
   `uninstaller_completed`（`clean_uninstall=0`）和 `uninstaller_feedback_clicked`
   （`feedback_checked=0`），不出现 `uninstaller_cleared_config`，不打开反馈链接。

---

### User Story 4 - CI 注入密钥与本地无密钥构建（Priority: P1）

密钥不提交仓库、本地开发者也不知道；CI 发布构建准备 `VITE_APP_GTAG_*` 环境变量，打包脚本自动注入
安装器；本地/演示构建没有密钥时自动关闭上报，不报错、不发请求、不出现占位符。

**Why this priority**: 密钥安全与可重复构建是集成前提，决定能否合入发布流水线。

**Independent Test**: 不设置环境变量构建并运行安装器，确认无网络请求且构建通过；仅设置其中一个变量
构建时确认构建失败；设置两个 dummy 值与本地 mock 时确认请求带正确 query 与 JSON。

**Acceptance Scenarios**:

1. **Given** 两个环境变量都为空/未设置，**When** 运行 `build.ps1` 或
   `build-nsis-installer.ps1` 并安装，**Then** 构建成功，安装/卸载不发起 gtag 请求。
2. **Given** 只设置 `VITE_APP_GTAG_MEASUREMENT_ID` 或只设置 `VITE_APP_GTAG_API_SECRET`，**When**
   打包，**Then** 打包脚本报错中止，不生成缺少配置的安装包。
3. **Given** CI 环境同时设置两个变量，**When** 打包，**Then** 密钥只进入构建期生成文件/安装包，
   不写入仓库文件、不打印到构建日志，安装器请求使用该 measurement_id/api_secret。
4. **Given** 测试构建设置 `DUI_GTAG_ENDPOINT` 指向本地 mock HTTP 服务，**When** 运行安装/卸载，
   **Then** mock 收到符合契约的 POST，且测试构建外（生产构建）忽略该环境变量。

---

### Edge Cases

- **MachineGuid 读取失败**：跳过本次全部事件，不影响安装/卸载；不得用随机 UUID 代替 `client_id`。
- **网络不可用/超时/HTTP 非 2xx**：安装/卸载正常完成，不显示错误、不重试、不写临时队列文件。
- **预检失败**：必须上报，`failure_reason` 为 `preflight_os` / `preflight_cpu` / `preflight_ram`（多项按固定顺序用 `+` 连接）；原有提示框、语言、退出码 3 与静默无提示行为不变。
- **协议被首次运行标记跳过**：不触发 `accepted` / `declined` / `read_not_finished`。
- **拒绝后留在欢迎页再次尝试**：每次拒绝与每次未勾选点击按发生次数上报；最终接受再上报 accepted。
- **安装失败 vs 用户取消**：内部失败/回滚或预检失败记 `installer_install_failed`；用户主动取消记
  `installer_cancelled`，同一路径不得两者重复；协议拒绝只记 `installer_agreement_declined`，不记
  `installer_cancelled`。
- **完成页右上角关闭**：Modern 安装完成页与卸载完成页的标题栏关闭按钮已禁用，X / Esc / Alt+F4 / `WM_CLOSE`
  被忽略；安装成功事件已在安装区段结束时上报，不依赖完成页按钮；不触发 `installer_finish_clicked` /
  `uninstaller_feedback_clicked`。用户只能通过显式按钮（Modern 卸载完成页也支持默认 Enter）完成交互。
- **原生 UI 与静默模式**：没有协议页；不得伪造协议事件；`install_scope` 取最终范围映射
  `user→current`、`machine→all`。Native 安装完成页只有“完成(F)”按钮，“安装完成后启动(L)”复选框状态
  映射为 `finish_action=launch/finish`；静默模式没有完成页动作事件。
- **`read_not_finished` 点击次数**：同一协议窗口内每次点击未勾选完的接受都上报一次。
- **卸载提示反馈但产品未配置 URL（`UNINSTALL_FEEDBACK=0`）**：不显示复选框；关闭/完成动作仍触发
  `uninstaller_feedback_clicked`，但 `feedback_checked=0`，不打开链接。
- **静默卸载不清配置**：默认 `$KeepConfig=1`，只上报 `uninstaller_completed`，
  `clean_uninstall=0`。

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: 构建期配置 MUST 复用 `VITE_APP_GTAG_MEASUREMENT_ID` / `VITE_APP_GTAG_API_SECRET`：
  两者同时非空时启用上报；同时为空/未设置时关闭上报；仅一个非空时打包 MUST 失败并给出原因。
  密钥 MUST NOT 提交到仓库或打印到日志。
- **FR-002**: 上报 MUST 使用 GA4 Measurement Protocol（`/mp/collect?measurement_id=...&api_secret=...`
  POST JSON，每个事件一次请求）；公共参数 MUST 与 `getCommonParams()` / `Analytics.fireEvent()` 一致：
  `app_version`、`app_build_hash`、`installer_version`、`installer_commit_hash`、`os_info`、`t`、`session_id`、`engagement_time_msec`，请求体顶层带
  `client_id`。
- **FR-003**: `client_id` MUST 与 `node-machine-id` 默认 `machineId()` 在 Windows 上的结果一致：读取
  64 位注册表视图 `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid`，去除首尾/内部空白、转小写后
  SHA-256 十六进制小写。`os_info` MUST 与 Node `os.type()`、`os.release()`、`os.arch()` 的实际值一致
  （`Windows_NT | <major>.<minor>.<build> | <arch>`）。
- **FR-004**: 事件名与触发时机 MUST 按 [contracts/analytics-events.md](contracts/analytics-events.md)
  实现：安装程序 8 个事件、卸载程序 3 个事件；事件参数使用契约中的类型与取值（`ui_mode`、
  `install_scope`、`install_type`、`clean_install`、`clean_uninstall`、`failure_reason`、`duration_msec`、
  `cancel_stage`、`unchecked_count`、`finish_action`、`open_website`、`feedback_checked`）。
- **FR-005**: Modern UI、原生 NSIS UI（`USE_NSIS_NATIVE_UI=1` 或现代 UI 初始化失败）与静默模式 MUST
  都支持上报，`ui_mode` MUST 准确为 `modern` / `native` / `silent`；静默模式 MUST 不产生协议/取消/完成页
  动作事件，且保持不打开浏览器、不启动产品的既有行为。
- **FR-006**: 协议交互事件 MUST 在 Modern 协议窗口实际展示时产生：未勾选完点击接受发
  `installer_agreement_read_not_finished`（含未勾选数量）；全部勾选接受发
  `installer_agreement_accepted`；拒绝/关闭/Esc 发 `installer_agreement_declined`。协议被跳过、原生 UI、
  静默模式 MUST NOT 发这些事件。
- **FR-007**: 安装完成事件 MUST 在安装区段成功结束时上报（覆盖静默与 UI，且不受完成页之后关闭方式影响）；
  完成页显式动作 MUST 上报 `installer_finish_clicked`：Modern 点击“立刻启动”为
  `finish_action=launch`、点击“完成安装”为 `finish_action=finish`；Native 点击“完成”时勾选“安装完成后启动”
  为 `finish_action=launch`、未勾选为 `finish`；两者均带点击时 `open_website`（0/1）。Modern 完成页
  X / Esc / Alt+F4 / `WM_CLOSE` 被忽略且不产事件；静默不产生该事件。安装失败 MUST 在
  `.onInstFailed` 回滚路径上报并带 `failure_reason`；预检失败 MUST 上报 `installer_install_failed`
  （并在失败前上报 `installer_started`），`failure_reason` 精确指出 `preflight_os` / `preflight_cpu` /
  `preflight_ram`（多项用 `+` 按固定顺序连接），原有提示框与退出码不变；用户主动取消 MUST 带
  `cancel_stage` 上报 `installer_cancelled`，且不能与失败事件重复；协议拒绝 MUST 只发
  `installer_agreement_declined`，不发 `installer_cancelled`。
- **FR-008**: 卸载事件 MUST 在 Modern 与原生 UI 下覆盖 `uninstaller_completed`、
  `uninstaller_feedback_clicked`、`uninstaller_cleared_config`（仅用户确认清除配置时，
  `clean_uninstall=1`）；`uninstaller_feedback_clicked` MUST 在 Modern“关闭(C)”按钮（或默认 Enter）与
  Native“完成(F)”按钮触发时上报，无论复选框状态均带 `feedback_checked`（0/1，未配置反馈时为 0）；
  仅 `feedback_checked=1` 且反馈启用时打开反馈链接；Modern 完成页 X / Esc / Alt+F4 / `WM_CLOSE`
  不触发。静默卸载 MUST 至少上报 `uninstaller_completed`。
- **FR-009**: 上报 MUST NOT 阻塞或影响安装/卸载主流程：短超时（连接/发送/接收均不超过 2 秒，总等待
  上限有界）、网络错误/非 2xx 静默忽略、不重试、不落盘临时文件；生产路径 MUST NOT 创建任何 `.url` /
  `.lnk` / HTML 文件。退出前可做有界 flush，但不得让用户长时间等待。
- **FR-010**: 未配置密钥的构建 MUST NOT 发起任何网络请求，且安装包不得包含可被误配置的占位符
  measurement_id/api_secret；模板演示构建无额外行为变化。
- **FR-011**: 所有事件 MUST NOT 包含 PII 或用户内容（用户名、安装路径 `$INSTDIR` / `install_dir`、设备名、
  邮箱、协议正文、职位数据等）；仅允许契约列出的版本/系统/流程/选择字段。安装路径 MUST NOT 出现在事件
  参数或 `failure_reason` 中。`api_secret` 随安装包分发属于已知限制，通过构建期注入与不写入源码仓库控制
  暴露面。
- **FR-012**: 实现 MUST 在插件契约中新增必要导出并遵循语义化版本（当前 3.5.0 → 3.6.0），同步更新
  `docs/plugin-contract.md` 与契约测试；不得破坏已有导出与调用顺序。
- **FR-013**: 测试 MUST 覆盖 Modern / Native / Silent 安装与卸载、协议三事件、失败/取消、清除配置、
  完成页按钮/复选框选择（Modern 立刻启动/完成安装与访问项目主页勾选、Native 立刻运行/访问项目首页勾选、
  卸载反馈勾选与未勾选）、无密钥构建、单密钥失败、本地 mock 请求内容与 `client_id`/公共参数真实值对齐；
  端到端测试 MUST 用实际构建的测试安装包运行，而不是只测 JSON 构造函数。
- **FR-014**: UI 体积增量 MUST 继续满足 Constitution 原则 III 的 3 MB 预算（含新增上报代码）；若不足，
  必须先优化现有资源或采用编译期裁剪并记录在 plan 的 Complexity Tracking 中，不能静默超标。

### Key Entities

- **AnalyticsConfig**：构建期注入的 `measurement_id`、`api_secret` 与运行时 `ui_mode` / 启用状态。
- **AnalyticsEvent**：事件名 + 事件参数 + 公共参数，最终序列化为 GA4 Measurement Protocol 请求。
- **ClientIdentity**：从 `MachineGuid` 派生的 `client_id`；与 App 端 `node-machine-id` 结果一致。
- **InstallFlowState**：`install_scope`（current/all）、`install_type`（fresh/upgrade）、`clean_install`、
  `start_tick`/`duration_msec`、失败原因与取消阶段。
- **UninstallFlowState**：`install_scope`、`clean_uninstall`、`duration_msec`、反馈勾选状态。

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 注入测试 key 构建后，Modern UI 完整安装产生 `installer_started` → 协议事件 →
  `installer_install_completed` → `installer_finish_clicked`，且全部公共参数与同机 Node
  `getCommonParams()` 实测值一致；`client_id` 与同机 `node-machine-id` 实测值一致。
- **SC-002**: 原生 UI 安装/卸载与静默安装/卸载都产生规定事件且 `ui_mode` 正确；静默模式不打开浏览器、
  不启动产品。
- **SC-003**: 协议未勾选完点击接受（每次点击）、拒绝、接受、安装失败、预检失败（含具体原因）、取消、
  完成页按钮与复选框组合（Modern/Native）、清除配置、反馈勾选/未勾选关闭各场景均能被测试精确断言，
  且不存在重复/错发事件（协议拒绝不伴随取消事件）。
- **SC-004**: 不设置密钥时构建成功且无任何 gtag 网络请求；仅缺一个变量时打包失败；密钥不进入源码
  仓库与日志。
- **SC-005**: 断网或 mock 端点超时情况下，安装/卸载在有时限内正常完成，无错误弹窗、无临时上报文件；
  `size-report.ps1` 体积预算 PASS。

## Assumptions

- `installer_agreement_read_not_finished` 按“每次点击接受且仍有未勾选条款”记录；同一窗口重复点击会
  多次触发。
- 协议被首次运行标记跳过时不产生 accepted/declined 事件，也不新增 `agreement_skipped` 事件。
- 静默安装/卸载按 `ui_mode=silent` 上报基础事件（`installer_started` / `installer_install_completed` /
  `installer_install_failed` / `uninstaller_completed`）；无完成页动作事件。
- `uninstaller_feedback_clicked` 记录卸载完成页点击关闭/完成动作，通过 `feedback_checked` 区分是否
  勾选反馈；Modern 的 Enter 默认动作与点击“关闭(C)”等同处理。
- 不实现离线重试队列、不持久化 client_id、不落盘任何上报文件；`api_secret` 保护级别与 App 现有做法一致。
- 本特性不改 12 个生命周期 hooks 的语义；上报实现独立于 hooks。

## Out of Scope

- 产品 App 端 gtag 重构或新增业务埋点。
- 修改协议页面文案、条款勾选交互或新增同意开关。
- 自建上报代理服务器 / 在 App 外新增请求签名机制。
- 蓝屏/断电/任务管理器强杀等进程被强制终止场景的上报。
- 卸载失败事件的独立埋点（当前仅要求卸载完成/配置清除/反馈点击）。
