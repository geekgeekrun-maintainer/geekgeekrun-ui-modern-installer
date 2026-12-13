# Phase 0 Research: 现代化安装向导界面

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-10

所有结论均已对照上游源码 / 官方文档核实（核实日期 2026-11-10）：
- NSIS 官方文档 Chapter 4 / Appendix F（最新稳定版 3.13，2026-09-27 发布）
- DuiLib_Ultimate `master` @ `6c06c41bb1dd543a78079f763f661670f2661489`（2026-08-03）

---

## R1. NSIS 版本与安装器架构位数

- **Decision**: 固定 NSIS **3.13**，使用默认 `x86-unicode` 目标；UI 插件 DLL 以 **Win32 (x86) Unicode**
  编译。产品文件安装到 64 位位置（`$PROGRAMFILES64`、`SetRegView 64`）。
- **Rationale**: 官方发行包只带 x86 存根，x86 安装器可在所有 x64 Windows 上运行；插件位数必须与
  exehead 一致。Constitution 的 “x64 目标平台” 指被安装产品与运行系统，安装器本身位数不影响用户。
- **Alternatives**: 自编译 amd64 存根（`Target amd64-unicode`）——需要自建 NSIS，违背原则 VII，否决。

## R2. Per-Monitor DPI 感知如何通过 manifest 声明（原则 VI）

- **发现**: NSIS 3.13 只提供 `ManifestDPIAware notset|true|false`，`true` 仅生成
  `<dpiAware>true</dpiAware>`（System aware），**没有** `ManifestDPIAwareness` 指令；
  `PEAddResource` 文档明确“不支持替换 NSIS 标准资源”（manifest 属于标准资源）。
- **Decision**: 使用 `!packhdr` 在 makensis 压缩数据之前处理 exehead，调用 Windows SDK 的 `mt.exe`
  把 `installer/manifest/dpi.manifest` **合并**进 exehead 的 manifest：
  ```nsis
  ManifestDPIAware true            ; 基线（System aware），合并后被覆盖
  !packhdr "$%TEMP%\exehead.tmp" '"${MT_EXE}" -nologo -manifest "dpi.manifest" \
           -inputresource:"$%TEMP%\exehead.tmp";#1 -outputresource:"$%TEMP%\exehead.tmp";#1'
  ```
  `dpi.manifest` 内容：`<dpiAware>true/pm</dpiAware>` + `<dpiAwareness>PerMonitorV2, PerMonitor</dpiAwareness>`
  （Win10 1703+ 使用 PMv2，较旧系统回退 PM）。
- **Verification**: 作为第一个 spike 任务——构建后用 `mt -inputresource:setup.exe;#1 -out:x.manifest`
  检查合并结果，并在运行时用 `GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext())`
  断言为 PMv2。
- **Spike 结论（T009，2026-11-10，✅ 通过，不需要回退方案）**:
  - `installer/spike/dpi-spike.nsi` 在 `ManifestDPIAware notset` 与 `true` 两种基线下，合并后的 manifest 都是
    `<dpiAware>true/pm</dpiAware>` + `<dpiAwareness>PerMonitorV2, PerMonitor</dpiAwareness>`；运行时
    `GetAwarenessFromDpiAwarenessContext` = 2（Per-Monitor），`AreDpiAwarenessContextsEqual(ctx, PMv2)` = 1。
    安装包 CRC 正常、可运行。
  - 实际做法改为 `!packhdr` 调用 `installer/tools/merge-manifest.ps1`：先提取 exehead 的 manifest，删除 NSIS
    写入的 `windowsSettings`，再与 `dpi.manifest` 合并写回，避免两个 `dpiAware` 冲突，并记录每一步的退出码。
  - 踩坑：makensis 的 `${__FILEDIR__}` 在以**相对路径**指定 .nsi 时会把目录拼接两次，导致 mt.exe 找不到
    manifest（退出码 31）。`build.ps1` 一律以绝对路径调用 makensis。
  - `scripts/verify-manifest.ps1` 在每次构建后校验 `PerMonitorV2`。
