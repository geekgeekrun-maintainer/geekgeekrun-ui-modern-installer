# Implementation Plan: 安装 / 卸载程序 GA4 埋点

**Branch**: `geekgeekrun` | **Date**: 2026-12-19 | **Spec**: [spec.md](spec.md)

**Input**: [spec.md](spec.md) 与 [contracts/analytics-events.md](contracts/analytics-events.md)

## Summary

- 在 `DuiInstaller.dll` 增加专用 GA4 Measurement Protocol 上报能力（WinHTTP POST，短超时，后台发送，
  退出前有界 flush）；不通过 hooks 启动外部脚本，保证协议、取消、失败等事件与 UI/NSIS 状态同源。
- 通过 CI 已注入的 `VITE_APP_GTAG_MEASUREMENT_ID` / `VITE_APP_GTAG_API_SECRET` 完成构建期配置；
  本地无密钥构建在编译期关闭上报，不出现占位符、不发请求；密钥不写入仓库、不打印。
- Modern UI、Native NSIS UI 与静默模式共用同一事件契约；协议三事件由插件内部发出，其余生命周期事件由
  NSIS 在对应状态点调用插件导出。
- 端到端测试用实际构建的测试安装包跑 Modern / Native / Silent 安装与卸载，对比同机 Node
  `getCommonParams()` 与 `node-machine-id` 的真实值，并通过本地 mock 断言请求体。

## 埋点事件契约

事件名称、触发时机、三类参数表（业务公共参数、安装包公共参数、各埋点细分参数）、`failure_reason`
枚举与事件顺序统一维护在 [contracts/analytics-events.md](contracts/analytics-events.md)，本 plan 不重复
表格；实现与测试以该契约为准。实现时需要特别注意：

- 业务公共参数（所有事件）：`client_id`（请求体顶层）+ `app_version`、`app_build_hash`、`installer_version`、`installer_commit_hash`、`os_info`、
  `t`、`session_id`、`engagement_time_msec`；`session_id` 由安装器/卸载器进程首次上报时生成，
  与 App 的 `Analytics.ts` 规则一致。
- 安装包公共参数：`ui_mode`、`install_scope`、`install_type` 按契约适用事件携带；`clean_install`
  仅出现在安装终态事件，`clean_uninstall` 仅出现在卸载事件，`duration_msec` 仅出现在终态/卸载交互事件。
- 事件细分参数：`unchecked_count`（`installer_agreement_read_not_finished`）、`failure_reason`
  （`installer_install_failed`）、`cancel_stage`（`installer_cancelled`）、`finish_action` +
  `open_website`（`installer_finish_clicked`）和 `feedback_checked`（`uninstaller_feedback_clicked`）。

## 技术决策

### D1：插件内实现上报，不用 hooks 承担埋点

- **Decision**：在 `DuiInstaller.dll` 增加 WinHTTP 上报与事件导出；协议事件由 `AgreementWindow` 内部
  触发，其余事件由 `installer.nsi` 调用导出。
- **Rationale**：协议接受/拒绝/未勾选完点击发生在插件窗口内部；失败、取消、静默与原生 UI 都需要读取
  NSIS 状态。hooks 没有协议内部回调、没有失败/取消事件、HookRunner 同步等待外部进程，且引入
  `HookRunner.dll` + 辅助程序会显著增加包体与复杂度。
- **Alternatives rejected**：
  - hooks + 外部脚本：同步阻塞、无法覆盖协议三事件与失败事件、包体更大。
  - 在 NSIS 直接用 `System::Call` WinHTTP：JSON 组装/UTF-8/异步/超时/会话管理在 NSIS 脚本中难维护，
    且协议事件仍需插件回调。
  - 纯 `ShellExecute`/浏览器上报：不可控且会打开页面，违背静默与无文件要求。

### D2：构建期密钥注入与编译期门控

链路：

