<!-- Published copy of specs/001-modern-installer-ui/contracts/plugin-contract.md (T083) plus the 1.1.0 additions of specs/002-modern-uninstaller-ui/contracts/plugin-contract-delta.md and the 1.2.0 additions of specs/003-lifecycle-hooks/contracts/plugin-contract-delta.md, the 2.0.0 change (desktop shortcut on the welcome page, readme / website options on the finish page), the 2.1.0 `agreement` callback, the 2.2.0 install-scope exports, the 2.3.0 running-product check, the 2.4.0 finish-close action, the 2.5.0 lock diagnostics, the 2.6.0 pending-reboot-delete cleanup, and the 3.0.0 uninstaller changes (auto-advance, no survey, feedback + WaitMs), and the 3.1.0 clean-install option (SetCleanInstallAvailable + GetCleanInstall). Implemented by DuiInstaller.dll 3.7.0 (ui/src/plugin/exports.cpp). Keep them in sync. -->
# Contract: DuiInstaller 插件（v3.7.0）

**Status**: Implemented (DuiInstaller.dll 3.7.0)，正式文档（Constitution 原则 II）
**Plugin**: `DuiInstaller.dll`，Win32 x86 Unicode，`/MT` 静态链接，NSIS 3.13 插件 API

## 通用约定

- 调用语法：`DuiInstaller::<Function> [args...]`，参数按 NSIS 惯例**从左到右依次出栈**。
- 返回值：压栈（调用方随后 `Pop`）。无返回值的函数不压栈。
- 插件在首次调用时 `extra->RegisterPluginCallback` 保持常驻，`NSPIM_UNLOAD` 时销毁窗口、停止定时器、移除钩子。
- **静默模式**：所有函数检测 `extra->exec_flags->silent`；为真时立即返回（有返回值的函数压默认值，见各函数）。
  正常情况下脚本已通过宏保证静默时不调用插件（见 nsis-integration.md），此处为双保险。
- **线程**：标注 “UI 线程” 的函数只能在 NSIS 主线程（页面回调、`.onGUIInit`）调用；
  标注 “任意线程” 的函数可在 Section（NSIS 工作线程）中调用，插件内部封送到 UI 线程。
- **版本**：`DuiInstaller::GetVersion` 返回 `3.1.0`（变更见文末各版本小节）。删除函数或改变语义 → MAJOR；新增函数 / 可选参数 → MINOR。

## 函数

### `Init <langId> <productName> <productDirName>` — UI 线程，`.onGUIInit`

- 隐藏 NSIS 主窗口（移出屏幕 + alpha 0 + 工具窗口样式），创建 Duilib 顶层窗口（初始不可见），按 `langId`
  （`$LANGUAGE`，1033 / 2052，其他值按 1033）加载皮肤语言包，记录产品名与目录名。
- 按窗口将出现的显示器 DPI 初始化缩放；设置 `DUI_FORCE_SCALE` 环境变量时使用指定缩放（仅调试 / 截图）。
- 返回：`ok` 或 `error:<原因>`（例如皮肤资源损坏）。脚本在 `error` 时应 `Abort` 并显示原生消息框。

### `RegisterCallback <name> <funcAddress>` — UI 线程

- 注册 NSIS 回调函数，`funcAddress` 来自 `GetFunctionAddress`。v1.0.0 定义的回调：

| name | 何时调用 | 输入 | 输出 |
|------|----------|------|------|
| `validate` | 首页点击“开始安装”、插件路径规则检查通过后 | `$INSTDIR` = 用户输入路径 | `$R9` = 结果码，`$R8` = 附加数据（见 data-model §2） |
| `agreement`（2.1.0） | `validate` 通过（含覆盖确认）之后、显示用户协议窗口之前；每次点击都调用 | `$INSTDIR` | `$R9` = `skip`（不显示协议，直接继续）\| 其它（显示协议）；未注册时总是显示 |
| `running_quit` / `running_kill`（2.3.0） | 运行中对话框上按下“关闭程序” / “终止进程” | — | —（回调自行停止产品；对话框的 1 s 轮询负责关闭） |

- 插件通过 `extra->ExecuteCodeSegment(funcAddress - 1, hwndParent)` 在 UI 线程同步调用。
- 无返回值。

### `ShowWelcome` — UI 线程，`Page custom` 的 create 函数