- **Fallback**（若 `!packhdr` 方案不可行）: 在 `.onInit` 中（NSIS 尚未创建任何窗口）由插件调用
  `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)`。这与原则 VI 的 “MUST 通过 manifest 声明” 冲突，
  届时需要 PATCH 修订 Constitution（窗口创建之前的调用在效果上等价）。
- **Alternatives**: 编译后用 `mt.exe`/`rcedit` 改 setup.exe——会破坏 NSIS 附加数据与 CRC，否决。

## R3. Duilib 窗口如何承载 NSIS 的页面流程

- **Decision**: **“NSIS 页面驱动 + 插件单窗口呈现”**：
  1. `.onGUIInit`：插件 `Init` 隐藏 NSIS 主窗口（移出屏幕、`WS_EX_LAYERED` alpha 0、`WS_EX_TOOLWINDOW`），
     创建唯一的 Duilib 顶层窗口（`WS_EX_APPWINDOW`，承担任务栏按钮）。
  2. `Page custom WelcomeCreate`：`DuiInstaller::ShowWelcome` 在插件内运行**模态消息循环**直到用户点击
     “开始安装”或确认退出，再把结果压栈返回；create 函数未创建 NSIS 对话框，因此 NSIS 自动前进到下一页。
  3. `Page instfiles "" InstShow`：show 回调中 `DuiInstaller::AttachProgress` 子类化 instfiles 内层对话框的
     进度条（ID 1004），把 `PBM_SETPOS`（范围 0–30000）转发给 UI；NSIS 照常在**自己的工作线程**执行 Section。
     `AutoCloseWindow true` 使安装完成后自动进入下一页。
  4. `Page custom FinishCreate`：`DuiInstaller::ShowFinish` 同样模态运行，返回用户选择。
- **Rationale**: 安装逻辑 100% 留在 NSIS Section 中（原则 I）；耗时操作天然在 NSIS 工作线程（原则 II）；
  静默安装时页面与 `.onGUIInit` 都不执行，插件不加载（原则 I）。这也是成熟换肤插件采用的模式。
- **Alternatives**: 插件内自己开线程调用 `ExecuteCodeSegment` 执行安装函数——NSIS 运行时不是线程安全的，
  且绕开了 instfiles 的进度机制，否决。

## R4. 消息循环与键盘（Tab / Alt 快捷键）

- **发现**: Duilib 的 Tab 导航与快捷键依赖 `CPaintManagerUI::TranslateMessage`（`MessageLoop` 中调用），
  而 instfiles 阶段消息循环属于 NSIS（`IsDialogMessage` → `Translate` → `Dispatch`）。
  DuiLib_Ultimate 已有 `WM_SYSCHAR` + 控件 `shortcut` 属性的快捷键查找。
- **Decision**: 插件在 UI 线程安装 `WH_GETMESSAGE` 线程钩子，对发往本窗口的消息调用
  `CPaintManagerUI::TranslateMessage`；插件自己的模态循环直接调用。控件使用 `shortcut="B"` 等属性实现 Alt 快捷键。

## R5. 圆角、阴影、渐变与文字（图1–图5 视觉）

- **发现**: DuiLib_Ultimate 支持分层窗口（`SetLayered` / `UpdateLayeredWindow`）、GDI+ 文字渲染
  （`GetGdiplusTextRenderingHint`，解决分层窗口 GDI 文字 alpha 为 0 的问题）、`CShadowUI`（独立分层阴影窗口，
  支持算法阴影与九宫格图片阴影，**未做 DPI 缩放**）。`CRenderEngine::DrawGradient` 仅支持双色水平/垂直渐变。
  分层模式下 `CEditUI` 的原生编辑框以 `WS_POPUP` 创建，可正常显示。
- **Decision**:
  - 主窗口使用**分层窗口**（逐像素 alpha），圆角由自绘裁剪路径实现（抗锯齿），文字使用 GDI+ 渲染。
  - 阴影使用 `CShadowUI` 算法模式（无位图）；以补丁形式让阴影尺寸 / 偏移随 DPI 缩放
    （`patches/duilib/0001-shadow-dpi.patch`）。
  - 斜向多色渐变（主按钮、进度条、悬停渐隐背景）由自定义控件用 GDI+ `LinearGradientBrush` 绘制。
  - 图标（最小化、关闭、箭头、复选框勾）用 GDI+ 矢量绘制，不使用位图，避免多倍率资源。