1. CI（现有 `release-ui.yml` Windows job）环境已有：
   `VITE_APP_GTAG_MEASUREMENT_ID`、`VITE_APP_GTAG_API_SECRET`。
2. 产品仓 `packages/ui/scripts/build-nsis-installer.ps1` 读取这两个环境变量：
   - 都非空 → 加入临时 `productConfig`（`gtagMeasurementId` / `gtagApiSecret`）；
   - 都为空/未设置 → 不加入，构建关闭埋点；
   - 仅一个非空 → `throw` 中止打包。
   不把密钥打印到控制台；临时 config 位于 `%TEMP%` 并照常清理。
3. 模板仓 `scripts/build.ps1` 在 `identity` 中接收这两个字段，写入已有生成的
   `build/win32-release/product-defines.nsh`（UTF-8 BOM、`NsisStr` 转义）：
   `!define GTAG_MEASUREMENT_ID "..."`、`!define GTAG_API_SECRET "..."`。
   不通过 `/D...=` 命令行传递，避免出现在 makensis 命令行/日志。
4. `installer.nsi` 用 `!ifdef GTAG_MEASUREMENT_ID` 包裹所有上报调用；未定义时不编译任何调用，
   演示/本地构建行为与体积不变。
5. `InitAnalytics` 增加 `testHooks` 参数：只有 NSIS `TEST_HOOKS` 构建传 `1`，生产构建传 `0`；
   测试构建才响应 `DUI_GTAG_ENDPOINT` / `DUI_GTAG_RECORD` 环境变量。生产构建固定使用
   `https://www.google-analytics.com/mp/collect`，忽略端点覆盖，防止被环境变量劫持。

### D3：client_id 与公共参数对齐 App

- **client_id**：在插件内用 `RegOpenKeyExW(HKEY_LOCAL_MACHINE,
  L"SOFTWARE\\Microsoft\\Cryptography", 0, KEY_READ | KEY_WOW64_64KEY, ...)` 读取
  `MachineGuid`；去掉 `\r\n\t ` 等空白并转小写；用 Windows CNG（bcrypt）或 `Crypt*` 计算
  SHA-256，输出小写十六进制。与 `node-machine-id` 的 win32 路径
  （`REG.exe QUERY HKLM\SOFTWARE\Microsoft\Cryptography /v MachineGuid` → `split('REG_SZ')[1]`
  → 去空白/小写 → sha256 hex）逐字节一致。读取/哈希失败则本次禁用上报。
- **os_info**：安装器用 WinVer/架构检测生成 `${os.type()} | ${os.release()} | ${os.arch()}`
  等价值：
  - `Windows_NT`（Node `os.type()` 在 Windows 的固定值）；
  - `<major>.<minor>.<build>` 与 Node `os.release()` 一致（例如 `10.0.28000`）；
  - `x64` / `arm64` / `ia32` 与 Node `os.arch()` 语义一致（产品为 x64 构建时 x64 系统为 `x64`）。
  实现后用同机 Node/Electron 实际运行 `getCommonParams()` 对比验证，不靠手写样例。
- **app_version / app_build_hash**：使用已有产品配置 `PRODUCT_VERSION` / `PRODUCT_COMMIT`
  （来自 `build-info.json` 的 `version` / 完整 `buildHash`）。
- **installer_version / installer_commit_hash**：预编译发布包取 `prebuilt.json.installerVersion`（形如
  `ggr-installer-<YYYYMMDDHHmmss>`）与安装器仓库提交；源码/演示构建回退 `PRODUCT_VERSION` / 安装器 git HEAD。
  安装程序与卸载程序的所有事件都携带（契约 3.7.0）。
- **session_id / t / engagement_time_msec**：与 `Analytics.ts` 相同；`session_id` 为进程内首次上报
  的毫秒时间戳字符串，`engagement_time_msec=100`，`t` 为事件生成时的毫秒数字。

### D4：插件契约（3.5.0 → 3.6.0，只新增）

