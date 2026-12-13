# Research: 卸载程序的保留配置确认与卸载后反馈

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

## R1. 如何拦截“用户试图取消勾选”

**Decision**: 在 `ConfirmPage::OnNotify` 里监听 `chk_keep` 的 `DUI_MSGTYPE_SELECTCHANGED`。一旦发现它变为未勾选，立即用 `Selected(true, false)` 恢复勾选，再显示确认对话框；用户按“确认”后用一个重入保护标志包住 `Selected(false, true)`，让复选框真正取消。

**Rationale**:
- 鼠标点击、空格 / Alt+K、以及 UI Automation 的 TogglePattern 最终都会产生 `SELECTCHANGED`；只监听 `CLICK` 会漏掉后两者（`WelcomePage` 的范围单选已经因为同样的原因同时处理 `SELECTCHANGED`）。
- `COptionUI::Selected(bool, bool)` 的第二个参数控制是否发通知，正好用来“撤销一次、确认后再设置一次”，不需要子类化控件。
- 对比特图/自定义复选框，现有 `VectorCheckBox` 不需要任何新控件。

**Alternatives considered**:
- 只处理 `CLICK`：键盘与读屏的 Toggle 不经过点击路径。
- 子类化 `COptionUI` 覆盖点击：代码量更大，且会绕开既有的通知/无障碍逻辑。
- 把复选框置灰：用户无法表达“我要清除”，不符合需求。

## R2. 确认对话框的形式与默认按钮

**Decision**: 复用 `InstallerWindow::ShowDialog(const DialogSpec&)` 的窗口内模态层。
- `buttons = { 确认, 取消 }`（左 → 右）。
- `defaultIndex = 1`、`cancelIndex = 1`：`LayoutDialog` 把默认按钮画成渐变主按钮，`ShowDialog` 把焦点放到它上面；Esc / 对话框关闭 / 窗口关闭都返回 `cancelIndex`。
- 结果 `0` 表示确认，`1` 表示取消。
- 标题与两段正文来自语言资源；正文用 `body1 + L"\r\n\r\n" + body2` 组成。

**Rationale**: 现有覆盖层已经处理遮罩、焦点保存/恢复、Esc、读屏播报与主按钮样式；主按钮跟随 `defaultIndex`，正好满足“取消是 primary 且默认选中”。`dlg_text` 关闭了 `DT_SINGLELINE` 并启用 `wordbreak`，Win32 `DrawText` 会按 CRLF 换行，因此空行可以渲染。

**Alternatives considered**:
- `MessageBox`：系统原生外观，违反“窗口内对话框”的既有约定。
- 新开一页：对一次二选一过重，且会打断确认页的键盘焦点。

**验证点**: 在 100% / 150% / 200% 下截图确认两段之间确实有空行、按钮在右下角且“取消”为渐变主按钮；若 CRLF 在 `GText` 中不生效，退化为两个 `GText` 行（不改变交互）。

## R3. 插件契约如何支持自动完成、反馈开关与可响应等待

**Decision**: 契约升级到 **3.0.0（MAJOR）**：
- `ShowUninstallDone` 语义变化：不再等待“下一步”、不再发送 HTTP 问卷；把进度条推到 100% 后自动显示完成页，等待完成页关闭后返回。
- 新增 `SetUninstallFeedbackEnabled <0|1>`：UI 线程，`ShowUninstallDone` 之前；产品没有配置反馈网址时隐藏完成页的复选框。
- 新增 `GetUninstallFeedback` → `1|0`：`ShowUninstallDone` 返回之后、`Close` 之前读取完成页复选框。
- 新增 `WaitMs <ms>`：UI 线程消息泵等待，供预卸载命令的轮询与 5 秒固定等待使用；静默/无 UI 时为空操作。
- 删除 `GetUninstallSurveyText` 与 `POST /uninstall_survey` 问卷契约（本 feature 不再收集调查）。