- **Risk**: 分层窗口每帧需整窗 `UpdateLayeredWindow`，250% 下约 1900×1225 像素。spike 任务测量轮播 + 扫光
  同时运行时的 CPU 与帧间隔；若不达标（SC-004），回退为非分层窗口 + Win11 DWM 圆角 / Win10 `SetWindowRgn`。
- **Alternatives**: 仅 Win11 DWM 圆角+阴影——Win10 无效果，违背原则 IV 的一致性要求，作为回退。
- **Spike 结论（T010，2026-11-10，✅ 通过，保留分层窗口）**: `tests/perf/layered_perf.exe` 模拟进度页最重的情形
  （两张全宽位图横向滑动 + GDI+ 渐变进度条 + 径向扫光，整窗每帧重绘），在 20 逻辑核心的开发机上：

  | 缩放 | 窗口像素 | 定时器 | 帧间隔 p50 / p95 / p99 | CPU（整机 / 单核） |
  |------|----------|--------|------------------------|--------------------|
  | 100% | 760×490 | 16 ms | 30.5 / 32.1 / 44.9 ms | 0.1% / 2.8% |
  | 250% | 1900×1225 | 16 ms | 30.3 / 32.2 / 45.6 ms | 0.8% / 16.1% |
  | 100% | 760×490 | **10 ms** | 15.5 / 16.4 / 30.1 ms | 0.3% / 6.3% |
  | 250% | 1900×1225 | **10 ms** | 15.5 / 16.6 / 28.4 ms | 0.9% / 19.0% |

  - 帧率瓶颈是 USER 定时器的 15.6 ms 粒度，而不是绘制：`SetTimer(16)` 会被取整到两个 tick（约 31 ms），
    `SetTimer(10)` 取整到一个 tick（约 15.6 ms，即约 60 fps）。因此**所有动画定时器改用 10 ms**。
  - 250% 下每帧绘制开销远低于一个 tick，单核占用 19%、整机 0.9%，不需要回退方案。
  - 验收阈值据此确定（`/speckit-analyze` F4）：p95 帧间隔 ≤ 20 ms，CPU 以整机占比计 ≤ 15%。

## R6. 动画（轮播、扫光、页面过渡）

- **Decision**: 自定义控件 `CarouselUI`、`ShimmerProgressUI` 基于 Duilib 控件定时器（`SetTimer`；
  淡出淡入期间 10 ms，轮播静止时 100 ms 检查 4 s 边界；实际按 15.6 ms 的系统 tick 触发，见 R5 spike 结论）驱动，
  但**动画位置按真实时间计算**（`QueryPerformanceCounter`），定时器抖动不影响速度；
  轮播下一次切换时刻按“上次计划时刻 + 4 s”累计，避免漂移（SC-003）。
  纯逻辑（状态机、时间→位置映射、缓动函数）放在 `ui/src/core/`，与绘制分离以便单元测试。
- **Reduced motion**: 读取 `SPI_GETCLIENTAREAANIMATION`；关闭时无页面过渡（FR-054）。2026-11-11 起扫光与
  轮播淡出淡入不受此设置影响（表示安装仍在进行，见 R16）。
- **Alternatives**: 复用 `CAnimationTabLayoutUI`——不支持方向控制与首尾无缝循环，否决。

## R7. 多语言

- **发现**: DuiLib_Ultimate `CResourceManager` 提供 `LoadLanguage(xml)`、`GetText(id)` 与
  `IQueryControlText` 接口。NSIS 在 `.onInit` 前按系统 UI 语言选择 `$LANGUAGE`，无匹配时使用**第一个**
  `LoadLanguageFile` 加载的语言。