- 显示窗口（首次显示时居中淡入），切换到首页，**运行模态消息循环**直至：
  - 用户点击“开始安装”且校验通过（含 `nonempty` 覆盖确认），并在随后弹出的用户协议窗口中勾选全部条款并同意
    （specs/004-agreement-dialog；同一次运行只问一次）→ 写 `$INSTDIR`，返回 `next`。`next` 即表示已同意协议；
    拒绝协议 / 关闭协议窗口时停留在首页，不返回；
  - 用户点击关闭 / Esc 并在确认框选择“是” → 返回 `cancel`。
- 返回（两次压栈，先 `Pop` 得到结果，2.0.0 起）：
  1. `next` | `cancel`
  2. `1` | `0`（首页“创建桌面快捷方式”，默认勾选；取消时也压栈）
- 静默模式返回 `next`、`1`。

### `AttachProgress` — UI 线程，`Page instfiles` 的 show 函数

- 查找 instfiles 内层对话框的进度条（控件 ID 1004）并子类化，转发 `PBM_SETPOS` / `PBM_SETRANGE32`；
  切换到进度页，启动轮播与扫光，禁用关闭按钮。
- 无返回值。

### `SetStage <text>` — 任意线程（通常在 Section 中）

- 设置当前阶段描述（已本地化的文字，例如 “解压文件”），状态文字显示为 `正在<text>(<percent>%)`
  （英文为 `<text>... (<percent>%)`，格式串来自语言包 `progress.format`）。
- 工作线程调用时用 `PostMessage` 封送，不阻塞安装。
- 无返回值。

### `AskRetry <reason>` — 任意线程（通常在 `DuiFile` 宏中）

- 暂停轮播，显示应用内错误对话框（原因 + “重试” / “退出”），**阻塞调用线程**直到用户选择
  （工作线程调用时用 `SendMessage` 封送到 UI 线程，UI 线程保持响应）。
- 返回：`retry` | `abort`。静默模式返回 `abort`。
- 返回 `abort` 后脚本应立即 `Abort`。NSIS 只有在用户按下（已隐藏的）instfiles 页 “取消” 按钮后才会调用
  `.onInstFailed`，因此插件会在 NSIS 启用该按钮后自动按下它，使回滚与退出照常发生（实现验证中发现）。
  拦截到 NSIS 原生写入错误框（research R8）时同样如此。

### `ShowFinish` — UI 线程，`Page custom` 的 create 函数

- 停止轮播与扫光，切换到完成页（关闭按钮保持禁用；X / Esc / Alt+F4 / WM_CLOSE 不会关闭页面），模态运行直至用户点击 “立刻启动” 或 “完成安装”。
- 返回（三次压栈，先 `Pop` 得到动作，2.0.0 起）：
  1. `launch` | `finish` | `close`
  2. `1` | `0`（保留槽位：本产品完成页不再提供 Readme 选项，恒为 `0`）
  3. `1` | `0`（“访问 example.com”，默认勾选）
- `close` 动作（2.4.0）保留给窗口被外部终止（如 WM_QUIT）时的兜底：安装器直接退出，不执行完成页动作；readme / website 两个返回值固定为 `0`。正常 UI 下完成页右上角关闭按钮禁用，点击 X 不再产生 `close`。
- 静默模式不应调用；若调用返回 `finish`、`0`、`0`（静默时不打开任何东西）。

### `ShowError <message>` — UI 线程

- 在当前窗口显示仅含“退出”按钮的错误对话框（用于 `.onInstFailed` 等无法重试的场景），模态直至关闭。
- 无返回值。

### `Close` — UI 线程

- 淡出并销毁 Duilib 窗口、恢复 NSIS 主窗口原状（便于后续原生消息框正确定位）。可重复调用。
- 无返回值。

### `GetVersion` — 任意线程

- 返回：契约版本字符串，例如 `1.0.0`。
- 实现说明：C++ 函数名为 `DuiGetVersion`（避免与 kernel32 的 `GetVersion` 冲突），通过 `DuiInstaller.def`
  以 `GetVersion` 名称导出，脚本侧调用方式不变。

## 无障碍（FR-052）

窗口对 `WM_GETOBJECT` 同时响应 `OBJID_CLIENT`（MSAA `IAccessible`）与 `UiaRootObjectId`
（`UiaProviderFromIAccessible` 包装同一对象）。实现验证发现：仅提供 MSAA 时，UIA 客户端并不总会回退到
MSAA 代理，因此必须同时提供 UIA 根提供程序。暴露内容：当前页可见且带 `accname` 属性的控件（按钮、复选框、
链接、编辑框、文本、进度条），以及轮播的 “上一张 / 下一张 / 第 n 张” 与当前序号（value `n/m`）。
对话框打开时只暴露对话框与标题栏。