**Rationale**:
- 过程页没有“下一步”，`ShowUninstallDone` 必须自己从 100% 动画走到完成页；这是可观察的行为变化，按宪法原则 II 属于 MAJOR。
- 完成页关闭后 `DuiInstaller::Close` 会销毁窗口，反馈状态必须在关闭前取走。
- 5 秒等待如果直接 `Sleep` 会冻结窗口；`WaitMs` 用现有的模态消息循环保持界面响应，同时不把进程启动/删除逻辑挪进 UI 层。
- 产品没有反馈网址时隐藏复选框，避免“勾了却什么也不会发生”的欺骗性 UI。

**Alternatives considered**:
- 保持 2.x 只新增导出、继续等待“下一步”：与需求 1 冲突。
- 用 `Sleep` 实现 5 秒等待：窗口会“未响应”，违反原则 IV。
- 由插件执行 `--uninstall` / taskkill：把安装行为挪进 UI，违反原则 I。
- 用环境变量传反馈开关：隐藏耦合，静默/提权重启下容易丢。

**静默模式默认值**: `SetUninstallFeedbackEnabled` / `WaitMs` 为空操作；`GetUninstallFeedback` 返回 `1`。静默卸载不会走到完成页，NSIS 也不会调用完成页导出。

## R4. 完成页复选框与正文

**Decision**:
- `un_done.xml` 在“关闭”按钮下方增加 `chk_feedback`（`VectorCheckBox`、`theme="dark"`、`selected="true"`、`shortcut="F"`）。
- `DonePage::Enter` 每次进入都重置为勾选；`DonePage::FeedbackWanted()` 返回当前状态。
- 反馈正文只有 `$(un.fb.intro)` 与 footer；不再有调查摘要、原因或建议。
- `ShowUninstallDone` 不再收集/发送任何调查数据；`core/Survey` 与 `SurveyClient` 删除。

**Rationale**: 新需求把调查表单从过程页移除，反馈渠道改为可选的 GitHub 讨论页；正文只保留环境 footer，避免再维护一套问卷数据通道。复选框默认勾选符合“用户可自愿反馈”的产品意图。

**Alternatives considered**:
- 保留调查表单并把答案预填进讨论页：与需求 1 冲突。
- 在完成页再放一个自由文本输入框：需求没有要求，UI 也更重。

## R5. 反馈网址的构造与编码

**Decision**:
- 保留现有 `os` / `version` / `product` 查询参数，追加 `title` 与 `body`；顺序固定为 `os, version, product, title, body`，便于测试断言。
- `build.ps1` 根据 `uninstallDoneUrl` 是否已含 `?` 生成 `UNINSTALL_DONE_SEP`（`?` 或 `&`）；生成 `UNINSTALL_FEEDBACK`（`1` / `0`）；并从产品配置的 `buildVersion` / `buildHash` 生成 `PRODUCT_BUILD` / `PRODUCT_COMMIT`。产品打包脚本负责读取 `packages/ui/src/common/build-info.json` 的 `version` / `buildVersion` / `buildHash` 并写入产品配置。
- `un.SurveyUrl` 改名为 `un.FeedbackUrl`：先用现有 `un.UrlComponent`（`UrlEscapeW`，`URL_ESCAPE_ASCII_URI_COMPONENT | URL_ESCAPE_AS_UTF8`）编码各值，再拼接。
- 标题：`$(un.fb.title_prefix) ${PRODUCT_NAME} <version>(<build>)`；无构建号时省略括号。
- 正文：`$(un.fb.intro)` + 空行 + footer（不再有调查摘要）。footer 与 issue #137 一致：
  ```text
  > $(un.fb.version)0.17.4(41)··
  > $(un.fb.commit)9d3408··
  > $(un.fb.os_info)`Windows_NT` / `10.0.19045` / `x64`
  ```
  `··` 是行末两个 Markdown 换行空格。版本号来自 `${PRODUCT_VERSION}`，构建号来自 `${PRODUCT_BUILD}`，提交取 `${PRODUCT_COMMIT}` 前 6 位。