- **Decision**: NSIS 先加载 English、再加载 SimpChinese（满足“其他语言回退英文”）；`$LANGUAGE`（1033 / 2052）
  传给插件 `Init`，插件加载皮肤内的 `lang/<langid>.xml`。安装阶段文字由 NSIS `LangString` 提供，
  通过 `SetStage` 传入，保持“语言选择的唯一来源是 NSIS”。

## R8. 错误处理与回滚（FR-030）

- **Decision**:
  - 文件释放统一经宏 `DuiFile`：`SetOverwrite try` + `File`，失败时（错误标志）调用
    `DuiInstaller::AskRetry "<原因>"`（插件把请求从 NSIS 工作线程 `SendMessage` 到 UI 线程，显示应用内错误对话框，
    阻塞等待“重试 / 退出”）；重试则重新执行 `File`。
  - 每个成功释放的文件路径追加到 `$INSTDIR\dui-install.log`；Section 开头先写卸载程序。
  - 选择退出 → `Abort` → `.onInstFailed` 中静默执行 `uninstall.exe /S _?=$INSTDIR` 按日志删除（只删本次写入的文件，
    不会误删用户已有目录中的文件），然后退出。
- **Alternatives**: NSIS 默认的 Abort/Retry/Ignore 原生消息框——不符合 FR-030“在安装器内显示”，否决。
- **Open question（`/speckit-analyze` C2）**: NSIS 文档只保证 `SetOverwrite try` 在“无法覆盖”时设置错误标志，
  其他失败（目标只读、目录拒绝写入、磁盘写满）是否也只设错误标志而不弹原生对话框尚未验证。
  由 Phase 2 的 spike（`installer/spike/file-errors.nsi`）逐一验证 4 种失败，结论写回本节。
- **Fallback**（任一失败会弹原生框时）: 插件在首次从 NSIS 工作线程收到 `SetStage` 调用时，为该线程安装
  `WH_CBT` 线程钩子，拦截 NSIS 创建的 `#32770` 消息框，改用应用内 RetryDialog 显示，并把用户选择映射回
  `IDRETRY` / `IDABORT`（忽略按钮不提供）。
- **Spike 结论（T011，2026-11-10）**: `scripts/spike-file-errors.ps1` 以**非静默**方式运行
  `installer/spike/file-errors.nsi` 并监视原生对话框：

  | 场景 | 错误标志 | 原生对话框 |
  |------|----------|------------|
  | (a) 目标文件被独占打开 | ✅ 设置 | 无 |
  | (b) 目标文件只读 | ✅ 设置 | 无 |
  | (c) 目录拒绝写入（icacls deny W,AD） | ✅ 设置 | 无 |
  | (d) 磁盘写满 | — | 本机会话未提权，无法用 diskpart 建 VHD，**未实测** |

  对照 NSIS 3.13 源码 `Source/exehead/exec.c` 的 `EW_EXTRACTFILE`：**打开文件失败**时，`try` 模式只设置错误
  标志（与实测一致）；**写入过程中失败**（`ret == -2` 磁盘写满，或解压错误）时，NSIS 会弹出
  `MB_OK|MB_ICONSTOP` 的原生消息框（`LANG_ERRORWRITING` / `LANG_ERRORDECOMPRESSING`），随后以 `EXEC_ERROR`
  终止安装，**不可重试**。
- **最终决定**:
  - 打开失败（a/b/c）→ `DuiFile` 宏的 “重试 / 退出” 流程（不变）。
  - 写入失败（d 等）→ 启用 Fallback，但调整为：在 NSIS 工作线程上安装 `WH_CALLWNDPROCRET` 线程钩子，捕获
    原生消息框的 `WM_INITDIALOG`，读取其正文（静态控件 ID `0xFFFF`），把消息框移出屏幕并设为透明，在应用内
    显示只有 “退出” 按钮的错误对话框（阻塞工作线程，封送到 UI 线程），用户确认后向消息框发送
    `WM_COMMAND IDOK`；NSIS 随后终止安装并进入 `.onInstFailed` 回滚。

## R9. 前置校验（FR-015）