## 自动化与调试开关（环境变量）

| 变量 | 作用 |
|------|------|
| `DUI_FORCE_SCALE=<100..250>` | 忽略系统 DPI，强制以该缩放渲染（截图矩阵用） |
| `DUI_AUTOMATION=1` | 模态页面启用自动化友好行为：禁用淡入淡出、轮播 / 扫光仍运行；所有控件保证有 MSAA 名称 |
| `DUI_LOG=<path>` | 输出调试日志（页面切换、DPI 变化、回调结果、控件树、进度页帧间隔统计） |
| `DUI_MOTION=on\|off` | 覆盖系统“动画效果”设置（仅测试 / 截图用；默认跟随 `SPI_GETCLIENTAREAANIMATION`） |

## 错误处理

- 参数缺失或格式错误：函数不崩溃，按默认值处理，并写入 `DUI_LOG`（若开启）。
- 回调未注册而需要 `validate`：视为 `ok`（便于契约测试）；正式脚本必须注册。
- 插件内部异常不跨越 DLL 边界：所有导出函数入口用 `try/catch(...)` 包裹，失败时按“静默默认值”返回。

## 契约测试（tests/contract）

每个函数至少一个最小 `.nsi` 驱动脚本 + Pester 断言：
- 返回值与压栈顺序（`ShowWelcome` 两个值、`ShowFinish` 三个值的顺序）；
- 静默模式默认值；
- `SetStage` / `AskRetry` 从工作线程调用不死锁（Section 中调用，5 s 超时）；
- `validate` 回调的 `$R9` / `$R8` 被正确解析（用固定结果码的假回调）。

---

## v1.1.0 新增：卸载界面（只新增，1.0.0 的函数语义不变）
已有函数（`Init`、`RegisterCallback`、`ShowWelcome`、`AttachProgress`、`SetStage`、`AskRetry`、`ShowFinish`、`ShowError`、`Close`、`GetVersion`）
语义不变；安装脚本不需要修改。`GetVersion` 返回 `1.1.0`。通用约定（栈、静默、线程）同 v1.0.0。

### `InitUninstaller <langId> <productName> <productDirName>` — UI 线程，`un.onGUIInit`

同 `Init`，但创建卸载皮肤（`window_un.xml`）。返回 `ok` 或 `error:<原因>`。静默时压 `ok` 立即返回。

### `ShowUninstallConfirm` — UI 线程，`UninstPage custom` 的 create 函数

显示确认页并运行模态循环。返回（先 `Pop` 得到动作，再 `Pop` 得到保留配置标志）：

| 栈顶 | 含义 |
|------|------|
| `start` / `cancel` | 开始卸载 / 退出 |
| `1` / `0` | 保留所有程序配置、职位数据及缓存 |

“暂不卸载”、关闭按钮、Esc、Alt+C 均返回 `cancel`。点击已勾选的复选框试图取消勾选时会先显示窗口内确认对话框（v3.0.0），
只有“确认”才让复选框保持未勾选；“取消”/Esc/关闭都恢复勾选。

### `AttachUninstallProgress` — UI 线程，instfiles 页的 show 函数

切换到占位过程页（进度页：云朵背景 + 高清卸载图标 + “{product} 感谢你的陪伴”文案 + 进度条与状态文字；没有调查表单，也没有“下一步”），禁用关闭按钮，启动进度条，
状态文字为“准备卸载”。区段结束时 `AdvanceTimer` 自动按下 NSIS 隐藏的 Next，进入 `un.DoneCreate`。

### `SetProgress <percent>` — 任意线程

0–100；插件投递到 UI 线程更新进度条与状态文字，值只增不减。

### `ShowUninstallDone` — UI 线程，`UninstPage custom` 的 create 函数

v3.0.0 起：

1. 进度条填满到 100%，播放填充/扫光动画；没有“下一步”。
2. 动画结束后自动切换到完成页。
3. 不收集、不发送问卷。
4. 等待“关闭(C)” / Enter，然后返回；窗口保持，由脚本随后调用 `Close`。完成页右上角关闭按钮保持禁用，X / Esc / Alt+F4 / WM_CLOSE 不会关闭页面（与进度页一致）。

不压栈。

### 问卷 HTTP 约定（v3.0.0 移除）

1.1.0 – 2.3.0 的 `POST http://127.0.0.1/uninstall_survey` 在 3.0.0 中移除：过程页不再有调查表单，卸载不再发送问卷。

## v1.2.0 新增：生命周期钩子支持（只新增，1.1.0 的函数语义不变）

