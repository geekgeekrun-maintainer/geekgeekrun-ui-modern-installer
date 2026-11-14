# Research: 安装、重装、卸载前的运行中产品检查

Phase 0 产出。规格没有待澄清项，下列问题在实现中被实际遇到过，记录决策与替代方案。

## R1：如何判断产品「正在运行」

**Decision**: `CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS)` 遍历进程，按 `_wcsicmp(entry.szExeFile, exeName)`
匹配映像名。

**Rationale**: 不依赖 `tasklist` 的输出格式（中文系统上列名会本地化，解析会随语言变化而失效）；不打开进程
句柄，只读快照；映像名正是安装脚本能拿到的唯一标识（`PRODUCT_EXE`）。

**Alternatives considered**:
- `tasklist /FI "IMAGENAME eq abcd.exe"` + 解析输出：本地化、编码、退出码都不稳定。
- `FindWindow` 找窗口：产品可能最小化到托盘、无窗口运行，不可靠。
- `OpenProcess` + 枚举模块：需要进程句柄权限，且对同会话的普通进程没有额外好处。

## R2：多用户 / 多会话如何处理

**Decision**: 只把「当前会话」里的同一映像视为正在运行。用 `ProcessIdToSessionId` 分别取当前进程与候选进程的
会话 ID，相等才命中。

**Rationale**: 其他用户会话里的实例，本次安装既无法结束（权限），也不会被替换文件影响（它们用的是各自的
安装目录）。把它算作阻塞会让切换用户的机器永远无法安装。

**Alternatives considered**: 按用户名过滤（`%USERNAME%` 不会被 CreateProcess 展开，且同名用户跨域仍会误判）；
不做会话过滤（误报）。

## R3：对话框为什么放在插件里，而不是 NSIS 原生框

**Decision**: 给 `DialogSpec` 增加 `poll` 与 `onButton` 两个回调，复用 `InstallerWindow` 的覆盖层对话框；
`ShowRunningApp` 在 UI 线程调用 `ShowDialog`，阻塞到对话框关闭。

**Rationale**: 原则 IV 要求所有界面同一套视觉与可访问性；原生 `MessageBox` 与安装器风格不一致，且无法在
NSIS 执行按钮动作的同时持续轮询。现有 `ShowDialog` + `modal::Run` 已经是「阻塞 UI 线程、消息循环仍在跑」
的模态模型，`WM_TIMER` 正好落在同一个消息循环里。

**Alternatives considered**:
- 原生 `MessageBox` + 定时器：无法自定义 4 个按钮的顺序与默认按钮；样式不一致。
- 独立顶层窗口：需要新窗口类、DPI 与焦点处理，与覆盖层重复。

**实现注意**：`WindowImplBase::HandleMessage` 不消费 `WM_TIMER`，会落到 `HandleCustomMessage`；定时器 ID
`0xD1A1` 与 DuiLib 的 `0x1000–0x10EF`、插件的 `0xD0F` / `0xD10` 都不冲突。

## R4：按钮动作如何交给 NSIS

**Decision**: 新增回调 `running_quit` / `running_kill`，由 `.onGUIInit` / `un.onGUIInit` 用
`DuiInstaller::RegisterCallback` 注册。`DialogSpec::onButton` 在点击时调用回调（带 `nsis::StateGuard`），
返回 `false` 表示「动作已发起，对话框保持打开」。

**Rationale**: 与现有 `agreement` 回调同一机制；插件不执行 `taskkill`，安装逻辑仍然全部在 NSIS（原则 I）。
「重试」不走回调：它只表示「再看一眼」，产品已退出时立即返回 `true` 关闭对话框，否则返回 `false`。

**Alternatives considered**: 让 `ShowRunningApp` 返回按钮索引、由脚本在返回后执行——无法在等待期间响应
「关闭程序 / 终止进程」，也做不到「产品退出后自动关闭」。

## R5：怎么让产品优雅退出

**Decision**: 先 `Exec '"$INSTDIR\abcd.exe" --installer-request-quit'`（仅当构建定义了 `PRODUCT_QUIT_ARGS`），
再 `Exec taskkill /IM abcd.exe`（不带 `/F`，只投递 `WM_CLOSE`），间隔后重新探测，仍未退出才 `taskkill /F`。

**Rationale**: 产品最了解自己的退出流程（保存状态、注销服务等），能自行退出时不应强杀。`taskkill` 无 `/F`
在当前会话内对窗口进程等价于请求关闭；`/F` 只是最后的兜底。参数来自构建脚本而不是写死在脚本里，换 payload
时自动失效（其他产品没有这个参数，就只剩 `taskkill`）。

**Alternatives considered**: 直接 `taskkill /F`（丢数据）；`WM_CLOSE` + `PostMessage` 自己找窗口（需要知道产品
窗口类名，通用 payload 不可行）。

## R6：静默运行为什么以退出码 6 结束

**Decision**: `.onInit`（安装）/ `un.onInit`（卸载）在静默运行时执行 `DuiRunningAppEnsureSilent`；产品仍无法
停止时 `SetErrorLevel 6` + `Quit`。检查发生在钩子、日志、任何 `File` / `WriteRegStr` 之前。

**Rationale**: 静默运行不能弹框；继续安装会在文件被占用时失败并留下半成品。明确的退出码让部署方能够区分
「被产品阻塞」与其他失败。0 仍表示正常完成，3 / 4 / 5 的既有含义不变。

**Alternatives considered**: 返回 1（太笼统）；返回 0 并在日志中记录（部署方会误以为成功）。

## R7：产品退出后的竞态

**Decision**: 交互路径在 `ShowRunningApp` 返回 `gone` 后 `Sleep 500` 并再探测一次；静默路径在每次
`taskkill` 后各有 2000 / 1000 ms 等待，再探测。若产品被重新启动，继续弹 / 继续停，而不是直接安装。

**Rationale**: 冒烟测试中观察到：探测已经看不到进程后立刻复制 `abcd.exe`，偶尔触发 NSIS「无法写入文件」——
Windows 还在释放映像。重新探测同时覆盖「用户在对话框淡出期间又打开了产品」。

**Alternatives considered**: 固定长等待（拖慢正常安装）；只等一次（仍会偶发）。
