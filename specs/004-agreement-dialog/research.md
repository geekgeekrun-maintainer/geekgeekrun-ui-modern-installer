# Research: 用户协议弹窗

## R1 窗口形态：独立的非分层顶层窗口

- **Decision**: `AgreementWindow` 是 `WindowImplBase` 派生的 `WS_POPUP` 窗口，owner 为安装窗口，**不带** `WS_EX_LAYERED`；
  打开时禁用 owner（模态），用 `modal::Run` 等待结果；Windows 11 `DWMWA_WINDOW_CORNER_PREFERENCE = DWMWCP_ROUND`，阴影用 DuiLib
  `showshadow`（`SetCornerRadius(8)`）。窗口居中于安装窗口；标题行可拖动。
- **Rationale**: WebView2 控制器与 IE ActiveX 都以子 HWND 渲染，分层窗口（`UpdateLayeredWindow`）不会合成子窗口内容；DuiLib 的
  `CWebBrowserUI::IsWebView2Supported` 也明确拒绝分层窗口。
- **Alternatives**: 安装窗口内的遮罩层对话框（现有 `ShowDialog`）——无法承载子 HWND；WebView2 Visual Hosting（Composition 控制器）
  可以画进分层窗口，但需要 DirectComposition 与输入转发，复杂度远高于一个独立窗口。

## R2 WebView2 宿主：自写 + 静态 Loader

- **Decision**: `WebView2Pane` 直接调用 `CreateCoreWebView2EnvironmentWithOptions`（静态链接 `WebView2LoaderStatic.lib`，SDK 1.0.2903.40），
  用户数据目录 `<插件目录>\wv2\<第 n 次打开>`（插件 DLL 位于 `$PLUGINSDIR`，NSIS 退出时删除）。先用 `GetAvailableCoreWebView2BrowserVersionString`
  判断 Runtime 是否存在；不存在、或任一异步步骤失败，回调 `onFailed` 由窗口切换到 IE。
- **数据目录错误框（2026-11-13）**: 浏览器进程无法使用数据目录时会自己弹出模态的“无法读取和写入其数据目录”，API 无法关闭它，
  环境创建回调也会一直卡在它后面。因此：(1) 创建环境之前先建目录并写入一个探测文件，失败就不启动 WebView2、直接用 IE；
  (2) 每次打开协议窗口用新的子目录，避免与上一次尚未退出、仍占着目录的浏览器进程冲突；(3) 异步失败或 10 s 未就绪而改用 IE 时，
  先结束本进程启动的 msedgewebview2 浏览器进程（连同它可能弹出的错误框）。测试开关 `DUI_WEBVIEW2_DATA` 指定数据目录，
  冒烟测试用不可创建 / 只读的目录验证“无错误框、回落 IE”。
  设置：`AreDefaultContextMenusEnabled=false`、`AreDevToolsEnabled=false`、`IsZoomControlEnabled=false`、`IsStatusBarEnabled=false`、
  `AreBrowserAcceleratorKeysEnabled=false`（Settings3）、`IsBuiltInErrorPageEnabled=false`。`NavigationStarting` 只放行协议页 URL；
  `NewWindowRequested` 一律 `Handled=TRUE`。`AcceleratorKeyPressed`：Esc → 拒绝。`MoveFocusRequested`：焦点移到原生按钮。
- **Rationale**: 不需要随包释放 `WebView2Loader.dll`（单 exe）；用户数据目录可控；DuiLib 的 `CWebBrowserUI` WebView2 模式把数据目录设为
  exe 旁边、没有 ExecuteScript 结果回调。
- **Alternatives**: 释放 `WebView2Loader.dll` 到 `$PLUGINSDIR` 并预加载后使用 DuiLib 控件——仍要补丁改数据目录与脚本调用。

## R3 IE 兜底：DuiLib `CWebBrowserUI`（强制 IE 模式）

- **Decision**: `IePane` 动态创建 `CWebBrowserUI`，`SetWebView2Enabled(false)`，放进 `web_host` 容器；通过
  `CWebBrowserEventHandler` 子类：`GetHostInfo` 设 `DOCHOSTUIFLAG_NO3DBORDER | DOCHOSTUIFLAG_THEME | DOCHOSTUIFLAG_DISABLE_HELP_MENU`
  （**不**设 `DPI_AWARE`，缩放见 R5），`ShowContextMenu` 返回 `S_OK`（屏蔽），`TranslateAccelerator` 屏蔽 F5 / Ctrl+P / Ctrl+N / Ctrl+±，
  Esc → 拒绝；`BeforeNavigate2` 只放行协议页；`NewWindow3` 取消。检查：`GetHtmlWindow()` + `InvokeMethod(L"checkAgreement")` → `VT_BOOL`。