- 操作系统信息在运行期读取：类型固定为 `Windows_NT`（Node `os.type()` 在所有现代 Windows 上的值）；版本用 `WinVerGetMajor.Minor.Build`（Node `os.release()`）；架构映射为 `x64` / `arm64` / `ia32`（Node `os.arch()`）。
- 缺少 `buildVersion` 时省略括号；缺少 `buildHash` 时省略“提交”行；不输出 `undefined`、`0` 或占位符。
- **语言资源分两个命名空间**：确认对话框与完成页复选框走 DuiLib 的 `ui/skin/lang/*.xml`；URL 标题/正文在 NSIS 里构造，必须走 `installer/lang/*.nsh` 的 `LangString`（前缀 `un.fb.`，键为 `title_prefix` / `intro` / `version` / `commit` / `os_info`）。两边不能互相读取。

**Rationale**:
- issue #137 的 footer 是产品反馈功能的统一格式：Markdown 引用块 + 反引号包住系统字段；卸载反馈复用它，用户在讨论区看到的排版一致。
- `build-info.json` 是构建期文件，卸载器在运行期访问不到；由产品打包脚本注入产品配置是唯一可靠来源。
- GitHub Discussions 的 `discussions/new` 接受 `category`、`title`、`body` 查询参数；`category` 已在产品网址里，追加时必须用 `&`。
- 构建期决定分隔符比在安装器里引入 `StrFunc.nsh` 更简单，也避免运行时判断。
- 现有编码函数已经处理好中文、空格、反引号与换行（`%0D%0A`）。
- 保留 `os/version/product` 不破坏既有分析口径；讨论页会忽略不认识的参数。

**Alternatives considered**:
- 输出纯文本 footer（无 `> `、无反引号）：与 issue #137 不一致，放弃。
- 在运行期读 `build-info.json`：文件在开发仓库里，安装后的机器上没有，放弃。
- 运行时用 `${StrStr}` 找 `?`：需要额外 include 和 `Using` 声明，收益不大。
- 把整个 URL 在插件里拼好：插件不知道系统版本/架构，且会跨越原则 I 的边界。
- 去掉旧的三个参数：会改变已有行为与测试，收益不明确。

## R6. 删除 `~/.geekgeekrun`

**Decision**: 复用现有产品配置 `dataDirs` → 构建时生成的 `DuiDeleteProductData` 宏。geekgeekrun 的打包配置把 `"$PROFILE\\.geekgeekrun"` 放进 `dataDirs`；卸载器在 `$KeepConfig == "0"` 时执行 `RMDir /r`。演示构建没有 `dataDirs` 时继续删除 `$LOCALAPPDATA\ABCD`（现有行为，测试依赖）。

**Rationale**:
- 现有卸载器已经在 `un.stage.config` 阶段按用户选择删除数据目录，并处理 `SetShellVarContext current`（机器级安装下 `$PROFILE` 仍指向当前用户）。`RMDir /r` 是尽力而为的，被占用的文件可能残留，但不会中断卸载——与 spec FR-015 一致。
- 工程约定要求产品路径通过配置注入，主分支不能硬编码 `.geekgeekrun`。
- 静默卸载在 `un.onInit` 把 `$KeepConfig` 设为 `1`，天然满足“静默总是保留”。

**Alternatives considered**:
- 在主分支硬编码 `~/.geekgeekrun`：违反工程约定。
- 新增插件导出负责删除：删除属于安装逻辑，必须在 NSIS。

## R7. 产品专属文案如何落地

**Decision**:
- 主分支只提供通用文案：“保留所有程序配置和用户记录”“清除配置和记录”等；英文对应 `Keep all settings and user records`。
- 产品分支（`geekgeekrun`）在 `ui/skin/lang/2052.xml` / `1033.xml` 覆盖 `un.keep` 与 `un.clear.body1`，把“用户记录”换成“求职记录”，得到需求中的完整句子。
- 反馈网址不写进皮肤，走产品配置 `uninstallDoneUrl`。
- 版本号、构建号、提交号不属于文案，走产品配置 `version` / `buildVersion` / `buildHash`（由产品打包脚本从 `packages/ui/src/common/build-info.json` 读取）。
- 对话框标题、正文、完成页复选框等新增键在主分支一次性加好（DuiLib XML 与 NSIS LangString 两套），产品分支只改措辞。