供 `installer/include/DuiHooks.nsh` 使用（[specs/003-lifecycle-hooks](../specs/003-lifecycle-hooks/spec.md)，打包说明见
[hooks.md](hooks.md)）。插件只负责界面：执行命令的是无界面插件 `HookRunner.dll`（[hookrunner-contract.md](hookrunner-contract.md)）。
`GetVersion` 返回 `1.2.0`。

### `SetBusy <1|0>` — 任意线程

- `1`：当前页面的按钮、复选框、链接、输入框、下拉框暂不可用；页面上的键盘输入被忽略；关闭按钮 / Alt+F4 / Esc 的关闭请求
  被记下，`SetBusy 0` 后按当前页面的规则处理一次；窗口内光标为“后台工作中”（`IDC_APPSTARTING`）；拖动、最小化、窗口内对话框不受影响。
- `0`：恢复进入忙碌前可用的控件。静默模式下为空操作。

### `HookDialog <mode> <message>` → `ok | retry | skip | exit` — 任意线程，阻塞

| mode | 标题 | 按钮（左 → 右，最右为默认） | 返回 | Esc / 对话框关闭按钮 |
|------|------|------------------------------|------|----------------------|
| `info` | 提示 / Notice | 确定(O) | `ok` | `ok` |
| `fatal` | 同 `info` | 确定(O) | `ok`，随后像 `AskRetry → exit` 一样按下 NSIS 隐藏的“取消”，使 `.onInstFailed` / `un.onUninstFailed` 运行 | `ok` |
| `ask` | 步骤未完成 / Step did not complete | 退出(X)、跳过(S)、重试(R) | `exit` / `skip` / `retry` | `exit` |

静默模式下不显示，`ask` 返回 `exit`，其它返回 `ok`。

### 新回调名（`RegisterCallback`）

| name | 何时调用 |
|------|----------|
| `finish_shown` | `ShowFinish` 显示完成页并完成首次绘制后，调用一次（UI 线程，在 `ShowFinish` 的模态循环中） |
| `un_done_shown` | `ShowUninstallDone` 显示卸载完成页并完成首次绘制后，调用一次 |

- 回调运行期间 `ShowFinish` / `ShowUninstallDone` 不返回；脚本在回调里调用 `SetBusy 1`，保证钩子点 5 → 6、11 → 12 的顺序。
- **重入**：回调内可以再调用 `SetBusy`、`HookDialog`、`GetVersion` 以及其它插件（`HookRunner::Run`）。插件在回调前保存
  插件接口的全局状态（栈、变量区、`extra`、父窗口），回调后恢复，外层函数的返回值不受影响。回调内不得调用
  `ShowWelcome`、`ShowFinish`、`ShowUninstallConfirm`、`ShowUninstallDone`、`Close`。

### 对话框层

窗口内对话框的按钮槽位从 2 个扩展为 3 个（`dlg_btn_0..2`）；默认按钮为主按钮样式。

## v2.0.0：首页快捷方式、完成页选项（改变返回值 → MAJOR）

| 函数 | 1.x | 2.0.0 |
|------|-----|-------|
| `ShowWelcome` | `next` \| `cancel` | 先 `next` \| `cancel`，再 `1` \| `0`（创建桌面快捷方式） |
| `ShowFinish` | 先动作（`launch` \| `finish` \| `close`），再 `1` \| `0`（创建桌面快捷方式） | 先动作，再 `1` \| `0`（查看Readme），再 `1` \| `0`（访问 example.com；`close` 时两者均为 `0`） |

- “创建桌面快捷方式”从完成页移到首页（`welcome.xml` 的 `chk_shortcut`），快捷方式改在安装区段内创建，回滚时一并删除。
- 完成页的 `chk_shortcut` 换成 `chk_readme`、`chk_website`；由脚本在钩子点 6 之后打开 `$INSTDIR\readme.txt`（当前用户安装用记事本；所有用户安装经 Explorer 用默认编辑器，避免以管理员身份运行）与网址
  （经 Explorer，以用户的普通权限打开；测试构建只记录到 `%TEMP%\abcd-finish-open.txt`）。
  本产品分支后来移除了 `chk_readme` 与 `readme.txt` 的打开逻辑；`ShowFinish` 仍保留第二个返回值槽位，恒为 `0`。
- 卸载完成页按钮的快捷键从 L 改为 C（“关闭(C)”）。
- 其它函数的语义不变。

## 2.0.0 之后：用户协议窗口（specs/004-agreement-dialog，契约版本不变）