在 `DuiInstaller.dll` 新增导出（最终名称/参数以实现与 `docs/plugin-contract.md` 同步为准）：

| 导出 | 作用 | 输入/输出 |
|------|------|-----------|
| `InitAnalytics <measurementId> <apiSecret> <appVersion> <appBuildHash> <installerVersion> <installerCommitHash> <installType> <testHooks>` | 初始化配置、client_id、session_id、计时起点；`testHooks=1` 仅测试构建 | `ok` / `error`（缺任一配置或 MachineGuid 失败时 `error`，后续安全 no-op） |
| `SetAnalyticsMode <modern\|native\|silent>` | 设置/更新当前 `ui_mode`（Modern 初始化失败切 Native 时更新） | 无 |
| `TrackEvent <name> <params>` | 追加公共参数并排队发送一条事件；`<params>` 为 `key=value;key=value` 扁平列表，仅接受契约白名单键/数字/短枚举；`$INSTDIR` / `install_dir` / 任意路径、用户名等非白名单键必须拒绝 | `ok` / `error`；不阻塞 UI |
| `FlushAnalytics <timeoutMs>` | 在退出前等待队列中请求完成（有界，例如 ≤1500ms） | 无 |

- 插件内部维护一个工作线程与内存队列；`TrackEvent` 仅入队，不等待网络。退出路径调用
  `FlushAnalytics` 做有界等待；进程异常强杀/超时丢弃未发事件。
- 插件内部（`AgreementWindow`）直接调用同一内部 `TrackEvent` 实现，记录三个协议事件；
  `unchecked_count` 通过扩展协议页 `checkAgreement()` 返回值（或设置页面状态变量）获得，
  同步修改 `WebView2Pane` / `IePane` 的 `Check` 回调签名。
- 插件大小/依赖：只新增系统 `winhttp.lib` 导入（WinHTTP 是 Windows 组件），无运行库依赖；
  JSON 手工转义/固定模板，不引入第三方 JSON 库。

### D5：NSIS 侧事件挂载点

| 事件 | 挂载点 |
|------|--------|
| `installer_started` | Modern：`DuiOnGUIInit` 中 `Init` 成功后且首屏展示前（或 Welcome 首次显示）；Native：`NativeWelcomeShow` / 回退设置 `native` 后首次显示；Silent：Install 区段开头（预检通过后）；预检失败：在 `installer_install_failed` 前上报，`ui_mode` 取 `/S`→`silent`、`USE_NSIS_NATIVE_UI=1`→`native`、否则 `modern`。用变量防重复。 |
| `installer_install_completed` | Install 区段末尾（标记写入完成后、离开区段前），所有模式共用。 |
| `installer_finish_clicked` | Modern：`FinishCreate` 收到 `ShowFinish` 返回值后、执行网站/启动动作前，传 `finish_action`（`launch`/`finish`）与 `open_website`（`$2`）；Native：`NativeFinishLeave` 读取 `Run` / `ShowReadme` 复选框后、`DuiHookSetFinish`/`finish_closed` 之前，传 `finish_action` 与 `open_website`。Modern 完成页 X/Esc/Alt+F4 已禁用，不会进入本事件；静默不调用。 |
| `installer_install_failed` | `.onInstFailed` 回滚入口（设置 `failure_reason` 后上报）；或 `DuiPreflight` 判定失败后，在保留原提示框/退出码 3 行为的前提下上报 `preflight_os`/`preflight_cpu`/`preflight_ram`（多项 `+` 连接）。预检失败路径允许加载插件仅用于上报，不创建任何 UI 窗口，并调用 `FlushAnalytics`。 |
| `installer_cancelled` | Modern 欢迎页关闭/取消、Native `.onUserAbort` / 取消确认路径（欢迎/目录/选项/进度页）；记录 `cancel_stage`。**协议窗口拒绝只通过插件发 `installer_agreement_declined`，不走本事件**。 |
| `uninstaller_completed` | Uninstall 区段末尾（文件/注册表/配置清理完成后、到达完成页前），所有模式共用。 |
| `uninstaller_cleared_config` | Uninstall 区段 `$KeepConfig=0` 清理配置分支执行时（早于 completed）。 |
| `uninstaller_feedback_clicked` | Modern：`un.DoneCreate` 在 `DuiInstaller::Close` 前后、取得 `$UninstallFeedback` 后（用户已通过“关闭(C)”或默认 Enter 关闭完成页）上报并传 `feedback_checked`；Native：`un.NativeDoneLeave` 读取 `ShowReadme` 复选框写入 `$UninstallFeedback` 后、`DuiHook` 之前上报并传 `feedback_checked`。不依赖 `un.NativeDoneFeedback`（其仅在复选框勾选时由 MUI2 调用），保证未勾选也记录；Modern 右上角 X/Esc/Alt+F4 已禁用；静默不进入。 |
| 协议三事件 | 插件内 `AgreementWindow`：`Check` 返回 false → `read_not_finished`；返回 true 且窗口 Accepted → `accepted`；窗口 Declined → `declined`。仅在协议实际显示时。 |

