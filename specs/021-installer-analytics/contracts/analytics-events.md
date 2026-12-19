# 埋点事件契约（安装 / 卸载程序）

本契约定义安装程序与卸载程序上报 GA4 事件的传输格式、业务公共参数、安装包公共参数、各埋点细分参数
与事件时机。实现完成后，`docs/plugin-contract.md` 与相关测试必须同步引用本契约。

## 1. 传输

- 端点：`https://www.google-analytics.com/mp/collect?measurement_id=<measurement_id>&api_secret=<api_secret>`
- 方法：`POST`，`Content-Type: application/json; charset=utf-8`
- 请求体：

```json
{
  "client_id": "<sha256-hex>",
  "events": [
    {
      "name": "installer_install_completed",
      "params": {
        "app_version": "0.17.5",
        "app_build_hash": "50c291029ac809820f45cf4e9d78622bfd1e6488",
        "installer_version": "ggr-installer-20261219194500",
        "installer_commit_hash": "7898ec51bfc755f2d97344e101a29e51823fc294",
        "os_info": "Windows_NT | 10.0.28000 | x64",
        "t": 1794666115197,
        "session_id": "1794666115000",
        "engagement_time_msec": 100,
        "ui_mode": "modern",
        "install_scope": "current",
        "install_type": "fresh",
        "clean_install": 0,
        "duration_msec": 8234
      }
    }
  ]
}
```

- 每个事件单独一次 POST（与应用 `Analytics.fireEvent` 一致）。
- 响应状态与正文忽略；不重试、不落盘缓存、不因网络失败阻塞安装/卸载。
- `measurement_id` 与 `api_secret` 由 CI 构建期注入，安装包内不出现未配置的占位符。

## 2. 业务公共参数

与 `packages/ui/src/main/utils/gtag/index.ts` 的 `getCommonParams()` 和 `Analytics.ts` 的
`fireEvent()` 保持一致，**所有事件都携带**。

| 参数 | 类型 | 值/来源 | 说明 |
|------|------|---------|------|
| `client_id` | string | `SHA-256(lowercase(trim(MachineGuid)))` 小写十六进制 | 与 `node-machine-id` 默认 `machineId()` 一致；位于请求体顶层，不在 `events[].params` 中 |
| `app_version` | string | 产品配置的版本，即 `build-info.json.version` | 如 `0.17.5` |
| `app_build_hash` | string | 产品配置的完整 `buildHash` | 完整 40 位 commit hash |
| `installer_version` | string | 安装包发布版本：预编译发布包取 `prebuilt.json.installerVersion`；源码/演示构建回退 `PRODUCT_VERSION` | 如 `ggr-installer-20261219194500` |
| `installer_commit_hash` | string | 安装器构建提交：预编译发布包取 `prebuilt.json.installerCommit` / `gitCommit`，源码构建取安装器仓库 git HEAD；无法取得时回退 `PRODUCT_COMMIT` | 完整 40 位 commit hash |
| `os_info` | string | `${os.type()} \| ${os.release()} \| ${os.arch()}` | 如 `Windows_NT \| 10.0.28000 \| x64` |
| `t` | number | 事件生成时的 Unix 毫秒时间戳 | 每个事件不同 |
| `session_id` | string | 本次安装器/卸载器进程首次生成事件时的毫秒时间戳字符串 | 同一进程内所有事件共用，用来串联同一轮流程；与 App 的 `Analytics.ts` 生成方式一致 |
| `engagement_time_msec` | number | 固定 `100` | 与 `Analytics.ts` 默认值一致 |

`client_id` 读取 `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid` 时必须使用 64 位注册表视图
（安装器是 32 位进程，需要 `KEY_WOW64_64KEY`），与 64 位 Node/Electron 的 `node-machine-id` 结果一致。
读取失败、值为空或哈希失败时，本次运行不上报任何事件（不生成替代 ID）。

## 3. 安装包公共参数

安装器/卸载器流程上下文，按适用事件携带。

| 参数 | 取值 | 适用事件 | 说明 |
|------|------|----------|------|
| `ui_mode` | `modern` / `native` / `silent` | 所有事件 | `/S` 时一定为 `silent`；原生环境变量或 Modern 初始化失败为 `native`；预检失败时按 `/S` → `silent`、`USE_NSIS_NATIVE_UI=1` → `native`、否则 `modern` |
| `install_scope` | `current` / `all` | 所有安装与卸载事件 | NSIS `user → current`、`machine → all`；`installer_started` 为当时范围，终态事件和卸载事件为最终范围 |
| `install_type` | `fresh` / `upgrade` | 所有安装事件 | 检测到旧安装/旧版本为 `upgrade`，否则 `fresh` |
| `clean_install` | `0` / `1` | 仅 `installer_install_completed`、`installer_install_failed`、`installer_cancelled` | 勾选干净安装并确认删除为 `1`；其余（含静默默认）为 `0` |
| `clean_uninstall` | `0` / `1` | 仅 `uninstaller_completed`、`uninstaller_feedback_clicked`、`uninstaller_cleared_config` | 用户取消勾选保留配置并确认清除为 `1`；静默卸载保留配置为 `0`；`uninstaller_cleared_config` 恒为 `1` |
| `duration_msec` | number | 安装终态三事件（completed / failed / cancelled）；全部卸载事件 | 安装从 `installer_started` 起算；卸载从 `un.onInit` 起算 |