- **Decision**: 插件在用户点击“开始安装”后，把路径写入 `$INSTDIR`，调用 NSIS 回调函数 `DuiValidate`
  （通过 `GetFunctionAddress` 注册，插件用 `ExecuteCodeSegment` 调用）。NSIS 用 `${DriveSpace}`、
  `SectionGetSize`、试写临时文件完成校验，把结果码写入 `$R9`。路径合法性（非法字符、相对路径）这种纯文本规则
  由插件的 `core/PathRules` 先行检查，提供即时提示。
- **Rationale**: 磁盘与权限判断属于安装逻辑，留在 NSIS（原则 I）。

## R10. “立刻启动”以普通用户权限运行（FR-043）

- **Decision**: 安装器以管理员运行（`RequestExecutionLevel admin`）。启动产品使用
  `Exec '"$WINDIR\explorer.exe" "$INSTDIR\abcd.exe"'`，由已运行的 Explorer 以当前用户的非提升令牌启动。
- **Limitation**: 无法传递命令行参数、无法得知启动结果。演示产品不需要参数；“启动失败”提示改为检测
  `abcd.exe` 是否存在。
- **Alternatives**: StdUtils `ExecShellAsUser`——功能更完整，但引入第三方二进制依赖（原则 VII），需要时再引入。

## R11. 可访问性（FR-052）

- **发现**: DuiLib_Ultimate 无 `WM_GETOBJECT` / `IAccessible` 支持（无窗口控件对读屏软件不可见）。
- **Decision**: 插件实现轻量 MSAA 服务端 `AccessibleWindow`：响应 `WM_GETOBJECT(OBJID_CLIENT)`，以扁平子元素
  列表暴露当前页面可交互控件的 名称 / 角色 / 状态 / 位置 / 默认动作，焦点变化时 `NotifyWinEvent(EVENT_OBJECT_FOCUS)`。
  UIA 客户端通过 MSAA 代理即可读取。
- **Bonus**: 同一套暴露信息被 UI 自动化测试（PowerShell + UIAutomationClient）复用，见 R13。

## R12. 位图资源与体积预算（原则 III、VI）

- **Decision**:
  - 只有头图、轮播图、完成页背景使用位图；均为**照片类内容，使用 JPEG（q85）**，每张提供
    1x / @125 / @150 / @175 / @200 / @250 共 6 个倍率。
  - 占位图由 `scripts/gen-placeholders.ps1` 程序化生成（渐变 + 居中文字“轮播图N”）。
  - 估算：单张 250% 约 1900×900 JPEG ≈ 60 KB，6 个倍率合计 ≈ 150 KB；6 组图片 ≈ 0.9 MB。
    DuiLib 静态链接 + 插件代码 ≈ 0.8 MB（LZMA 后约 0.4 MB）。总增量预计 ≈ 1.4 MB < 3 MB 预算。
  - `scripts/check-assets.ps1` 校验所有位图的倍率齐全；`scripts/size-report.ps1` 对比同 payload 的
    基线安装包输出体积增量。基线按 Constitution 原则 III 的口径使用**经典 MUI2**：`/DBASELINE` 时不加载插件，
    `!include MUI2.nsh`，页面为 `MUI_PAGE_DIRECTORY` → `MUI_PAGE_INSTFILES` → `MUI_PAGE_FINISH`，
    `MUI_LANGUAGE "English"` / `"SimpChinese"`，payload 与正式包相同（`/speckit-analyze` D2）。
- **Alternatives**: PNG 渐变占位图——估算 6 组 × 6 倍率超过 4 MB，超出预算，否决。

## R13. 测试策略（原则 V）

- **Decision**:
  - **单元测试**: doctest（单头文件，git submodule 固定版本）测试 `ui/src/core/`：路径规则、轮播状态机、
    扫光时间映射、进度映射、DPI 缩放取整。
  - **契约测试**: `tests/contract/*.nsi` 最小脚本逐个调用插件导出函数；插件支持环境变量
    `DUI_AUTOMATION=1`，此时模态页面通过 UIA 默认动作驱动；Pester 断言栈 / 变量结果。
  - **冒烟测试**: Pester：`setup.exe /S` → 校验文件、注册表、快捷方式 → `uninstall.exe /S` → 校验无残留；
    另有 UI 路径：UIA 驱动 首页 → 进度 → 完成。可选在 Windows Sandbox 中运行（`tests/smoke/sandbox.wsb`）。
  - **DPI 截图**: `scripts/dpi-screens.ps1` 以 `DUI_FORCE_SCALE=100|150|200|250` 启动并用 `PrintWindow`
    截取三页；跨显示器拖动为人工核对项。