- `installer_started` 的 `install_scope` 使用当前已确定的范围；`GetInstallScope` / 欢迎页选择完成后，
  完成/失败/取消事件使用最终范围。`install_type` 依据旧版本/已有安装检测（`LegacyFound` / 现有卸载项）
  映射 `upgrade` / `fresh`。`clean_install` 从 `$CleanInstall` 读取。
- 完成页动作映射与现有 `DuiHookSetFinish` 一致：Modern 点击“立刻启动”→ `finish_action=launch`，
  “完成安装”→ `finish`；Native 主按钮固定为“完成”，勾选“安装完成后启动(L)”→ `launch`，未勾选→
  `finish`；`open_website` 取点击时“访问项目主页/首页”复选框状态（0/1）；卸载
  `feedback_checked` 取点击时“反馈卸载原因”复选框状态（0/1；`UNINSTALL_FEEDBACK=0` 时为 0）。
- 超时丢失/网络失败不设置错误码、不改变安装结果；`FlushAnalytics` 在完成页动作/退出路径
  （成功/失败/取消/完成/完成页点击后）调用，且在测试中验证不会超过约定上限。

### D6：超时、并发与离线行为

- `WinHttpSetTimeouts`：解析 1000ms、连接 1000ms、发送 1000ms、接收 1000ms；单次请求失败即丢弃。
- 后台工作线程串行发送队列（保持事件顺序）；最多保留有限队列（例如 32 条，防止异常堆积）。
- 不重试、不落盘、不写注册表、不创建 `.url` / `.lnk` / HTML；退出时 `FlushAnalytics` 最多等待
  1500ms，保证安装器/卸载器退出不被网络问题长时间拖住。
- 静默安装/卸载同样只做有界 flush；若网络不可达，安装/卸载结果与耗时窗口可接受（测试验证）。

### D7：测试方案

1. **测试构建开关**：`tests/fixtures/product/analytics.json` 提供 dummy `measurement_id`/`api_secret`，
   `build.ps1 -TestHooks -ProductConfig ... -OutName setup-hooks-analytics.exe` 构建测试包；测试通过
   `DUI_GTAG_RECORD=<file>` 记录请求 URL 与 JSON body（`DUI_GTAG_ENDPOINT` 可指向本地 mock HTTP 服务）；
   生产构建 `testHooks=0`，忽略这两个变量。
2. **契约测试**：`tests/contract/` 新增 `analytics.nsi` 驱动 `InitAnalytics` /
   `SetAnalyticsMode` / `TrackEvent` / `FlushAnalytics`，验证请求 JSON、公共参数、参数合并、
   非法事件名/配置禁用、无密钥 no-op、`client_id` 算法。