**Rationale**: 与工程约定 §4 一致（产品文案在产品分支，主分支只留通用逻辑与配置项）；同时主分支仍然能用一段与产品文案等长的通用文本验证布局。

**Alternatives considered**:
- 在主分支直接写“求职记录”：违反“主分支不硬编码产品内容”。
- 为每句文案再加一个产品配置键：配置面过大，且皮肤语言资源已经能按构建替换。

## R8. 测试策略

**Decision**:
- `tests/smoke/Uninstall.Tests.ps1`：
  - 更新所有 `保留所有配置` 文案引用；
  - 新增 `Clear-KeepConfig` 辅助函数：点击复选框 → 在窗口内对话框里按“确认”；
  - 覆盖取消路径（取消按钮、Esc、对话框关闭）与重新勾选无对话框；
  - 未勾选路径改用辅助函数，验证数据目录与安装标记被删除；
  - `Walk-ToProgress` 不再等待“下一步”，改为等待占位页的状态文字；断言过程页没有调查控件与“下一步”，进度结束后自动出现完成页；
  - 用一个正在监听 `127.0.0.1:80` 的 `survey-listener.ps1` 做负向断言：卸载结束后监听器没有收到请求；
  - 完成页默认勾选时断言 URL 含 `title` / `body`，解码后的正文含 issue #137 格式的三行 footer；取消勾选时断言 URL 文件不存在；
  - 用产品配置夹具（`version: 0.17.4`、`buildVersion: 41`、`buildHash: 9d3408…`）断言 footer 的精确文本。
- 预卸载测试：
  - 产品配置夹具设置 `preUninstallArgs: "--installer-request-quit"`、`preUninstallTimeoutMs: 5000`；
  - 启动演示产品后卸载，断言产品在删除开始前退出、卸载完成；
  - 用 `--ignore-installer-request-quit` 让命令不退出，断言超时后安装器兜底 taskkill 仍结束产品并继续；
  - 断言没有预卸载参数时不执行该步骤（现有演示构建行为不变）。
- `tests/contract/Contract.Tests.ps1` / 新增最小 `.nsi`：版本 3.0.0；三个新导出在静默与无 UI 情况下的默认值；`WaitMs` 按时返回；启用开关只影响完成页复选框可见性。
- 现有套件：`Hooks.Tests.ps1` 去掉“下一步”；`RunningApp.Tests.ps1` 适配兜底对话框出现在占位过程页；删除 `test_survey.cpp`。
- DPI：`scripts/dpi-screens.ps1` 增加占位过程页（100/150/200%）与完成页复选框截图位。
- 只跑受影响用例，串行执行（工程约定 §3）；全套仅用于交付记录。

**Rationale**: 现有 `Set-UiaToggle` 会循环 Toggle 直到状态改变，而现在“取消勾选”会先被对话框拦下，继续用它必然超时；必须改成“点击 + 在对话框里选择”的真实用户路径。自动完成、无问卷与预卸载顺序都需要真实窗口/进程测试，单测覆盖不到。

**Alternatives considered**:
- 保留 `Set-UiaToggle` 并给插件加测试后门：会掩盖真实交互，且在提权/静默下不可用。
- 只做手动测试：不符合原则 V。

## R9. 预卸载命令：`geekgeekrun --uninstall` + 5 秒 + taskkill

**Decision**:
- **5 秒等待与 taskkill 由产品命令自己完成**：`geekgeekrun --uninstall` 是一个无界面 headless 进程，它优雅停止所有 geekgeekrun 进程、等待 5 秒、执行 `taskkill /F /IM geekgeekrun.exe`（包括它自己），然后退出。安装器不重复这段等待。
- 产品配置新增 `preUninstallArgs`（geekgeekrun 为 `--uninstall`）与 `preUninstallTimeoutMs`（默认 60000）；`build.ps1` 生成 `PRODUCT_PRE_UNINSTALL_ARGS` / `_TIMEOUT_MS`，args 为空时整段不生成。
- `installer/include/PreUninstall.nsh` 提供 `un.DuiStopProduct`：
  1. 用 `CreateProcessW`（`CREATE_NO_WINDOW`）启动 `"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_PRE_UNINSTALL_ARGS}`。
  2. 用 `GetExitCodeProcess` + `WaitMs 100` 循环等待（静默/BASELINE 用 `Sleep 100`），直到命令退出或 `PRODUCT_PRE_UNINSTALL_TIMEOUT_MS` 到达。
  3. 命令启动失败、非 0 退出码或超时：用 `CreateProcessW` 运行 `taskkill.exe /F /IM "${PRODUCT_EXE}"` 兜底，再等待约 1s；退出码 0 视为命令已完成自己的停止流程。
  4. 所有失败只记详情日志，不中止。