导出函数与返回值不变。`ShowWelcome` 返回 `next` 之前多了一步用户协议窗口（见上文）；首页不再有 `chk_agree` / `link_license`。
皮肤资源的删改见 specs/004-agreement-dialog/contracts/skin-resources-delta.md，网页与原生窗口的接口见
specs/004-agreement-dialog/contracts/agreement-page.md。测试开关：`DUI_AGREEMENT_ENGINE=ie` 强制使用 IE 控件显示协议；`DUI_WEBVIEW2_DATA=<目录>` 指定 WebView2 用户数据目录（不可写时直接回落 IE，不出现 WebView2 的错误框）。

## v2.1.0：`agreement` 回调（只新增）

- `RegisterCallback "agreement" <addr>`：插件在显示用户协议窗口之前同步调用；NSIS 函数把 `$R9` 设为 `skip` 时不显示协议、
  `ShowWelcome` 直接返回 `next`。未注册或返回其它值时行为同 2.0.0。
- 本项目的用法（`installer.nsi` 的 `DuiAgreementCheck`）：应用首次运行标志
  `~/.geekgeekrun/storage/ui-first-launch-notice-flag` 存在时返回 `skip`，不存在时返回 `show`
  （specs/013-agreement-follows-first-run-flag）。安装状态与
  `~/ABCD_INSTALLED_FLAG.txt`（`$PROFILE\${PRODUCT_NAME}_INSTALLED_FLAG.txt`）都不再参与该判断；
  后者仍作为安装成功标记写入/删除，并随用户配置保留或删除（004 FR-020）。
- 测试构建（`TEST_HOOKS`）用 `GGR_FLAG_DIR` 重定向前者，`ABCD_FLAG_DIR` 仍用于旧标记文件目录。
- `GetVersion` 返回 `2.1.0`。

## v2.2.0：安装范围与路径锁定（只新增）

specs/006-legacy-upgrade-cleanup 让一个安装包同时支持「当前用户」与「所有用户」两种范围，升级时路径不可修改，
因此新增三个导出函数（`ui/src/plugin/DuiInstaller.def`）。已有函数签名、返回值与压栈顺序不变。

| 函数 | 时机 | 输入 | 输出 |
|------|------|------|------|
| `SetInstallPathLocked <0\|1> <reason>` | UI 线程，`ShowWelcome` 之前 | 是否锁定 + 显示在路径框下方的说明（已本地化） | 无 |
| `SetScopeSelector <0\|1> <all\|current>` | UI 线程，`ShowWelcome` 之前 | 是否显示范围选择行 + 默认选项 | 无 |
| `GetInstallScope` | UI 线程，`ShowWelcome` 返回 `next` 之后 | — | `all` \| `current` |

- 两个 setter 在静默模式（`/S`）下是空操作，`GetInstallScope` 始终返回 `current`。
- 锁定路径时：`edit_path` 只读、`btn_browse` 置灰、`lbl_path_locked` 显示原因；`hero` 高度相应缩小，窗口尺寸不变（760×490）。
- 范围选择行可见时切换范围，会把路径框更新为新范围的默认目录，**但用户手动改过路径后不再覆盖**（FR-031）。
- 新增控件名：`lbl_path_locked`、`scope_row`、`radio_scope_all`、`radio_scope_current`；新增语言键 `scope.all` / `scope.current`。
- `GetVersion` 返回 `2.2.0`。

## v2.6.0：清除待重启删除（只新增）

`ClearPendingRebootDeletes <path> -> ok | denied | error`：从 `PendingFileRenameOperations` / `...2` 中
删除源或目标位于 `<path>` 下的成对条目，保留其它待重启操作。需要进程已提权（写 HKLM）。
安装器在发现目标目录待删项时询问用户；选“是”会以管理员权限启动自身 `/CLEARPENDING /D=<path>`
运行该导出，失败则提示重启。只新增导出，不改变已有函数。

- `GetVersion` 返回 `2.6.0`。

## v2.5.0：锁诊断（只新增）

`WhoLocks <path>` 使用 Windows Restart Manager 查询当前持有该文件的进程，返回
`pid|image;pid|image`（没有则为空串）。卸载器在删除文件失败时调用它，把结果追加到
`~/.geekgeekrun/log/uninstall-lock.log`；测试构建用 `GGR_LOCK_LOG` 重定向前者。只读，不改变已有函数。

- `GetVersion` 返回 `2.5.0`。

## v2.4.0：完成页关闭动作（只新增）