3. **真实值对齐测试**：
   - 测试中调用 Node 运行 `node-machine-id` 同逻辑与 `os.type()/os.release()/os.arch()`，
     与安装器 mock 请求中的 `client_id`、`os_info` 逐字段比较；
   - 用产品 `build-info.json` 的 `version`/`buildHash` 对比 `app_version`/`app_build_hash`。
4. **端到端测试**（必须实际启动构建出的安装包，不是只测 C++ 单元）：
   - Modern UI：启动 → 未勾选点击接受/全部勾选接受 → 安装完成；另一用例协议拒绝（断言只有
     `installer_agreement_declined`，无论随后退出或留在欢迎页都没有 `installer_cancelled`）；
     另一用例让区段内钩子失败触发 `installer_install_failed`；另一用例欢迎页取消触发
     `installer_cancelled`。
   - Modern 完成页选择：分别以“立刻启动/完成安装” × “访问项目主页”勾选/未勾选四种组合点击按钮，
     核对 `installer_finish_clicked` 的 `finish_action`、`open_website` 与已有完成动作（打开网页/启动）
     一致；完成页 X/Esc/Alt+F4/WM_CLOSE 被忽略且无事件。
   - Native UI：`USE_NSIS_NATIVE_UI=1` 全流程；`ABCD_FORCE_UI_FAIL=1` 回退流程；核对
     `ui_mode=native`、无协议事件、原生取消事件；在安装完成页以“安装完成后启动”与“访问项目首页”
     复选框勾选/未勾选组合按下“完成(F)”，核对 `installer_finish_clicked` 的
     `finish_action`（勾选=launch，未勾选=finish）与 `open_website`（0/1）。
   - Silent：`/S` 安装成功、失败（预置失败条件），`/S` 卸载；核对 `ui_mode=silent`、无协议/取消/
     完成页动作事件，且不打开浏览器/不启动产品。
   - 预检失败：用 `ABCD_FAKE_WINVER` / `ABCD_FAKE_CPU` / `ABCD_FAKE_RAM_MB` 分别制造操作系统、CPU、
     内存及多项同时失败，核对 `installer_started` → `installer_install_failed`，`failure_reason` 为
     `preflight_os` / `preflight_cpu` / `preflight_ram`（多项 `+` 连接），原有提示与退出码 3 不变。
   - 卸载 Modern/Native：保留配置、清除配置、反馈复选框勾选/未勾选；Modern 点击“关闭(C)”（以及默认
     Enter）、Native 点击“完成(F)”；核对 `uninstaller_cleared_config`、`uninstaller_completed`、
     `uninstaller_feedback_clicked` 顺序与 `feedback_checked`（1/0）参数，且只有 `feedback_checked=1`
     才打开反馈链接。
   - 断网/超时：mock 服务延迟超过超时或关闭端口，安装/卸载仍成功且退出时间有界。
5. **构建配置测试**：无密钥构建通过且无请求；仅设一个变量时 `build-nsis-installer.ps1` 失败；
   断言密钥不出现在源码仓库/日志/未配置的安装包字符串中。
6. **体积与回归**：`size-report.ps1` 必须 PASS；既有 NativeUi / Uninstall / Contract 测试按影响范围
   回归；更新插件契约测试的版本断言（3.6.0）。

### D8：体积预算策略

当前快速测试包 UI 增量约 2.994 MB、慢速包约 2.995 MB（预算 3 MB），余量约 4–5 KB。新增 WinHTTP
客户端、JSON 与导出代码预计增加数 KB；实施顺序：

1. 先完成功能并用 `scripts/size-report.ps1` 实测；若超预算，优先无损/微损压缩现有
   `installer/assets/native-wizard.jpg`、`native-unwizard.jpg`（当前 q88 4:4:4）或降低其他非关键
   资源。
2. 若仍超出，评估将上报代码做成编译期产品构建专属（模板演示构建不带），并在 Complexity Tracking
   记录残余超标情况与理由，不得静默放宽 3 MB 门禁。