## R14. 工具链固定

Constitution 原则 V 要求工具链版本“在仓库中固定”，因此下表都是精确版本，不使用范围
（`/speckit-analyze` D1）。

| 工具 | 版本 | 固定方式 |
|------|------|----------|
| NSIS | **3.13** | `scripts/build.ps1` 检查 `makensis /VERSION` = `v3.13`，不符即失败 |
| Visual Studio | 2022 **17.14**，MSVC 工具集 **v143 / 14.44** | `CMakePresets.json`：`"toolset": {"value": "v143,version=14.44", "strategy": "set"}`；build.ps1 用 vswhere 校验 VS 17.14 与 `VC\Tools\MSVC\14.44.*` |
| Windows SDK | **10.0.22621.0** | `CMakePresets.json`：`CMAKE_SYSTEM_VERSION=10.0.22621.0`（`mt.exe` 也取自该版本）；build.ps1 校验目录存在 |
| CMake | **3.31.x**（使用 VS 17.14 自带的 CMake） | `cmake_minimum_required(VERSION 3.31)`；build.ps1 优先使用 VS 自带 cmake 并校验主次版本 |
| DuiLib_Ultimate | `6c06c41` | git submodule `third_party/duilib` |
| NSIS 插件 API 源码 | NSIS 3.13（`kichik/nsis` 标签 `v313`） | 固定拷贝 `third_party/nsis-pluginapi/`（见 R15） |
| doctest | 2.4.11 | git submodule `third_party/doctest` |
| Pester | 5.x | `tests/requirements.psd1` |

## R16. 实现阶段的发现（/speckit-implement，2026-11-10）