完成页（`ShowFinish`）的动作值增加 `close`：窗口被外部关闭时返回它，两个选项固定为 `0`。（2026-12-19 调整：完成页右上角关闭按钮改为禁用，正常 UI 下不再由点击 X 触发 `close`。）
安装脚本收到 `close` 时只调用 `Close`，不执行 `finish_closed` 钩子、Readme / 网站 / 启动动作；
“立刻启动 / 完成安装”行为不变。返回压栈顺序不变。

- 契约测试：`tests/contract/Contract.Tests.ps1` 的 `GetVersion`；
- 冒烟：`tests/smoke/UiFlow.Tests.ps1` 的完成页 X 用例。
- `GetVersion` 返回 `2.4.0`。

## v2.3.0：产品运行检查（只新增）

安装、重装、卸载会替换或删除产品的程序文件，因此产品运行时不能开始。检测由插件内的进程快照完成
（`CreateToolhelp32Snapshot` + `ProcessIdToSessionId`：同名且同会话的进程即视为运行中），不解析 `tasklist` 的本地化输出。
调用方是 `installer/include/RunningApp.nsh`。已有函数签名、返回值与压栈顺序不变。

| 函数 | 时机 | 输入 | 输出 |
|------|------|------|------|
| `IsProductRunning <exeNameOrPath>` | 任意线程、任意时刻（不触碰 UI 状态，可在 `Init` / `InitUninstaller` 之前调用） | 映像名（如 `abcd.exe`）或完整可执行文件路径（按路径精确匹配） | `running` \| `gone` |
| `StopProductAtPath <fullPath> <close\|force>` | 任意线程、任意时刻 | 完整可执行文件路径；`force` 为强制结束，否则向顶层窗口投递 `WM_CLOSE` | 无（静默可用；不会结束调用进程本身） |
| `ShowRunningApp <exeName>` | UI 线程；`ShowWelcome` 返回 `next` 之后 / `ShowUninstallConfirm` 返回 `start` 之后 | 映像名 | `gone` \| `cancel` |

### 运行中对话框

- 窗口内对话框（与安装器同一套皮肤），标题 “{产品} 正在运行”，按钮左 → 右：**取消、终止进程、关闭程序、重试**；
  **重试为默认按钮**；Esc / 对话框关闭按钮等同“取消”。
- 对话框每 1 s 检测一次，产品退出后自动关闭并返回 `gone`。
- 重试：立即重新检测；产品仍在运行时对话框保持打开。
- 关闭程序：调用回调 `running_quit`，之后继续等待（对话框保持打开，由 1 s 轮询关闭）。本项目的回调先执行
  `"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_QUIT_ARGS}`（产品自己退出，例如 `abcd.exe --installer-request-quit`），再执行
  `taskkill /IM`（不带 `/F`，向进程窗口发送 WM_CLOSE）。`PRODUCT_QUIT_ARGS` 只由 `scripts/build.ps1` 为 demo 载荷定义。
- 终止进程：调用回调 `running_kill`（`StopProductAtPath <INSTDIR\exe> force`，只结束该安装路径下的进程），随后等待轮询关闭。
- 脚本收到 `cancel` 时关闭安装器；两个调用点都在写入任何文件之前。

### 静默模式

`ShowRunningApp` 不显示任何界面，立即返回 `cancel`。静默安装 / 卸载改用 `RunningApp.nsh` 的
`DuiRunningAppEnsureSilent`：`PRODUCT_QUIT_ARGS` → `StopProductAtPath ... close` → `StopProductAtPath ... force`（均按 `$INSTDIR\${PRODUCT_EXE}` 路径匹配），仍无法停止时以退出码 **6** 结束，
且不写入任何内容（退出码表见 nsis-integration.md）。

### 皮肤与语言

- `dialogs.xml` 增加第 4 个按钮槽 `dlg_btn_3`；对话框有 4 个按钮时卡片宽度为 520。
- 新增语言键：`product.running.title`、`product.running.body`、`product.running.un.body`、`product.running.waiting`、
  `running.btn.cancel`、`running.btn.kill`、`running.btn.quit`、`running.btn.retry`。
- 契约测试：`tests/contract/running.nsi`；冒烟测试：`tests/smoke/RunningApp.Tests.ps1`。
- 本版本发布时 `GetVersion` 返回 `2.3.0`（当前版本见文首）。

## v3.0.0：卸载过程页、反馈与预卸载等待（MAJOR）

specs/008-uninstaller-retention-feedback 移除了卸载调查表单与“下一步”，并让过程页自动进入完成页；这是
`ShowUninstallDone` 的可观察语义变化，因此按原则 II 升级为 MAJOR。已有函数签名、返回值与压栈顺序不变。