## Technical Context

**Language/Version**: C++17（`DuiInstaller.dll`，MSVC 2022 x86，`/MT`），NSIS 3.x Unicode，
PowerShell 5.1/7 构建脚本。

**Primary Dependencies**: Windows 系统 `winhttp.lib`（WinHTTP）、CNG/`advapi32`（`MachineGuid` 读取与
SHA-256）、现有 DuiLib 插件框架；无新增第三方库/运行库。

**Testing**: Pester 6.2（pwsh），既有 `NativeUi.Tests.ps1` / `Uninstall.Tests.ps1` /
`Contract.Tests.ps1`；新增本地 mock HTTP 服务（PowerShell `HttpListener` 或现有测试辅助）与 Node
真实值对照脚本。

**Target Platform**: Windows 10 1507+ / Windows 11 x64；产品打包（`-ProductConfig`）与模板演示构建均兼容。

**Constraints**: UI 增量 ≤ 3 MB；单文件安装包；静默模式不得显示 UI/打开浏览器/启动产品；网络失败不
影响安装；构建期密钥不落仓库/日志；预检失败保留原提示框/语言/退出码 3，仅额外做无窗口上报。

**Scale/Scope**: 11 个事件、Modern/Native/Silent 三条路径；不改变现有页面布局
（协议页仅增加内部未勾选数量返回值）。

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 分析上报由插件承载，仅传输事件，不写文件/注册表、不改变安装逻辑；静默/预检失败路径不显示 UI，仅加载插件调用 analytics 导出做网络上报，不创建窗口 | ✅（需更新静默/预检测试注释：当前静默安装已因运行中检测加载插件，预检失败仅新增无窗口 analytics 调用） |
| II. 稳定的插件契约 | 新增导出，语义化版本 3.5.0 → 3.6.0，同步文档与契约测试 | ✅ |
| III. 零运行时依赖与体积预算 | 只使用系统 WinHTTP/CNG，无运行库；需要实测并控制 ≤3 MB，超预算按 D8 优化/记录 | ⚠️ 计划内风险，需实测验证 |
| IV. 可访问性/现代化 | 不修改现有控件与键盘操作；仅新增内部事件与页面未勾选数量返回 | ✅ |
| V. 可重复构建与自动化验证 | CI 环境变量注入、无密钥可构建；契约 + 端到端 + 真实值对齐测试 | ✅ |
| VI. HiDPI | 不涉及界面布局变化 | ✅ |
| VII. 简单优先 | 复用现有插件与 NSIS 状态点，不引入第三方库/离线队列/临时文件 | ✅ |

## Project Structure

### Documentation (this feature)

```text
specs/021-installer-analytics/
├── spec.md
├── plan.md
└── contracts/
    └── analytics-events.md
```

### Source Code (repository root)

```text
ui/src/plugin/exports.cpp           # InitAnalytics / SetAnalyticsMode / TrackEvent / FlushAnalytics
ui/src/plugin/Analytics.*           # 建议新文件：client_id、队列、WinHTTP、JSON 构造
ui/src/plugin/DuiInstaller.def      # 新增导出
ui/src/app/AgreementWindow.cpp      # 协议 accepted/declined/read_not_finished 上报
ui/src/app/WebPane.h, WebView2Pane.cpp, IePane.cpp, agreement/page.html  # 返回未勾选数量
installer/installer.nsi             # 安装/卸载事件挂载点、编译期 GTAG 门控、flush
installer/include/Preflight.nsh     # 暴露预检失败原因（preflight_os/cpu/ram），保持提示与退出码不变
scripts/build.ps1                   # 读取产品配置字段、生成 GTAG define、TestHooks 插件开关
docs/plugin-contract.md             # 契约 3.6.0
tests/contract/analytics.nsi, Contract.Tests.ps1
tests/smoke/Analytics.Tests.ps1     # Modern/Native/Silent 端到端 + mock + 真实值对照
```