## 4. 各埋点细分参数

所有埋点都带 §2 业务公共参数，并按 §3 规则带适用的安装包公共参数；下表只列事件细分参数。

| 埋点名称 | 触发时机 | 细分参数 | 备注 |
|----------|----------|----------|------|
| `installer_started` | 安装器进入首个可见界面时（Modern 欢迎页就绪 / Native 欢迎页显示）；静默为 Install 区段开始（预检通过后）；预检失败时为上报失败前 | — | 每次安装进程最多一次；预检失败时在 `installer_install_failed` 前上报 |
| `installer_agreement_accepted` | Modern 协议窗口显示后，全部条款已勾选并点击接受，窗口返回 Accepted | — | 协议因首次运行标记而跳过时不触发；Native / 静默不触发 |
| `installer_agreement_declined` | Modern 协议窗口返回 Declined（我不同意 / 关闭 / Esc / Alt+D） | — | 每次拒绝动作记录一次；无论随后确认退出还是选择“否”留在欢迎页，**只发本事件，不触发 `installer_cancelled`** |
| `installer_agreement_read_not_finished` | Modern 协议窗口已就绪，用户点击接受但仍有条款未勾选（`checkAgreement()` 返回 false） | `unchecked_count`（number，未勾选条款数） | 每次此类点击记录一次；页面未就绪导致的忽略点击不记录 |
| `installer_install_completed` | 安装区段完成全部文件、注册表、快捷方式与标记写入，离开安装区段前；静默同样触发 | — | 每次安装进程最多一次；与完成页按钮是否点击无关 |
| `installer_finish_clicked` | 用户点击安装完成页的显式动作时：Modern 点击“立刻启动(L)”或“完成安装(F)”；Native 点击“完成(F)”按钮 | `finish_action`（`launch` / `finish`）、`open_website`（`0` / `1`） | 每次安装进程最多一次；Modern 的 `finish_action` 对应点击按钮（立刻启动→`launch`，完成安装→`finish`）；Native 按钮固定为“完成”，`finish_action=launch` 表示勾选“安装完成后启动(L)”，`finish` 表示未勾选；`open_website` 是点击时“访问项目主页/首页”复选框状态；静默无完成页不触发；Modern 完成页右上角 X / Esc / Alt+F4 已禁用，不触发本事件；Native 仅在按下“完成(F)”时触发 |
| `installer_install_failed` | 安装区段失败并进入 `.onInstFailed` 回滚；或预检不满足最低系统要求 | `failure_reason`（string，见 §5） | 每次安装进程最多一次；预检失败时 `clean_install=0`，且仍保持原有提示框 / 退出码 3 / 静默无提示行为 |
| `installer_cancelled` | 用户在安装完成前主动取消/关闭并确认退出（Modern 欢迎页关闭/取消、Native 欢迎页/目录页/选项页/进度页取消或关闭确认） | `cancel_stage`：`welcome` / `directory` / `options` / `progress` | 静默无用户取消入口，不触发；安装失败不算取消；**协议窗口拒绝不走本事件，只发 `installer_agreement_declined`** |
| `uninstaller_completed` | 卸载区段完成文件、注册表与配置清理后，离开卸载区段前；静默同样触发 | — | 每次卸载进程最多一次；`install_scope` 取安装记录的范围 |
| `uninstaller_feedback_clicked` | 卸载完成页用户点击显式关闭/完成动作时：Modern 点击“关闭(C)”按钮（或默认 Enter）；Native 点击“完成(F)”按钮 | `feedback_checked`（`0` / `1`） | 每个卸载进程最多一次；`feedback_checked` 是点击时“反馈卸载原因”复选框状态（`UNINSTALL_FEEDBACK=0` 隐藏时为 `0`）；只有 `feedback_checked=1` 且反馈启用时才打开反馈链接，`0` 时只退出；静默无完成页不触发；Modern 完成页右上角 X / Esc / Alt+F4 已禁用，不触发本事件；Native 仅在按下“完成(F)”时触发 |
| `uninstaller_cleared_config` | 用户取消勾选“保留所有程序配置、职位数据及缓存”并确认，卸载区段执行配置清理时 | —（`clean_uninstall` 恒为 `1`） | 早于同一次运行的 `uninstaller_completed`；静默默认保留配置，不触发；即使配置目录不存在也按用户选择记录一次 |

### 4.1 界面模式判定