### `ShowUninstallDone` — 语义变化

| | 2.x | 3.0.0 |
|---|-----|-------|
| 进度条 | 填满到 100%，解锁“下一步” | 填满到 100%，播放填充/扫光动画 |
| 用户操作 | 等待“下一步” / 关闭 / Alt+N | 不等待用户 |
| 问卷 | 收集 `SurveyForm` 并 POST | 不收集、不发送 |
| 完成页 | 用户点击后切换 | 动画结束后自动切换 |
| 返回 | 完成页关闭后 | 完成页关闭后（不变） |

`AttachUninstallProgress` 不再有“下一步”；区段结束时 `AdvanceTimer` 自动按下 NSIS 隐藏的 Next，进入 `un.DoneCreate`。

### 新增导出

| 函数 | 时机 | 输入 | 输出 |
|------|------|------|------|
| `SetUninstallFeedbackEnabled <0\|1>` | UI 线程，`ShowUninstallDone` 之前 | 是否显示完成页的反馈复选框 | 无 |
| `GetUninstallFeedback` | UI 线程，`ShowUninstallDone` 之后、`Close` 之前 | — | `1` \| `0`（无完成页时 `1`） |
| `WaitMs <ms>` | UI 线程；预卸载命令的轮询与固定等待 | 毫秒 | 无；消息泵等待，窗口保持响应；静默/无 UI 时立即返回 |

脚本 MUST 同时以构建期的 `UNINSTALL_FEEDBACK` 为门：为 `0` 时即使 `GetUninstallFeedback` 返回 `1` 也不得打开网址。

### 预卸载与运行中检查

- 新增 `installer/include/PreUninstall.nsh`：运行产品配置的 `--uninstall` 命令（`PRODUCT_PRE_UNINSTALL_ARGS`），限时等待
  （`PRODUCT_PRE_UNINSTALL_TIMEOUT_MS`，默认 60000），启动失败/非 0/超时时用 `StopProductAtPath <INSTDIR\exe> force` 兜底；命令自己负责 5 秒等待
  与主路径停止。交互等待用 `WaitMs`，静默/`BASELINE` 用 `Sleep`。
- 运行中检查的交互对话框从确认页移到过程页的预卸载步骤之后，作为兜底；静默 `DuiRunningAppEnsureSilent` 从 `un.onInit`
  移到 `Section "Uninstall"` 的预卸载之后。取消行为与退出码 6 不变。

### 移除

- `POST http://127.0.0.1/uninstall_survey`（问卷 HTTP 约定）。
- 过程页调查控件、`btn_next` / Alt+N / `WaitForNext()`。
- `GetUninstallSurveyText` 不再新增；问卷数据不存在。
- 完成页正文只保留引言与 issue #137 格式的 footer：版本号(构建号)、提交、操作系统信息。

- `GetVersion` 返回 `3.0.0`。


## v3.1.0–v3.5.0：干净安装、完成页品牌名、按路径停止产品、原生向导插图与打开 URL（只新增）

新增两个导出，不改变已有函数签名、返回值与 `ShowWelcome` 压栈顺序：

| 函数 | 时机 | 输入 | 输出 |
|------|------|------|------|
| `SetCleanInstallAvailable <0\|1>` | UI 线程，`ShowWelcome` 之前 | 首页是否显示“进行干净安装(C)”复选框（产品清理目录是否存在：模板为 `~/.abcd-installer`，geekgeekrun 为 `~/.geekgeekrun`） | 无（静默时为空操作） |
| `GetCleanInstall` | UI 线程，`ShowWelcome` 返回 `next` 之后 | — | `1` \| `0`（勾选且在本次确认框中确认；静默/未显示时为 `0`） |
| `SetBrandName <text>` | UI 线程，`Init` 之后、`ShowFinish` 之前 | 完成页第二行品牌名（产品配置 `brandName`） | 无（静默时为空操作） |
| `StopProductAtPath <fullPath> <close\|force>` | 任意线程、任意时刻 | 只停止完整可执行文件路径等于 `fullPath` 的进程（不结束调用进程）；`force`=TerminateProcess，否则向其顶层窗口投递 WM_CLOSE | 无 |
| `PrepareWizardBitmap <sourceImage> <outputBmp>` | 任意线程、任意时刻 | 把 JPEG/PNG 解码并保存为 24 位 BMP（原生 NSIS 向导欢迎/完成页插图；`INSTDIR` 与皮肤无关） | `ok` \| `error` |
| `OpenUrl <url>` | 任意线程、任意时刻 | 仅接受 `http://` / `https://` URL；通过 Explorer 进程内的 Shell COM（`IShellDispatch2::ShellExecute`）以普通用户令牌打开，不落盘文件；设置 `DUI_OPEN_URL_FILE` 时仅把 URL 写入文件（测试钩子） | `ok` \| `error` |