产品仓库（geekgeekrun）侧（实现阶段联动）：

```text
packages/ui/scripts/build-nsis-installer.ps1  # 读取并校验 VITE_APP_GTAG_*，写入临时 productConfig
packages/ui/scripts/nsis-product.json         # 可选说明/字段；不存真实密钥
.github/workflows/release-ui.yml              # 已有 env；实现时确认安装器打包步骤继承这两个变量
```

## Risks & Mitigations

- **UI 体积超 3 MB**：现有余量约 4–5 KB。先实测，必要时压缩现有 JPEG 或编译期裁剪；不得静默超标。
- **GA4 不可达/超时**：中国网络环境可能无法访问 Google Analytics；严格超时、无重试、有界 flush，
  测试覆盖关闭端口/延迟响应。
- **`api_secret` 随包暴露**：与 App 现有 MP 实现同级别风险；不提交源码、不打印日志；后续可改为自有代理。
- **协议页 `Check` 签名变化**：WebView2 与 IE 两条实现与现有协议测试都要同步更新；页面脚本返回值
  保持兼容（失败时仍返回 false 或数量对象），避免影响既有 004/014 行为。
- **静默模式插件加载**：静默安装当前已因运行中检测加载插件；静默卸载新增上报可能首次加载插件，
  需在 Silent.Tests 中确认无窗口/无额外用户可见行为，并更新必要的插件列表断言。
- **事件与流程时序**：`installer_install_completed` 放在区段末尾而非完成页之后，避免窗口关闭方式
  影响；`installer_finish_clicked` 在完成页显式按钮点击后、执行网站/启动前上报；`uninstaller_completed`
  同样在区段末尾，保证 `uninstaller_cleared_config` 在前、`uninstaller_feedback_clicked` 在完成页点击时
  最后到达（且未勾选反馈也上报 `feedback_checked=0`）。
- **预检失败上报与“UI 插件不加载”约定**：预检失败目前发生在插件加载前；为上报具体原因，失败路径需要加载
  `DuiInstaller.dll` 仅调用 analytics 导出并 `FlushAnalytics`（不创建窗口、不改变语言/提示框/退出码 3），
  同时保持预检逻辑本身不依赖 UI 初始化。需要更新 Preflight/Silent 测试注释与断言，确认无 UI 窗口与行为变化。

## Complexity Tracking

| Violation / Risk | Why Needed | Simpler Alternative Rejected Because |
|-------------------|------------|--------------------------------------|
| 新增插件导出与 WinHTTP 客户端（体积/契约增长） | 需要覆盖协议窗口内部事件、失败/取消、Modern/Native/Silent 全路径 | hooks + 外部脚本无法捕获协议事件与失败事件且同步阻塞；NSIS 脚本内 WinHTTP/JSON 难维护 |
| 若实测超出 3 MB 预算 | 需要保留插件上报能力 | 只能先压缩现有全彩插图或在模板构建编译期裁剪；不得放宽门禁 |

## Rollout / Validation Checklist (实现后)

1. 补产品配置注入与模板 `build.ps1` define；无密钥构建与单密钥失败测试。
2. 完成插件 Analytics 模块、协议页数量返回与导出；预检失败原因采集/上报（`preflight_os`/`cpu`/`ram`）；
   契约测试（3.6.0）。
3. 挂载 NSIS 事件点并跑 `NativeUi.Tests.ps1`、`Uninstall.Tests.ps1`、`Preflight.Tests.ps1`、新增
   `Analytics.Tests.ps1`；在同机运行 Node 真实值对照。
4. `scripts/build.ps1 -TestHooks -Sign -SkipTests` 与慢速包确认 `size-report.ps1` PASS。
5. 产品仓执行 `build-nsis-installer.ps1`（CI 注入或本地 dummy + mock 验证配置读取），产物复核；
   若需要，再单独提交产品仓与模板仓。