- `silent`：`/S` 静默安装或静默卸载，优先级最高；即使设置了 `USE_NSIS_NATIVE_UI=1` 仍为 `silent`。
- `native`：未静默，且因 `USE_NSIS_NATIVE_UI=1`、测试注入或现代 UI 初始化失败而使用 MUI2 原生页面。
- `modern`：未静默，且现代 UI 初始化成功并实际显示。

### 4.2 事件顺序与规则

- Modern 安装正常完成：`installer_started` → `installer_agreement_accepted` →
  `installer_install_completed` → `installer_finish_clicked`（用户点击完成页显式动作时）。
- Modern 协议未勾选完就点接受：`installer_started` → `installer_agreement_read_not_finished` →
  `installer_agreement_accepted` → `installer_install_completed` → `installer_finish_clicked`。
- 协议拒绝：`installer_started` → `installer_agreement_declined`（无论之后确认退出还是留在欢迎页，
  都不触发 `installer_cancelled`）；拒绝后选择“否”且最终接受：… → `installer_agreement_declined` →
  `installer_agreement_accepted`。
- Native 安装：`installer_started` → `installer_install_completed` → `installer_finish_clicked`（无协议事件）。
- 静默安装：`installer_started` → `installer_install_completed` 或 `installer_install_failed`（无完成页动作事件）。
- 预检失败（UI 或静默）：`installer_started` → `installer_install_failed`，`failure_reason` 为
  `preflight_os` / `preflight_cpu` / `preflight_ram`（多项不满足按固定顺序用 `+` 连接，如
  `preflight_os+preflight_cpu`）。
- Modern/Native 卸载：`uninstaller_cleared_config`（仅选择不保留时）→ `uninstaller_completed`
  → `uninstaller_feedback_clicked`（完成页点击关闭/完成时，带 `feedback_checked`）。
- 静默卸载：只发 `uninstaller_completed`（`clean_uninstall=0`）。
- 协议三事件只在 Modern 协议窗口实际显示时产生；协议跳过（首次运行标记已存在）、Native UI、静默模式
  均不产生；静默模式无取消与完成页动作事件。
- Modern UI 的安装完成页与卸载完成页标题栏关闭按钮已禁用：点击 X、Esc、Alt+F4 或收到 `WM_CLOSE` 不会
  关闭页面，也不会产生 `installer_finish_clicked` / `uninstaller_feedback_clicked`，用户必须点击显式
  完成/关闭按钮（或 Modern 卸载完成页的默认 Enter）。Native UI 的上述事件只在显式点击“完成(F)”时产生。

## 5. `failure_reason` 枚举

安装失败事件使用稳定的英文小写代码，不包含用户路径或错误原文：

| 值 | 含义 |
|----|------|
| `preflight_os` | 操作系统低于 Windows 10 1507 |
| `preflight_cpu` | 处理器不满足 x64 / ARM64+x64 模拟要求 |
| `preflight_ram` | 物理内存低于 1 GB |
| `hook_abort` | 生命周期钩子要求中止或钩子失败策略为中止 |
| `hook_timeout` | 生命周期钩子超时 |
| `preclean_failed` | 安装前清理/墓碑重命名失败 |
| `extract_failed` | 文件复制/解压写入失败 |
| `registry_failed` | 注册表写入失败 |
| `rollback` | 进入回滚流程且无法归入以上更具体原因 |
| `unknown` | 未匹配到具体原因的安装失败 |

预检多项同时不满足时，按 `preflight_os`、`preflight_cpu`、`preflight_ram` 的固定顺序用 `+`
连接（例如 `preflight_os+preflight_ram`）。实现时优先使用钩子状态/失败阶段已有变量填充；无法判断时用
`unknown`。参数值保持短字符串（GA4 参数值上限 100 字符）。

## 6. 测试钩子与隐私要求

- 生产构建固定使用 Google Analytics 端点；测试构建（`TEST_HOOKS`）通过 `InitAnalytics` 的 `testHooks=1` 允许
  `DUI_GTAG_ENDPOINT`（本地 mock）或 `DUI_GTAG_RECORD`（记录请求 URL 与 JSON body）替代真实网络。
- 生产路径不得创建 `.url`、`.lnk`、HTML 或任何临时上报文件；断网/超时直接丢弃。
- 不上报用户名、安装路径、设备名、协议正文、邮箱、职位数据或任何用户输入内容；只上报本契约列出的
  版本、系统、流程与选择字段。
- 安装程序与卸载程序的所有事件都携带 `installer_version` 与 `installer_commit_hash`，由安装包构建期
  从预编译包元数据 / `installer-release.json` / 安装器仓库提交注入（插件契约 3.7.0 起）。
- 安装路径（`$INSTDIR`、`install_dir`、用户选择的安装目录或其父目录）MUST NOT 出现在任何事件名、参数值
  或 `failure_reason` 中；失败原因只使用 §5 的固定枚举代码，不拼接路径或错误原文。
- `api_secret` 与 `measurement_id` 由 CI 注入构建，不提交仓库、不打印到日志。