- 复选框默认不勾选；勾选时会弹出与卸载程序“清除配置和记录”相同的确认对话框，取消 / Esc / 关闭对话框会恢复未勾选。
- NSIS 在安装区段先完成旧版本清理，再在 `$CleanInstall=1` 时删除产品清理目录（模板 `~/.abcd-installer`，geekgeekrun `~/.geekgeekrun`），随后继续解压与写入主流程；卸载器“不保留配置”时也删除同一目录。
- 测试构建（`TEST_HOOKS`）可用 `ABCD_CLEAN_DIR` 重定向产品清理目录，未设置时回退到 `GGR_FLAG_DIR` 作为测试替身。
- `GetVersion` 返回 `3.5.0`。

## v3.6.0：安装/卸载程序 GA4 埋点上报（只新增）

新增 4 个导出，不改变已有函数签名、返回值与压栈顺序。事件与参数契约见
[specs/021-installer-analytics/contracts/analytics-events.md](../specs/021-installer-analytics/contracts/analytics-events.md)。

| 函数 | 时机 | 输入 | 输出 |
|------|------|------|------|
| `InitAnalytics <measurementId> <apiSecret> <appVersion> <appBuildHash> <installerVersion> <installerCommitHash> <installType> <testHooks>` | 任意线程、`Init`/`InitUninstaller` 之前 | 构建期注入的 GA4 配置、应用版本/提交、安装包版本/提交、`install_type`（`fresh`/`upgrade`）、测试钩子开关（仅 `TEST_HOOKS` 构建为 `1`；参数自 v3.7.0 起） | `ok` \| `error`（缺配置或 `MachineGuid` 读取失败时返回 `error`，后续上报为空操作） |
| `SetAnalyticsMode <modern\|native\|silent>` | 任意线程，上报前 | 当前界面模式；Modern 初始化失败回退 Native 时更新 | 无 |
| `TrackEvent <name> <params>` | 任意线程 | 事件名必须属于契约白名单；`<params>` 为 `key=value;key=value` 扁平列表，仅接受契约白名单键（字符串/非负整数）；未知事件、未知键（如 `install_dir`）、非法值返回 `error` 且不发送 | `ok` \| `error` |
| `FlushAnalytics <timeoutMs>` | 任意线程，退出前 | 等待内存队列发送完成的最长毫秒数 | 无 |

- `testHooks=1` 时（仅 NSIS `TEST_HOOKS` 构建）允许 `DUI_GTAG_RECORD`（追加 `url=` / `body=` 记录行）与
  `DUI_GTAG_ENDPOINT`（覆盖上报端点）；生产构建传 `0`，忽略这两个环境变量。
- 测试构建不落盘、不打开浏览器、不启动产品；生产路径不创建任何临时上报文件。
- 上报失败/离线/超时静默丢弃，不阻塞安装/卸载，不改变退出码。
- `GetVersion` 返回 `3.6.0`。

## v3.7.0：埋点新增安装包版本与构建提交（仅新增参数与公共属性）

`InitAnalytics` 扩展为 8 个参数（新增的两个参数紧跟在 `appBuildHash` 之后）：

`InitAnalytics <measurementId> <apiSecret> <appVersion> <appBuildHash> <installerVersion> <installerCommitHash> <installType> <testHooks>`

- 所有安装事件与卸载事件新增公共参数：
  - `installer_version`：安装包发布版本。预编译发布包使用 `prebuilt.json.installerVersion`（形如 `ggr-installer-20261219194500`）；源码/演示构建回退到 `PRODUCT_VERSION`（如 `0.17.5`）
  - `installer_commit_hash`：安装包构建提交。预编译发布包使用 `prebuilt.json.installerCommit` / `gitCommit`（安装器仓库提交）；源码构建使用安装器仓库当前 git HEAD，无法取得时回退 `PRODUCT_COMMIT`
- 安装程序与卸载程序在 `InitAnalytics` 时传入同一组安装包版本与提交；缺失时 `installer_commit_hash` 为空字符串。
- 事件与参数契约见 [specs/021-installer-analytics/contracts/analytics-events.md](../specs/021-installer-analytics/contracts/analytics-events.md)。
- `GetVersion` 返回 `3.7.0`。