| 发现 | 影响 | 处理 |
|------|------|------|
| CMake ≥ 3.27（CMP0149）的 VS 生成器不再用 `CMAKE_SYSTEM_VERSION` 选择 SDK | SDK 实际用了最新的 10.0.26100 | `CMakePresets.json` 的 architecture 改为 `Win32,version=10.0.22621.0` |
| DuiLib 源码为 GBK；依赖 `min/max` 宏；C++17 下 `byte` 与 `std::byte` 冲突 | 编译失败 | DuiLib 目标 `/source-charset:.936`、`_HAS_STD_BYTE=0`，`NOMINMAX` 只用于自己的纯逻辑库 |
| `<Include>` 丢弃被包含文件的根元素 | 页面结构错乱、对话框层可见 | 被包含文件统一以 `<Window>` 包装（skin-resources 契约） |
| `Box` 是 DuiLib 内置控件名 | 自定义控件未生效 | 改名 `RoundBox` |
| DuiLib 的 Alt 快捷键查找不检查可见性 | 隐藏页面的按钮可被 Alt+X 触发 | 插件自行处理 `WM_SYSCHAR`，只查找可见控件（Keyboard 冒烟测试覆盖） |
| 仅响应 `OBJID_CLIENT` 时 UIA 不一定使用 MSAA 代理 | UIA 时而只看到一个空 Pane | 同时响应 `UiaRootObjectId`（`UiaProviderFromIAccessible`） |
| 界面模式下 NSIS 只有在按下 instfiles 页 “取消” 后才调用 `.onInstFailed` | 选择“退出”后安装器挂起 | 插件在 NSIS 启用取消按钮后自动按下（Rollback 冒烟测试覆盖） |
| 开发机关闭了 Windows “动画效果”（`SPI_GETCLIENTAREAANIMATION = FALSE`） | 扫光与轮播滑动按 FR-054 被关闭 | 行为正确；新增 `DUI_MOTION=on/off` 仅供测试 / 截图覆盖 |
| 由后台进程启动的安装器拿不到前台（前台锁） | 系统级模拟按键会打到其它程序 | 键盘测试改为向安装器窗口投递 `WM_KEYDOWN` / `WM_SYSCHAR`，走同一条键盘处理路径 |
| Firefox payload 自带 `install.log` | 与安装器打开中的日志同名，写入失败 | 日志改名 `dui-install.log`；`gen-payload.ps1` 拒绝包含保留文件名的 payload |
| `/SOLID` LZMA 下卸载程序数据位于压缩流末尾 | Section 开头 `WriteUninstaller` 会先解压全部 335 MB，“准备安装(1%)” 停留约 7 s | `WriteUninstaller` 移到文件之后；回滚不再依赖 uninstall.exe，安装器与卸载程序共用 `DuiRemoveLogged` 宏 |
| 对话框里的长路径没有空格 | GDI+ 找不到换行点而截断 | 显示时在 `\` 后插入零宽空格（真正原因见下方 `valign` 一行） |
| Label 的 `valign` 属性会清除 `DT_WORDBREAK`（评审反馈，2026-11-11） | 协议正文不换行，超出部分被裁掉 | `dlg_text` 把 `wordbreak` 写在 `valign` 之后；写入 skin-resources 契约 |
| DuiLib 的 `TranslateMessage` 用 `GetParent()` 判断子窗口，而弹出窗口的 `GetParent()` 返回所有者（评审反馈） | 文件夹选择器里按 Esc 被安装器当成“退出”，弹出退出确认 | 消息钩子只把根窗口为安装器窗口的消息交给 DuiLib |
| `WindowImplBase::OnSize` 总设置矩形窗口区域，阴影据此挖空（评审反馈） | 圆角外侧四个小角没有阴影，透出桌面（白角） | `0002-shadow-round-corners.patch`：阴影按 `Root radius` 的圆角矩形挖空 |
| 零宽原生滚动条（评审反馈） | 自绘滑块无法拖动，只能滚轮 | `ScrollArea` 自己处理滑块拖动和轨道点击 |
| 系统“动画效果”关闭时扫光不显示（评审反馈，2026-11-11） | 用户认为扫光消失是缺陷 | 决定：扫光与轮播淡出淡入始终播放，只有窗口 / 页面淡入淡出跟随该设置；`DUI_MOTION=off` 仍可关闭扫光（测试用） |
| 轮播改为进度驱动（评审反馈） | 时间驱动的 5 s 轮换与箭头 / 圆点被删除 | `CarouselModel` 重写：`IndexFor(percent)` + 300 ms 淡出淡入；进度页每帧调用 `SetProgress` |
| 轮播改回时间驱动（2026-12-13） | 每 4 秒循环一次，与安装进度解耦 | `CarouselModel` 用 `Tick(now)` + `SlideDuration = 4 s`；`CarouselUI` 静止时 100 ms 检查边界，淡出时 10 ms 重绘 |
| NSIS 只在指令之间更新进度 | 单个超大文件（Firefox `xul.dll` ≈150 MB）解压期间进度停留数秒 | NSIS 自身限制；扫光与轮播持续运动，界面不会显得卡死（FR-027 的目的） |

## R15. NSIS 插件 API 的来源

- **发现**: NSIS 3.13 安装目录的 `Examples/Plugin/nsis/` 只有 `pluginapi.h`、`api.h`、`nsis_tchar.h` 和
  预编译的 `pluginapi-x86-unicode.lib`，**没有 `pluginapi.c`**（已在本机 NSIS 3.13 上核实）。
  预编译 lib 的 C 运行库类型未知，与 `/MT` 混用可能产生 `LNK4098` 等链接冲突。
- **Decision**: 从 NSIS 官方 GitHub 镜像 `kichik/nsis` 标签 `v313` 的 `Contrib/ExDLL/` 复制
  `pluginapi.c`、`pluginapi.h`、`api.h`、`nsis_tchar.h` 到 `third_party/nsis-pluginapi/`（zlib 许可证，
  附 `README.md` 注明来源与标签），与插件一起以 `/MT` 编译。构建不再依赖 NSIS 安装目录中的插件 API 文件。