- **Rationale**: DuiLib 已实现完整的 ActiveX 宿主（in-place 激活、IDocHostUIHandler、事件 sink），零新增代码风险。
- **文档模式**: `page.html` 带 `<meta http-equiv="X-UA-Compatible" content="IE=edge">`，WebBrowser 控件按 IE11 标准模式渲染，无需写
  `FEATURE_BROWSER_EMULATION` 注册表。本地文件带 MOTW 注释 `<!-- saved from url=(0014)about:internet -->`，避免本地计算机区域锁定提示。

## R4 网页加载方式：模板 + 正文片段 → `$PLUGINSDIR\agreement.html`

- **Decision**: 插件读 `agreement/page.html` 与 `agreement/<lang>.html`（缺失时用 1033），替换 `{{lang}}`、`{{product}}`（HTML 转义）、
  `{{body}}`、`{{toast}}`、`{{dialog_label}}`，以 UTF-8（带 BOM）写入 `<插件目录>\agreement.html`，两种后端都导航到该 file URL。
- **Rationale**: 两种后端同一入口；file URL 下 IE 能按 X-UA-Compatible 切到标准模式（`document.write` 进 about:blank 做不到）；
  不访问网络；文件随 `$PLUGINSDIR` 删除（FR-017）。
- **Alternatives**: `NavigateToString`（仅 WebView2）；`res://` 协议（仅 IE，且资源在皮肤 zip 内而非 RT_HTML）。

## R5 缩放

- **Decision**: 网页缩放 = DuiLib 当前缩放（`pm.GetDPIObj()->GetScale()` / 100）。WebView2：`ICoreWebView2Controller3::put_ShouldDetectMonitorScaleChanges(FALSE)`
  + `put_RasterizationScale(scale)`，`put_Bounds` 用物理像素；IE：不设 `DOCHOSTUIFLAG_DPI_AWARE`，`ExecWB(OLECMDID_OPTICAL_ZOOM, scale×100)`。
  `WM_DPICHANGED` 时调用 `dpi::OnDpiChanged` 后重新设置。
- **Rationale**: `DUI_FORCE_SCALE`（测试 / 截图）与实际显示器 DPI 不同时，网页也与原生控件一致。

## R6 网页脚本（ES5，IE11 与 Chromium 通用）

- **Decision**: `window.checkAgreement = function () { ... return boolean; }`；条款是 `<label class="clause"><input type="checkbox" aria-label="条款 1">…`。
  未勾选条款加 `.highlight`；`change` 事件中勾选 → 移除 `.highlight`，取消勾选 → 不处理（FR-010）。toast 为 `role="alert"` 的固定定位元素，
  3 秒后淡出；`checkAgreement` 再次调用时重置计时。第一条未勾选条款不在可见区域时才 `scrollIntoView`（标题保持可见；平滑滚动仅在允许动画时）。
  不使用箭头函数、`let/const`、模板字符串；类名用 `className` 字符串操作（不依赖 `classList`）。
- **动画开关**: 插件把 `SPI_GETCLIENTAREAANIMATION` 结果作为 `<html class="no-motion">` 写入（`{{motion}}` 占位符），CSS 在 `.no-motion` 下去掉过渡。

## R7 焦点与键盘

- **Decision**: 打开时焦点进网页（WebView2 `MoveFocus(PROGRAMMATIC)`；IE `SetFocus` 到控件窗口）。原生侧 Tab 顺序：不同意 → 同意 → 网页。
  WebView2 网页 Tab 出界时 `MoveFocusRequested(NEXT/PREVIOUS)` → 聚焦对应按钮。IE：Tab 先交给 IE 的加速键处理（页面内移动），
  IE 不处理时（已到最后一项）由窗口的预处理把焦点移到按钮。Esc 在任何位置 = 不同意。

## R8 SDK 获取（可重复构建）

- **Decision**: `cmake/webview2.cmake`（CMake 配置时执行，单独 `cmake --preset` 也成立）：先找
  `%USERPROFILE%\.nuget\packages\microsoft.web.webview2\1.0.2903.40`，否则下载
  `https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/1.0.2903.40` 到 `build/_deps/`，以 `EXPECTED_HASH SHA512=…` 校验后只解压
  `build/native/x86/*`；`-DWEBVIEW2_SDK_DIR=` 可覆盖。版本同时记在 `scripts/Toolchain.psm1` 的固定版本表。
  头文件用 DuiLib 目录里的 SDK 副本（`UIlib.h` 已经包含它，避免同一翻译单元重复定义）。

## R9 测试