- 调用顺序：`un.ConfirmCreate` 保留钩子点 7、移除运行中对话框；`Section "Uninstall"` 开头执行 `un_before_progress`（静默）→ `un.stage.stop` → `un.DuiStopProduct` → 静默 `DuiRunningAppEnsureSilent` / 交互 `DuiRunningAppPrompt` → `un_before_delete` → 删除阶段。`un.onInit` 移除静默运行中检查。
- 交互模式的等待通过新导出 `WaitMs` 保持窗口响应；静默模式不加载插件。

**Rationale**:
- 需求描述的是 `--uninstall` 进程自己的行为（“首先优雅停掉…间隔 5s 后…taskkill…再开始卸载”）；安装器只负责启动、限时等待与兜底，避免重复等待 5 秒。
- `ExecWait` 没有超时，且会阻塞消息循环；CreateProcess + 轮询 + `WaitMs` 同时满足超时与 UI 响应。
- 预卸载参数是产品专属值，按工程约定走产品配置，主分支不硬编码 `--uninstall`。
- 运行中检查保留为兜底，覆盖命令失败、taskkill 失败或用户重新启动产品的情况。

**Alternatives considered**:
- 安装器自己再等 5 秒并 taskkill：与命令内部行为重复，卸载被拖到 10 秒。
- `ExecWait '"$INSTDIR\${PRODUCT_EXE}" --uninstall'`：无超时、阻塞 UI。
- `nsExec::Exec`：同样会阻塞，且需要额外插件。
- 在插件里启动进程：违反原则 I。
- 固定 5 秒 / 硬编码 `--uninstall`：违反工程约定 §4。

## R10. 过程页占位插图与自动进入完成页

**Decision**:
- `un_progress.xml` 删除调查控件、`btn_next` 与 `GradientBar` 标题条；改为 402px hero（复用 `hero.jpg`、`RecycleIcon`）+ “期待再见!” 文案 + 14px `ShimmerProgress` + 74px 状态栏，总高 490。
- `UninstallProgressPage` 删除 `CollectSurvey`、`WaitForNext` 与 Next 按钮逻辑；`Complete()` 只负责把进度推到 100% 并等待显示完成。
- `App::ShowUninstallDone` 在 `Complete()` 后直接 `Detach` + `DonePage::Enter()`，不再等待用户点击，也不发送问卷。
- `AttachUninstallProgress` 已有的 `AdvanceTimer` 继续负责在 NSIS 区段结束时按隐藏的 NSIS Next，触发 `un.DoneCreate`；不需要新的页面切换机制。
- 旧问卷代码（`core/Survey`、`app/SurveyClient`、`test_survey.cpp`、语言键）删除；`scripts/survey-listener.ps1` 只保留给“没有 POST”的负向测试。

**Rationale**:
- 现有 `AdvanceTimer` 已经处理“区段结束后进入 un.DoneCreate”，新需求只是把“等待用户 Next”从 `ShowUninstallDone` 里去掉。
- `Complete()` 保留约 1.2 秒的 100% 填充/扫光动画，避免进度条瞬间跳变；之后自动切换完成页。
- 占位插图复用确认页的 hero/回收图标，不新增位图，符合体积与 DPI 约束。

**Alternatives considered**:
- 保留“下一步”但自动点击：按钮一闪而过，用户会困惑。
- 新建一个独立完成页：现有 `DonePage` 已经满足需求。
- 保留问卷但默认折叠：与“不再展示调查表单”冲突。