- **Decision**: 协议窗口是安装窗口的 owned 窗口，UIA 把它列为安装窗口元素的子元素（不在桌面根下）。
  - WebView2：Chromium 的 UIA 树直接给出 7 个 `CheckBox`（名称“条款 1..7”）与 toast 文本；测试用 `Toggle` 勾选、按名称读取 toast。
  - IE：mshtml 的内容在本宿主下没有暴露给 UIA（只有 `Internet Explorer_Server` 窗格）；测试改用 `WM_HTML_GETOBJECT` +
    `ObjectFromLresult` 跨进程取得 DOM，用 `input.click()` 勾选，读取 `.highlight` 类验证 FR-010。
  - 后端由 `DUI_AGREEMENT_ENGINE=ie` 强制（FR-019），并用网页子窗口类名（`Chrome_WidgetWin_1` / `Internet Explorer_Server`）断言。
  - 不投递 Tab / 空格：测试时窗口不在前台，IE 的加速键处理要求焦点在它的窗口内，投递的 Tab 会被当作“离开网页”。
- **已知限制**: IE 兜底下，读屏软件能否读到网页内容取决于 mshtml 自己的 MSAA 支持；本机 UIA 检查没有看到网页子元素（WebView2 正常）。

## R10 Windows 10 1507 兼容（2026-11-12）

- **问题**: `GetDpiForWindow` / `GetDpiForSystem` 自 Windows 10 1607 起才有。静态导入使 `DuiInstaller.dll` 在 1507 上整体加载失败，
  NSIS 不调用 `Init`，`Pop` 弹出的是自己压入的参数 `$LANGUAGE`，于是提示“无法加载安装界面： 2052”。
- **Decision**: `dpi::WindowDpi` / `dpi::SystemDpi` 用 `GetProcAddress` 查找，缺失时退回 `GetDpiForMonitor`（8.1+）/ 屏幕 DC。
  `scripts/verify-imports.ps1`（`build.ps1` 在 CMake 构建后调用）用 `dumpbin /imports` 检查两个插件，出现 1507 之后的 DPI 等 API 即失败。
- **Alternatives**: 延迟加载（`/DELAYLOAD:user32.dll`）——user32 不适合延迟加载，且仍需在调用处判断是否存在。

## R11 原生文字渲染（2026-11-12）

- **问题**: 字体解析无误（GDI+ 得到的就是 Microsoft YaHei UI Regular），但 GDI+ 的灰度抗锯齿（`AntiAliasGridFit`）让笔画很浅，观感接近 Light。
- **Decision**: 文字使用 `TextRenderingHintClearTypeGridFit`（`gfx::PrepareText`，绘制与测量一致）。所有文字都画在不透明背景上；在分层主窗口中
  实测 ClearType 生效（出现彩色边缘像素）且没有透明洞。形状仍用灰度抗锯齿。
- **Alternatives**: 降低 `TextContrast`（变化很小）；用路径描边加粗（不再是 Regular 字形）；改用 DirectWrite（改动过大）。

## R12 角上按钮与圆角裁切（2026-11-12）

- **问题**: 关闭按钮的悬停背景自带右上圆角，窗口为直角时（Windows 10 上的协议窗口，没有 DWM 圆角）露出空白角。
- **Decision**: 按钮背景一律直角，由外形裁切：主窗口 `RootUI` 圆角遮罩（已有）、协议窗口 DWM、`RoundBox` 用圆角区域裁切子控件后再画抗锯齿边框。

## R13 已安装标记文件（2026-11-12）

- **Decision**: “是否跳过协议”属于安装逻辑，由 NSIS 判断（原则 I）：插件在显示协议前调用新回调 `agreement`（契约 2.1.0），NSIS 的
  `DuiAgreementCheck` 逐行读取 `~/ABCD_INSTALLED_FLAG.txt`，包含 `1234` 即 `skip`。文件在安装区段最后写入（`1234`），随用户配置保留 / 删除。
- **测试隔离**: 测试构建从 `ABCD_FLAG_DIR` 读取目录；`Smoke.psm1` 为会话设置该变量（静默安装 / 卸载继承），`Start-Installer` 每次启动用新目录，
  避免上一个测试留下的标记让协议被跳过，也不碰真实主目录。
- **Alternatives**: 插件自己检查文件——把安装逻辑放进 UI 层，违反原则 I；`Init` 时一次性传入——不满足“点击时判断”。

## R14 “卸载完成”的时机（2026-11-12）

- **Decision**: `ShimmerProgressUI` 的帧回调在进度页期间持续调用 `UpdateStatus`；卸载已完成、显示到 100% 且 `ShimmerModel::IsFinished`
  （`FinishShimmer` 之后最后一次扫光结束）时，状态文字换成 `un.progress.done`。不需要额外定时器，也不推迟“下一步”的解锁。
