---

description: "Task list for 001-modern-installer-ui"
---

# Tasks: 现代化安装向导界面

**Input**: Design documents from `specs/001-modern-installer-ui/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md),
[contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: 包含。Constitution 原则 V 要求每个 feature 都有冒烟测试和插件契约测试；纯逻辑（`ui/src/core`）用 doctest
做单元测试。每个故事里的测试任务要先写，并确认在实现前是失败的。

**Organization**: 按用户故事分组。阶段按优先级排列：US1(P1) → US2(P2) → US3(P2) → US5(P2) → US4(P3)。
故事标签沿用 spec.md 的编号。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件，不依赖未完成的任务）
- **[Story]**: 所属用户故事（US1–US5）
- 路径均相对仓库根目录

## Path Conventions

- `installer/`：NSIS 脚本；`ui/`：DuiInstaller.dll（Win32 Unicode，/MT）；`demo-app/`：演示 payload
- `ui/src/core/`：纯逻辑，不依赖窗口；`ui/skin/`：皮肤（打包后嵌入 DLL）
- `tests/unit/`：doctest；`tests/contract/`、`tests/smoke/`：Pester 5
- 一律以 Release 预设 `win32-release` 构建，入口是 `scripts/build.ps1`

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: 仓库骨架、依赖、工具链

- [X] T001 按 plan.md 的 “Source Code” 创建目录骨架：`installer/{include,lang,manifest}`、`ui/src/{plugin,app,controls,core,dpi,a11y}`、`ui/skin/{lang,license,images}`、`ui/res`、`demo-app`、`scripts`、`tests/{unit,contract,smoke}`、`docs`、`patches/duilib`，空目录放 `.gitkeep`
- [X] T002 添加 git submodule：`third_party/duilib`（https://github.com/qdtroy/DuiLib_Ultimate，检出 `6c06c41bb1dd543a78079f763f661670f2661489`）和 `third_party/doctest`（https://github.com/doctest/doctest，标签 `v2.4.11`），写入 `.gitmodules`；从 https://github.com/kichik/nsis 标签 `v313` 的 `Contrib/ExDLL/` 复制 `pluginapi.c`、`pluginapi.h`、`api.h`、`nsis_tchar.h` 到 `third_party/nsis-pluginapi/`，并新建 `third_party/nsis-pluginapi/README.md` 注明来源仓库、标签和 zlib 许可证（research R15）
- [X] T003 创建顶层 `CMakeLists.txt` 和 `CMakePresets.json`：生成器 “Visual Studio 17 2022”，`"architecture": {"value": "Win32", "strategy": "set"}`，`"toolset": {"value": "v143,version=14.44", "strategy": "set"}`，cache 变量 `CMAKE_SYSTEM_VERSION=10.0.22621.0`；预设 `win32-release` / `win32-debug`；`CMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded$<$<CONFIG:Debug>:Debug>`；全局定义 `UNICODE`、`_UNICODE`、`WIN32_LEAN_AND_MEAN`、`NOMINMAX`；子目录 `ui`、`demo-app`、`tests/unit`（`BUILD_TESTING` 控制）；`cmake_minimum_required(VERSION 3.31)`（版本固定见 research R14）
- [X] T004 [P] 创建 `cmake/duilib.cmake`：把 `third_party/duilib/DuiLib` 编译为静态库 `duilib`（定义 `UILIB_STATIC`；排除 Demos），configure 前用 `git apply --check` / `git apply` 应用 `patches/duilib/*.patch`（已应用则跳过）；被顶层 CMakeLists 引用
- [X] T005 [P] 创建演示 payload `demo-app/main.cpp` 和 `demo-app/CMakeLists.txt`：最小 Win32 窗口程序 `abcd.exe`（标题 “ABCD Demo”，居中显示 “ABCD is running”，嵌入 PerMonitorV2 manifest），并附带 `demo-app/readme.txt`
- [X] T006 [P] 添加 `.editorconfig`（UTF-8、CRLF、C++/nsi 4 空格缩进）和 `.clang-format`（基于 Microsoft 风格，列宽 120）
- [X] T007 [P] 创建 `tests/requirements.psd1`（Pester ≥ 5.5）、`tests/unit/CMakeLists.txt`（doctest 测试可执行文件 `core_tests`，源文件 `tests/unit/main.cpp` 定义 `DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN`，链接 `ui/src/core` 的静态库 `duicore`，注册到 ctest）
- [X] T008 创建 `scripts/build.ps1` 骨架：参数 `-Config Release|Debug`、`-SkipTests`；逐项校验固定的工具链版本（research R14），任一不符即给出明确提示并退出：`makensis /VERSION` = `v3.13`（`NSIS_DIR` 环境变量或默认安装路径）；用 vswhere 找到 VS 2022 17.14，且 `VC\Tools\MSVC\14.44.*` 存在；`Windows Kits\10\bin\10.0.22621.0` 存在；优先使用 VS 自带 cmake，且版本为 3.31.x；`mt.exe` 取自 `Windows Kits\10\bin\10.0.22621.0\x86`；然后执行 `cmake --preset` 与 `cmake --build`；输出目录 `dist/`；任何一步失败都抛错退出

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: 两个风险 spike、插件骨架、窗口与 DPI 基础设施、NSIS 骨架。所有用户故事都依赖本阶段。

**⚠️ CRITICAL**: 本阶段完成前不开始任何用户故事

### 风险 Spike（research R2、R5）

- [X] T009 Spike R2：创建 `installer/manifest/dpi.manifest`（`<dpiAware>true/pm</dpiAware>` 和 `<dpiAwareness>PerMonitorV2, PerMonitor</dpiAwareness>`）及最小脚本 `installer/spike/dpi-spike.nsi`（按 contracts/nsis-integration.md 的写法使用 `!packhdr` + `mt.exe` 合并 manifest，再用 `System::Call` 输出 `GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext())`）；新建 `scripts/verify-manifest.ps1`，它从 exe 中导出 manifest 并断言包含 `PerMonitorV2`。把结论（通过 / 改走回退方案）写回 `specs/001-modern-installer-ui/research.md` 的 R2。若需回退，先停下，提出 Constitution PATCH 修订
- [X] T010 Spike R5：新建 `tests/perf/layered_perf.cpp` 和对应 CMake 目标 `layered_perf`：一个 Duilib 分层窗口，760×490，强制 250% 缩放，同时运行一个滑动图片和一条渐变进度条动画，持续 60 秒；记录帧间隔 p50/p95 与进程 CPU 占用，输出到控制台。把结论写回 research.md R5（p95 帧间隔 ≤ 33 ms 且 CPU ≤ 15% 视为通过，否则采用回退方案）
- [X] T011 Spike R8：新建 `installer/spike/file-errors.nsi`，用与 `DuiFile` 相同的 `SetOverwrite try` + `File` + `IfErrors` 逻辑，逐一测试 4 种写入失败：(a) 目标文件被其他进程独占打开；(b) 目标文件为只读属性；(c) 目标目录用 `icacls` 设置拒绝写入；(d) 磁盘写满（用 `diskpart` 创建 16 MB 的 VHD 挂到临时盘符，payload 放一个 20 MB 文件）。新建 `scripts/spike-file-errors.ps1` 自动准备与清理这些场景，记录每种情况是否设置了错误标志、是否弹出 NSIS 原生对话框。结论写回 `specs/001-modern-installer-ui/research.md` 的 R8；若有任何一种会弹原生框，在 R8 中确认采用其 Fallback（工作线程 `WH_CBT` 钩子），并在 `DuiFile` 相关任务中补充该钩子的实现

### 插件与核心基础

- [X] T012 [P] 新建 `patches/duilib/0001-shadow-dpi.patch`：让 `DuiLib/Utils/UIShadow.cpp` 的阴影尺寸、偏移、锐度按所属 `CPaintManagerUI` 的 `GetDPIObj()->Scale()` 缩放，DPI 变化时重建阴影
- [X] T013 [P] 新建 `ui/src/core/Scale.h` / `Scale.cpp`：`int ScalePx(int px96, int scalePercent)`（四舍五入，非零输入至少返回 1）、`float ScaleF(...)`；`ui/src/core/CMakeLists.txt` 生成静态库 `duicore`（不链接任何 UI 库）；测试 `tests/unit/test_scale.cpp` 覆盖 100/125/150/175/200/250 下 1、2、14、760 的取值
- [X] T014 [P] 新建 `ui/src/core/Easing.h`：`EaseOutCubic`、`EaseInOutSine`、`Clamp01`；测试 `tests/unit/test_easing.cpp`（端点、单调性）
- [X] T015 新建 `ui/CMakeLists.txt`：SHARED 目标 `DuiInstaller`（Win32），导出定义文件 `ui/src/plugin/DuiInstaller.def`（Init、RegisterCallback、ShowWelcome、AttachProgress、SetStage、AskRetry、ShowFinish、ShowError、Close、GetVersion）；编译 `third_party/nsis-pluginapi/pluginapi.c`（与插件同为 `/MT`）并加入该目录为头文件路径，不引用 NSIS 安装目录中的插件 API 文件（research R15）；链接 `duilib`、`duicore`、`gdiplus`、`msimg32`、`comctl32`、`oleacc`、`shlwapi`、`imm32`；资源文件 `ui/res/DuiInstaller.rc` 以 `RCDATA` 嵌入 `${CMAKE_BINARY_DIR}/skin.zip`（ID `IDR_SKIN_ZIP`），并把 skin.zip 设为构建依赖
- [X] T016 新建 `ui/src/plugin/NsisBridge.h` / `.cpp`：封装 `popstring` / `pushstring`（`std::wstring`），读写 `$INSTDIR`、`$R8`、`$R9`、`$LANGUAGE`；判断 `IsSilent()`（`extra->exec_flags->silent`）；首次调用时 `RegisterPluginCallback`，在 `NSPIM_UNLOAD` 时调用 App 的清理；`CallFunction(addr)` 封装 `extra->ExecuteCodeSegment(addr-1, hwndParent)`；宏 `DUI_EXPORT(name)` 统一处理参数初始化和 `try/catch(...)`，异常时返回静默默认值
- [X] T017 新建 `ui/src/plugin/UiThreadDispatcher.h` / `.cpp`：在 UI 线程创建消息专用窗口（`HWND_MESSAGE`）；`Post(std::function<void()>)` 与 `Send(std::function<void()>)`，后者在调用方即 UI 线程时直接执行，否则用 `SendMessage`；`Shutdown()` 安全销毁
- [X] T018 新建 `ui/src/plugin/exports.cpp` 与 `ui/src/plugin/App.h` / `App.cpp`（单例，持有窗口、调度器、回调地址、语言、品牌信息）：按 contracts/plugin-contract.md 实现全部导出函数的参数解析与静默默认值，`GetVersion` 返回 `1.0.0`，其余函数暂为桩；`DllMain` 保存 `HINSTANCE`
- [X] T019 [P] 新建 `ui/src/app/Log.h` / `Log.cpp`：设置了 `DUI_LOG` 环境变量时，向该路径追加带时间戳的 UTF-8 日志，线程安全
- [X] T020 [P] 新建 `ui/src/app/NsisWindowHider.h` / `.cpp`：`Hide(hwndParent)` 把 NSIS 主窗口移到屏幕外，加 `WS_EX_LAYERED`（alpha 0）和 `WS_EX_TOOLWINDOW`、去掉 `WS_EX_APPWINDOW`；`Restore()` 恢复原样式和位置
- [X] T021 新建 `ui/src/dpi/DpiController.h` / `.cpp`：`InitialScale()` 按将要显示窗口的显示器取 DPI（`MonitorFromPoint`，取主工作区中心点；有 `DUI_FORCE_SCALE` 时用其值），换算成缩放百分比；`OnDpiChanged(WPARAM, LPARAM)` 调用 `SetDPI` + `ResetDPIAssets`，按建议矩形 `SetWindowPos`，通知阴影和自定义控件重建缓存
- [X] T022 新建 `ui/src/app/ModalLoop.h` / `.cpp`：`Run(std::function<bool()> done)` 运行 `GetMessage` 循环，对每条消息先调用 `CPaintManagerUI::TranslateMessage`；另提供 `InstallGetMessageHook()` / `RemoveGetMessageHook()`，用 `WH_GETMESSAGE` 线程钩子让 NSIS 自己的消息循环也经过 Duilib 的预处理（research R4）
- [X] T023 新建 `ui/src/app/InstallerWindow.h` / `.cpp`（继承 `WindowImplBase`）：从 `IDR_SKIN_ZIP` 资源调用 `SetResourceZip` 加载 `window.xml`；开启分层窗口和 GDI+ 文字；按 `lang/<langid>.xml` 调用 `LoadLanguage`，替换 `{product}` 占位符；`ShowPage(int)` 切换 `pages` 页并做 ≤ 300 ms 淡入淡出（减少动画时瞬切）；圆角半径 8 的抗锯齿裁剪；处理 `WM_DPICHANGED`（交给 DpiController）；最小化和关闭按钮先只做基础功能（最小化、发出关闭请求事件）；窗口首次显示时居中淡入
- [X] T024 [P] 新建 `ui/src/controls/ControlFactory.h` / `.cpp`：实现 `IDialogBuilderCallback::CreateControl`，按类名创建自定义控件（后续任务注册 GradientButton、VectorCheckBox、LinkText、CaptionButton、Carousel、ShimmerProgress）；`InstallerWindow::CreateControl` 委托给它
- [X] T025 [P] 新建 `ui/src/a11y/AccessibleWindow.h` / `.cpp`：最小 MSAA 服务端，响应 `WM_GETOBJECT(OBJID_CLIENT)`，把当前页可见控件（有 `accname` 属性的）暴露为扁平子元素（name、role、location、value（编辑框路径、进度百分比、轮播当前序号，由控件通过 `GetAccValue()` 虚函数提供）、defaultAction、`accDoDefaultAction` 触发点击），值变化时发出 `EVENT_OBJECT_VALUECHANGE`；状态与焦点事件在 T075 完成。UI 自动化测试依赖本任务
- [X] T026 [P] 新建 `ui/skin/window.xml`：窗口 760×490，`roundcorner` 8，`layered="true"`，`gdiplustext="true"`；阴影参数；字体（zh：Microsoft YaHei UI，en：Segoe UI；11/12/14/28 号）；`title` 标签、`btn_min` / `btn_close` 占位按钮、`pages` TabLayout（3 页，从 `welcome.xml` / `progress.xml` / `finish.xml` 引入，先放空容器）；新建 `ui/skin/lang/2052.xml`，包含 `window.title` 和 `a11y.btn_min` / `a11y.btn_close`
- [X] T027 [P] 新建 `scripts/gen-placeholders.ps1`：用 System.Drawing 生成 JPEG（q85）占位图到 `ui/skin/images/`：`hero`（760×360）、`slide1..4`（760×401，居中白字 “轮播图N”）、`finish_bg`（760×490），底色为 `#3D9AC6`→`#A0005A` 斜向渐变；每张生成 1x 及 `@125/@150/@175/@200/@250`
- [X] T028 [P] 新建 `scripts/check-assets.ps1`：扫描 `ui/skin/*.xml` 中引用的位图，校验 6 个倍率文件都存在，且像素尺寸等于基准 × 倍率（误差 ±1 px）；扫描结果中出现非 JPEG 位图时给出警告；有缺失则非零退出
- [X] T029 新建 `scripts/pack-skin.ps1`：把 `ui/skin/` 打包为 `build/<preset>/skin.zip`（保留相对路径，排除 `.gitkeep`）；在 `ui/CMakeLists.txt` 中用 `add_custom_command` 调用它，依赖 skin 目录下所有文件
- [X] T030 新建 `installer/installer.nsi` 骨架（按 contracts/nsis-integration.md）：全局设置、`!packhdr` manifest 合并（按 T009 结论）、先 English 后 SimpChinese 的语言加载、页面列表、`.onInit`（`SetRegView 64`，`InstallDir $PROGRAMFILES64\${PRODUCT_DIR}`）、`.onGUIInit`（调用 `DuiInstaller::Init`，失败时 `MessageBox` + `Abort`）、空的 `WelcomeCreate` / `InstShow` / `FinishCreate`、空 Section；新建 `installer/include/DuiInstaller.nsh`（宏 `DuiStage`、`DuiFile`、`DuiLogDir`，全部带 `${IfNot} ${Silent}` 保护）、`installer/lang/English.nsh`、`installer/lang/SimpChinese.nsh`（`stage.prepare/extract/config/shortcut`、`err.write`、`err.launch`）
- [X] T031 完善 `scripts/build.ps1`：CMake 构建后先运行 `check-assets.ps1`，再调用 `makensis`，传入 `/DPRODUCT_NAME=ABCD /DPRODUCT_DIR=abcd /DPRODUCT_EXE=abcd.exe /DPRODUCT_VERSION=1.0.0 /DMT_EXE=... /DPLUGIN_DIR=... /DPAYLOAD_DIR=...`，输出 `dist/setup.exe`；新建 `scripts/test.ps1`，依次运行 `ctest --preset win32-release`、`Invoke-Pester tests/contract`、`Invoke-Pester tests/smoke`
- [X] T032 [P] 新建契约测试工具 `tests/contract/helpers/Invoke-Nsi.psm1`：编译一个测试 `.nsi`（带 `/DPLUGIN_DIR`），运行生成的 exe（可选 `/S`、环境变量、超时），读取脚本写到 `$TEMP\dui-contract\<name>.txt` 的结果；首个测试 `tests/contract/getversion.nsi` 与 `tests/contract/Contract.Tests.ps1` 断言 `GetVersion` 返回 `1.0.0`

**Checkpoint**: `scripts/build.ps1` 能产出一个空壳 `dist/setup.exe`：显示无边框圆角空白窗口，DPI 感知模式为 PMv2，`GetVersion` 契约测试通过。之后可以开始用户故事

---

## Phase 3: User Story 1 - 选择路径并完成一次安装 (Priority: P1) 🎯 MVP

**Goal**: 首页 → 进度页（静态头图、进度条、状态文字，暂无轮播和扫光）→ 完成页，跑通真实安装、快捷方式、启动、回滚与卸载

**Independent Test**: 在干净系统上运行 `dist/setup.exe`，走完三页，产品被装到所选目录；勾选时有桌面快捷方式；“立刻启动”能拉起 `abcd.exe`；`uninstall.exe /S` 后无残留

### Tests for User Story 1 ⚠️（先写，确认失败）

- [X] T033 [P] [US1] 单元测试 `tests/unit/test_path_rules.cpp`：覆盖 data-model §1 的 `Normalize` / `IsValid`（Empty、NotAbsolute、IllegalChar、DriveRootOnly、TooLong、UNC、中文路径）/ `AppendProductDir`（所选文件夹已以 abcd 结尾时不追加、大小写不敏感）
- [X] T034 [P] [US1] 单元测试 `tests/unit/test_progress_mapper.cpp`：0–30000 → 0–100 的映射、单调不减、`displayFraction` 在 200 ms 内逼近目标、范围变化（`PBM_SETRANGE32`）
- [X] T035 [P] [US1] 契约测试 `tests/contract/finish.nsi`、`tests/contract/validate.nsi`、`tests/contract/silent.nsi`，以及 `Contract.Tests.ps1` 中的对应用例：`ShowFinish` 压栈顺序（先动作后快捷方式）；假 `validate` 回调写 `space`、`1024:10` 时，首页显示空间不足且不前进；静默模式下各函数返回默认值（next / abort / finish,1）
- [X] T036 [P] [US1] 契约测试 `tests/contract/worker-thread.nsi`：在 Section 中循环调用 `SetStage` 200 次，并调用一次 `AskRetry`（由 UIA 选择 “重试”），5 秒内完成、不死锁
- [X] T037 [P] [US1] UIA 工具 `tests/smoke/helpers/Uia.psm1`：通过 UIAutomationClient 按名称查找元素、`Invoke`、`Toggle`、`SetValue`、等待元素出现（超时）
- [X] T038 [P] [US1] 冒烟测试 `tests/smoke/Silent.Tests.ps1`：`setup.exe /S`（用 `/DTEST_HOOKS` 构建，`.onInstSuccess` 把 `$PLUGINSDIR` 的文件列表写入 `$TEMP\abcd-plugins.txt`）→ 断言文件、64 位卸载注册表项、开始菜单与桌面快捷方式存在、列表中没有 `DuiInstaller.dll` → `uninstall.exe /S` → 断言目录、注册表项、快捷方式都已删除
- [X] T039 [P] [US1] 冒烟测试 `tests/smoke/UiFlow.Tests.ps1`（设置 `DUI_AUTOMATION=1`）：不勾协议点 “开始安装” 时出现提示；改路径到 `$TEMP\abcd-uitest\abcd`，勾协议，开始安装，等到完成页，取消快捷方式，点 “完成安装” → 文件存在、桌面没有快捷方式；第二轮点 “立刻启动” → 5 秒内出现 `abcd.exe` 进程
- [X] T040 [P] [US1] 冒烟测试 `tests/smoke/Rollback.Tests.ps1`（FR-030 回滚）：准备目录 `$TEMP\abcd-rb\abcd\`，放入用户文件 `keep.txt`，并预置一个 `readme.txt`，由测试进程以 `FileShare.None` 独占打开使覆盖失败。UI 路径（`DUI_AUTOMATION=1`）：首页确认覆盖 → 出现重试对话框 → 先点一次 “重试”（应再次失败）→ 点 “退出”。静默路径：`setup.exe /S /D=$TEMP\abcd-rb\abcd`。两条路径都断言：`keep.txt` 与被占用的 `readme.txt` 内容不变；`abcd.exe`、`uninstall.exe`、`dui-install.log` 已删除；64 位卸载注册表项不存在；目录仍存在（因含用户文件）；结束时释放文件句柄并清理目录

### Implementation for User Story 1

- [X] T041 [P] [US1] 新建 `ui/src/core/PathRules.h` / `.cpp`，按 data-model §1 实现（`PathError` 枚举、`Normalize`、`IsValid`、`AppendProductDir`）
- [X] T042 [P] [US1] 新建 `ui/src/core/ProgressMapper.h` / `.cpp`，按 data-model §3 实现（`SetRange`、`SetPos`、`Percent()`、`DisplayFraction(now)`）
- [X] T043 [P] [US1] 新建 `ui/src/controls/GradientButtonUI.h` / `.cpp`：GDI+ 圆角矩形，按 `angle` 做双色线性渐变（属性 `gradient`、`angle`、`radius`、`hotlight`）；悬停提亮、按下变暗、禁用半透明、有焦点时显示 2px 焦点框；`style="outline"` 模式为透明底 + 1px 白描边（用于 “完成安装”）；尺寸全部经 DPI 缩放；在 ControlFactory 注册
- [X] T044 [P] [US1] 新建 `ui/src/controls/VectorCheckBoxUI.h` / `.cpp`（继承 `COptionUI`）：矢量方框与对勾（属性 `boxsize`、`checkcolor`、`theme=light|dark`），焦点框，Space 切换；在 ControlFactory 注册
- [X] T045 [P] [US1] 新建 `ui/src/controls/LinkTextUI.h` / `.cpp`：前缀文字 + 链接段（`#00B4E6`，悬停时下划线并显示手形光标），点击链接段发送 `link` 通知；在 ControlFactory 注册
- [X] T046 [P] [US1] 新建 `ui/src/controls/ShimmerProgressUI.h` / `.cpp`（本阶段只做填充和轨道）：属性 `fill`（双色水平渐变）、`track`（半透明色），`SetFraction(double)`，按 DPI 缩放；扫光在 T067 加入；在 ControlFactory 注册
- [X] T047 [US1] 新建 `ui/skin/welcome.xml`：上方 `hero`（360 高，`bkimage=images/hero.jpg`），下方 `#F5F5F5` 面板 130 高，内含 `edit_path` + `btn_browse` 组合框（1px 深色描边，圆角 6）、`lbl_path_error`（红字，默认隐藏）、`chk_agree` + `link_license`、右侧 `btn_install`（`gradient="#14E2F0,#4A62B2"`，`shortcut="I"`）；控件都带 `accname`。在 `ui/skin/lang/2052.xml` 补全 welcome、path.err、confirm、license、progress、finish、retry 各键（见 contracts/skin-resources.md）；新建 `ui/skin/license/2052.txt` 示例协议
- [X] T048 [US1] 新建 `ui/src/app/OverlayDialog.h` / `.cpp` 与 `ui/skin/dialogs.xml`：窗口内半透明遮罩 + 居中卡片的通用模态层，支持标题、正文、1–2 个按钮、可选的可滚动只读正文区；`RunModal()` 借助 ModalLoop 返回所按按钮；提供三个用途：`ConfirmDialog`（是/否）、`LicenseDialog`（读取 `license/<langid>.txt`）、`MessageDialog`（单按钮）
- [X] T049 [US1] 新建 `ui/src/app/WelcomePage.h` / `.cpp`：用 `$INSTDIR` 初始化 `edit_path`；`btn_browse` 打开 `IFileOpenDialog`（`FOS_PICKFOLDERS`，所有者为本窗口）并经 `AppendProductDir` 回填；`link_license` 打开 LicenseDialog；`btn_install` 或 Enter 时依次：检查协议（未勾选则在 `chk_agree` 处高亮并左右抖动 300 ms，显示 `welcome.need_agree`）→ 检查 `PathRules`（错误写入 `lbl_path_error`）→ 写 `$INSTDIR` → 调用 `validate` 回调并解析 `$R9` / `$R8`（`space` 显示所需与可用空间；`nonempty` 弹 ConfirmDialog）→ 返回 `next`
- [X] T050 [US1] 新建 `ui/skin/progress.xml`（第一版）：上方 401 高的 `slide_static`（`bkimage=images/slide1.jpg`，US2 会替换成 Carousel），14 高的 `progress`（`fill="#0070C0,#00A89C"`，`track="#66FFFFFF"`，颜色一律 `#AARRGGBB`），75 高的 `#F5F5F5` 面板放 `lbl_status`
- [X] T051 [US1] 新建 `ui/src/app/ProgressPage.h` / `.cpp`：`Attach(hwndParent)` 先 `FindWindowEx(hwndParent, NULL, L"#32770", NULL)` 找到 instfiles 内层对话框，再取 ID 1004 的进度条，用 `SetWindowSubclass` 拦截 `PBM_SETPOS` / `PBM_DELTAPOS` / `PBM_SETRANGE32` 并送入 ProgressMapper；16 ms 定时器刷新 `progress` 和 `lbl_status`（`progress.format` 中替换 `{stage}`、`{percent}`）；`SetStage(text)` 经调度器 Post 执行；页面离开时撤销子类化
- [X] T052 [US1] 新建 `ui/src/app/RetryFlow.h` / `.cpp`：`AskRetry(reason)` 经调度器 Send 到 UI 线程，显示 MessageDialog（`retry.title`、原因、`retry.retry` / `retry.exit`），返回 `retry` / `abort`；`ShowError(message)` 显示单按钮 MessageDialog；按 T011 结论（research R8）新增 `NativeErrorBoxInterceptor`：首次从 NSIS 工作线程调用 `SetStage` 时在该线程安装 `WH_CALLWNDPROCRET` 钩子，捕获 NSIS 原生 `#32770` 消息框的 `WM_INITDIALOG`，读取正文、把消息框移出屏幕并透明，在应用内显示只有“退出”的错误对话框，确认后向消息框发送 `IDOK`
- [X] T053 [US1] 新建 `ui/skin/finish.xml` 与 `ui/src/app/FinishPage.h` / `.cpp`：全窗背景 `images/finish_bg.jpg`，`lbl_done`（28 号粗体白字，`{product}`），`btn_launch`（渐变）、`btn_finish`（outline）、左下角 `chk_shortcut`（`theme=dark`，默认勾选）；结果为 `launch|finish` 加快捷方式标志；本阶段点击关闭等同 “完成安装”
- [X] T054 [US1] 在 `ui/src/plugin/exports.cpp` 与 `App.cpp` 中把 `Init`、`RegisterCallback`、`ShowWelcome`、`AttachProgress`、`SetStage`、`AskRetry`、`ShowFinish`、`ShowError`、`Close` 接到 InstallerWindow 和三个页面：`Init` 时隐藏 NSIS 窗口并安装 GetMessage 钩子；`ShowFinish` 按“先压快捷方式标志、后压动作”的顺序压栈，使 `Pop` 先得到动作；`Close` 淡出、销毁窗口、恢复 NSIS 窗口、移除钩子
- [X] T055 [US1] 新建 `installer/include/Validate.nsh` 中的函数 `DuiValidate`：驱动器不存在或路径无效 → `invalid`；`${DriveSpace}` 与 `SectionGetSize` 比较（加 10% 余量）→ `space`，`$R8=<需要KB>:<可用KB>`；`CreateDirectory` 并用 `FileOpen` 写临时文件失败 → `readonly`（创建的目录要清理）；目录存在且非空 → `nonempty`；否则 `ok`
- [X] T056 [US1] 在 `installer/installer.nsi` 中实现安装流程：`.onGUIInit` 注册 `validate`；`WelcomeCreate` 遇 `cancel` 时 `Quit`；`InstShow` 调用 `AttachProgress`；Section 依次为 `stage.prepare`（创建目录、`WriteUninstaller`、写 dui-install.log 头）、`stage.extract`（对 `${PAYLOAD_DIR}` 下的 `abcd.exe`、`readme.txt` 使用 `DuiFile`）、`stage.config`（`SetRegView 64` 后写 `HKLM\...\Uninstall\ABCD` 的 DisplayName、DisplayVersion、Publisher、UninstallString、InstallLocation、EstimatedSize）、`stage.shortcut`（开始菜单快捷方式）；`FinishCreate` 按结果创建桌面快捷方式，`launch` 时按 research R10 经 explorer 启动（`abcd.exe` 不存在则 `ShowError`），最后 `Close`；`.onInstSuccess` 在静默时创建桌面快捷方式；`.onInstFailed` 执行回滚（`ExecWait '"$INSTDIR\uninstall.exe" /S _?=$INSTDIR'`）后 `Close`
- [X] T057 [US1] 在 `installer/installer.nsi` 中实现 `Section "Uninstall"`：读取 `$INSTDIR\dui-install.log`，逆序删除文件、逆序非递归 `RMDir`；删除卸载注册表项、开始菜单与桌面快捷方式；最后删除日志和自身
- [X] T058 [US1] 在 `installer/installer.nsi` 中加入 `!ifdef TEST_HOOKS`（写 `$PLUGINSDIR` 文件列表）和 `!ifdef SLOW_PAYLOAD`（`stage.extract` 中每个文件后 `Sleep 3000`，并多释放 10 个填充文件，供轮播 / 扫光 / 人工观察使用）；`scripts/build.ps1` 新增 `-TestHooks`、`-Slow` 开关，对应输出 `dist/setup-test.exe`

**Checkpoint**: US1 可以单独演示，`Silent.Tests`、`UiFlow.Tests` 和 US1 的契约测试全部通过

---

## Phase 4: User Story 2 - 安装过程中的轮播图 (Priority: P2)

**Goal**: 进度页上方换成每 5 秒自动轮换、首尾无缝循环、可用箭头和圆点手动切换的轮播

**Independent Test**: 用 `dist/setup-test.exe`（`-Slow`）观察：5 秒切换，下一张从右侧滑入；最后一张之后第 1 张也从右侧进入；左箭头方向相反；点击后重新计时；离开页面后停止

### Tests for User Story 2 ⚠️

- [X] T059 [P] [US2] 单元测试 `tests/unit/test_carousel_model.cpp`：按 data-model §4 覆盖 `Start`、`Tick` 自动切换（模拟 10 分钟累计误差 < 1 ms）、从最后一张切到第一张时方向为 `Next`、`PrevClicked` 首尾循环、`DotClicked` 方向判定与同序号忽略、手动操作后重新计时、`count ≤ 1` 不切换、ReducedMotion 下立即完成、动画中再次触发时跳到终点
- [X] T060 [P] [US2] 冒烟测试 `tests/smoke/Carousel.Tests.ps1`（`setup-test.exe`，`DUI_AUTOMATION=1`）：读取轮播元素的 MSAA value（当前序号），断言 5±0.3 秒后变为下一张、最后一张后回到 1、点击 “下一张” 后立即变化且计时重置

### Implementation for User Story 2

- [X] T061 [US2] 新建 `ui/src/core/CarouselModel.h` / `.cpp`，按 data-model §4 实现（时钟由调用方以 `std::chrono::steady_clock::time_point` 传入，便于测试）
- [X] T062 [US2] 新建 `ui/src/controls/CarouselUI.h` / `.cpp`（容器控件）：子项由 `slides.xml` 提供；按 `CarouselModel::Offset(now)` 同时绘制当前项和进入项，带水平位移，`EaseOutCubic`，400 ms；左右箭头为 64 px 半透明白色圆，内画矢量 V 形箭头，悬停时提高不透明度；底部圆点当前为 14 px 白色、其余为 8 px 半透明，可点击；16 ms 定时器，时间取 QPC；提供 `Start()` / `Stop()` / `Pause()` / `Resume()`；`count ≤ 1` 时隐藏箭头和圆点；MSAA 暴露 `a11y.carousel_prev` / `a11y.carousel_next` / 圆点名称，以及当前序号（value）；在 ControlFactory 注册
- [X] T063 [US2] 新建 `ui/skin/slides.xml`（`slide1..4.jpg`），把 `ui/skin/progress.xml` 中的 `slide_static` 换成 `carousel`（`interval="5000"`、`anim="400"`、`arrowsize="64"`、`dotsize="8,14"`）；在 `ui/skin/lang/2052.xml` 补充 a11y 键
- [X] T064 [US2] 在 `ui/src/app/ProgressPage.cpp` 中进入页面时 `carousel->Start()`、离开时 `Stop()`；在 `ui/src/app/RetryFlow.cpp` 中 AskRetry 对话框显示期间 `Pause()`、关闭后 `Resume()`

**Checkpoint**: US1 + US2 都能单独工作

---

## Phase 5: User Story 3 - 进度条扫光效果 (Priority: P2)

**Goal**: 进度条已完成部分上循环出现白色高光，从左扫到已完成右端为止

**Independent Test**: 用 `setup-test.exe` 在进度约 40% 时观察：高光只在已完成部分内移动，每 2 秒（1.5 s 扫光 + 0.5 s 间隔）一轮；进度为 0 时不出现

### Tests for User Story 3 ⚠️

- [X] T065 [P] [US3] 单元测试 `tests/unit/test_shimmer_model.cpp`：按 data-model §5 覆盖周期计算（1.5 s + 0.5 s）、间隔期不绘制、中心点不超过 `filledWidth`、`filledWidth=0` 与 ReducedMotion 时不绘制、扫光中途 `filledWidth` 增大时下一轮终点随之更新

### Implementation for User Story 3

- [X] T066 [US3] 新建 `ui/src/core/ShimmerModel.h` / `.cpp`，按 data-model §5 实现（`HighlightCenterX(now, filledWidth)` 返回 `std::optional<double>`）
- [X] T067 [US3] 在 `ui/src/controls/ShimmerProgressUI.cpp` 加入扫光：高光宽 6 × 进度条高度（DPI 缩放后），用 GDI+ `PathGradientBrush` 画椭圆（中心色取 `shimmercolor`，边缘透明），裁剪到 `[0, filledWidth]`；16 ms 定时器只在进度页可见时运行；ReducedMotion 下不绘制
- [X] T068 [US3] 在 `ui/skin/progress.xml` 给 `progress` 加 `shimmercolor="#C0FFFFFF"`；在 `ui/src/app/ProgressPage.cpp` 进入页面时启动、离开时停止扫光

**Checkpoint**: US1–US3 都能单独工作

---

## Phase 6: User Story 5 - 高分屏、键盘与多语言 (Priority: P2)

**Goal**: 100%–250% 下清晰，跨显示器切换缩放；全键盘操作；读屏可用；简体中文和英文界面

**Independent Test**: `scripts/dpi-screens.ps1` 输出的截图矩阵通过评审；只用键盘完成一次安装；英文系统（或 `/LANG=1033`）下显示英文；讲述人能读出控件名称和状态

### Tests for User Story 5 ⚠️

- [X] T069 [P] [US5] 冒烟测试 `tests/smoke/Keyboard.Tests.ps1`：在首页用 UIA 的 FocusChanged 事件验证 Tab 顺序为 路径 → 浏览 → 协议复选框 → 协议链接 → 开始安装；Alt+A 切换协议勾选；Enter 开始安装；完成页 Alt+D、Alt+F 生效
- [X] T070 [P] [US5] 冒烟测试 `tests/smoke/Language.Tests.ps1`：用 `/LANG=1033` 和 `/LANG=2052` 运行 `setup-test.exe`，断言首页 “开始安装” 按钮的 MSAA 名称分别为 “Install” 和 “开始安装”
- [X] T071 [P] [US5] 新建 `scripts/dpi-screens.ps1`：依次设置 `DUI_FORCE_SCALE` 为 100、125、150、175、200、250 运行 `setup-test.exe`（`DUI_AUTOMATION=1`），分别在首页、进度页（约 40%）、完成页用 `PrintWindow`（`PW_RENDERFULLCONTENT`）截图，输出到 `dist/screens/<scale>/<page>.png`，并生成 `dist/screens/index.html` 以便并排对比设计稿

### Implementation for User Story 5

- [X] T072 [US5] 新建 `ui/skin/lang/1033.xml`（全部键的英文）和 `ui/skin/license/1033.txt`；补全 `installer/lang/English.nsh`；`.onInit` 中支持仅用于测试的 `/LANG=<id>` 参数（`${GetOptions}`，设置 `$LANGUAGE`）；验证无匹配语言时回退为英文（English 第一个加载）
- [X] T073 [US5] 新建 `ui/src/app/Mnemonic.h` / `.cpp`：解析文本中的 `&X`，渲染时去掉 `&` 并给 X 加下划线（自定义控件和 Label 统一使用），同时设置控件的 `shortcut`；在 `welcome.xml` / `finish.xml` 中按规定顺序排列可聚焦控件，并给非交互控件设置 `keyboard="false"`；`InstallerWindow` 处理 Enter（首页 = 开始安装）与 Esc（关闭请求）
- [X] T074 [US5] 给所有自定义控件（GradientButton、VectorCheckBox、LinkText、CaptionButton、Carousel 箭头和圆点）和编辑框统一 2 px 焦点框样式（白色或深色，按背景切换），只在键盘导航时显示（`WM_UPDATEUISTATE` 的 `UISF_HIDEFOCUS`）
- [X] T075 [US5] 完善 `ui/src/a11y/AccessibleWindow.cpp`：`accState`（checked、unavailable、focused、focusable）、`accRole`（push button、check button、link、text、progress bar、slider）；焦点变化时 `NotifyWinEvent(EVENT_OBJECT_FOCUS)`，勾选变化时发 `EVENT_OBJECT_STATECHANGE`（`accValue` 与 `EVENT_OBJECT_VALUECHANGE` 已在 T025 实现）；名称取自 `a11y.*` 语言键
- [X] T076 [US5] 跨显示器 DPI 修正：在 `ui/src/dpi/DpiController.cpp` 中，`WM_DPICHANGED` 后让各自定义控件丢弃 GDI+ 缓存、重建阴影；如分层模式下原生 EDIT 的字体未随 DPI 更新，新增 `patches/duilib/0002-edit-font-dpi.patch`，在 DPI 变化时重建编辑框字体并重新定位 popup 编辑框；人工核对 100%↔200% 拖动在 1 秒内清晰重排
- [X] T077 [US5] 遵循减少动画设置：在 `ui/src/app/InstallerWindow.cpp` 读取 `SPI_GETCLIENTAREAANIMATION`（并响应 `WM_SETTINGCHANGE`），把 ReducedMotion 传给 Carousel、ShimmerProgress 和页面过渡；在 `tests/unit/test_carousel_model.cpp` 和 `test_shimmer_model.cpp` 中确认已覆盖 ReducedMotion 用例

**Checkpoint**: DPI 截图矩阵、键盘、语言测试通过

---

## Phase 7: User Story 4 - 窗口与标题栏交互 (Priority: P3)

**Goal**: 图2 的右上角按钮悬停效果、首页退出确认、安装中关闭按钮禁用、拖动区域准确、圆角阴影精修

**Independent Test**: 在三页分别悬停 / 点击右上角按钮并拖动窗口，与图2 比对；安装中关闭按钮半透明且无反应；首页确认退出后系统中无安装痕迹

### Tests for User Story 4 ⚠️

- [X] T078 [P] [US4] 冒烟测试 `tests/smoke/Caption.Tests.ps1`：安装中关闭按钮的 MSAA 状态为 unavailable；首页点击关闭 → 确认 “是” → 进程退出、目标目录与注册表项都不存在；安装中点最小化后窗口最小化，安装仍正常完成

### Implementation for User Story 4

- [X] T079 [US4] 新建 `ui/src/controls/CaptionButtonUI.h` / `.cpp`：`glyph=min|close` 白色矢量图标（线宽随 DPI 缩放）；悬停时背景为从 `hovercolor` 到透明的竖向渐变（最小化 `#3AA8E0`，关闭 `#E83A3A`），按下时颜色加深 15%；`corner="tr"` 时用窗口圆角裁剪悬停背景的右上角；禁用时图标 40% 不透明且不响应悬停；在 ControlFactory 注册，并在 `ui/skin/window.xml` 中替换占位按钮（004 起删除 `corner` / `cornerradius`：悬停背景一律直角，由窗口 / 卡片外形裁切，见 specs/004-agreement-dialog T021）
- [X] T080 [US4] 在 `ui/src/app/InstallerWindow.cpp` 中实现关闭行为：首页（含 Esc）弹 ConfirmDialog（`confirm.exit`），选 “是” 则 `ShowWelcome` 返回 `cancel`；进度页禁用 `btn_close`；完成页关闭等同 “完成安装”；最小化在任何页面都可用
- [X] T081 [US4] 在 `ui/src/app/InstallerWindow.cpp` 中重写 `OnNcHitTest`：标题、头图、轮播、完成页背景这些非交互区域返回 `HTCAPTION`；按钮、编辑框、复选框、链接、轮播箭头和圆点返回 `HTCLIENT`；窗口不可调整大小
- [ ] T082 [US4] 圆角与阴影精修：调整 `ui/skin/window.xml` 的阴影参数（大小 16、偏移 0,4、暗度约 25%），对照图1、图5 的设计稿；在 Win10 与 Win11 各截图一次（截图仅本地保存，不入库）

**Checkpoint**: 全部用户故事完成

---

## Phase 8: Polish & Cross-Cutting Concerns

- [X] T083 [P] 把 `specs/001-modern-installer-ui/contracts/plugin-contract.md` 发布为 `docs/plugin-contract.md`（标注契约版本 1.0.0 和对应插件版本），确认与 `ui/src/plugin/exports.cpp` 一致
- [X] T084 [P] 新建 `scripts/size-report.ps1`，并在 `installer/installer.nsi` 中支持 `/DBASELINE`（不使用插件，改为经典 MUI2：`!include MUI2.nsh`，`MUI_PAGE_DIRECTORY` → `MUI_PAGE_INSTFILES` → `MUI_PAGE_FINISH`，`MUI_LANGUAGE "English"` / `"SimpChinese"`，payload 相同，符合 Constitution 原则 III 的口径）：构建基线包，输出 `dist/size-report.txt`（两者大小与增量），增量 > 3 MB 时非零退出；在 `scripts/build.ps1` 中默认执行
- [X] T085 [P] 新建 `tests/smoke/sandbox.wsb` 和 `tests/smoke/run-in-sandbox.ps1`：映射 `dist/` 与 `tests/`，在 Windows Sandbox 中自动执行 `Silent.Tests.ps1` 和 `UiFlow.Tests.ps1`，结果写回映射目录
- [X] T086 在 `tests/smoke/UiFlow.Tests.ps1` 中加入启动计时：从启动进程到 UIA 能找到 “开始安装” 按钮 ≤ 1.5 秒（SC-007），取 5 次的中位数
- [X] T087 动画性能验收：开启 `DUI_LOG` 时由 Carousel / ShimmerProgress 记录帧间隔；新建 `scripts/perf-check.ps1`，在 250% 下运行 `setup-test.exe` 60 秒，断言 p95 帧间隔 ≤ 33 ms、CPU ≤ 15%（SC-004）
- [X] T088 [P] 更新 `README.md`：构建前置条件、`scripts/build.ps1` / `scripts/test.ps1` 的用法、目录结构说明、换品牌步骤（链接 contracts/skin-resources.md）
- [X] T089 按 `specs/001-modern-installer-ui/quickstart.md` 从干净克隆完整走一遍（构建、手动验证 5 张设计稿、自动化测试、DPI 人工核对、manifest 校验），把截图矩阵与核对结果记录在本地（不入库）

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup（Phase 1）**：无依赖
- **Foundational（Phase 2）**：依赖 Setup。T009 / T010 两个 spike 的结论可能改变 T030 和 T023 的做法，所以要最先完成；它们会阻塞所有用户故事
- **US1（Phase 3）**：依赖 Foundational
- **US2、US3（Phase 4、5）**：依赖 Foundational；页面集成依赖 US1 的进度页（T050、T051）
- **US5（Phase 6）**：依赖 Foundational；键盘、读屏、截图需要 US1 的三页存在，最好在 US2、US3 之后做，这样能覆盖轮播和进度条
- **US4（Phase 7）**：依赖 Foundational 和 US1（关闭行为涉及三页）
- **Polish（Phase 8）**：依赖所有选定的用户故事

### User Story Dependencies

- **US1 (P1)**：只依赖 Foundational，是 MVP
- **US2 (P2)**：`CarouselModel` / `CarouselUI`（T059–T062）可以与 US1 并行开发；T063–T064 要等 T050、T051、T052 完成
- **US3 (P2)**：T065–T066 可以与 US1 并行；T067 要等 T046；T068 要等 T051
- **US5 (P2)**：T072–T075 改动 US1 已有的 XML 和控件，要在 US1 之后做；T076–T077 只依赖 Foundational
- **US4 (P3)**：T079 可以与 US1 并行；T080–T081 要等 US1 的三页完成

### Within Each User Story

- 先写测试并确认失败 → `core` 纯逻辑 → 控件 → 皮肤 XML → 页面控制器 → 导出函数和 NSIS 接线
- 每个检查点都运行 `scripts/test.ps1`

---

## Parallel Examples

### Phase 2

```text
T012 shadow DPI patch     | T013 core/Scale      | T014 core/Easing
T019 Log                  | T020 NsisWindowHider | T024 ControlFactory | T025 AccessibleWindow
T026 window.xml           | T027 gen-placeholders| T028 check-assets   | T032 contract harness
```

### User Story 1

```text
# 测试（先写）
T033 test_path_rules | T034 test_progress_mapper | T035 contract finish/validate/silent
T036 worker-thread   | T037 Uia.psm1             | T038 Silent.Tests | T039 UiFlow.Tests

# 纯逻辑与控件
T041 PathRules | T042 ProgressMapper | T043 GradientButton | T044 VectorCheckBox | T045 LinkText | T046 ShimmerProgress
```

### 跨故事并行（Foundational 完成后）

```text
开发者 A: US1 T041–T058
开发者 B: US2 T059–T062（模型和控件）→ 等 T051 完成后做 T063–T064
开发者 C: US3 T065–T067 → 等 T051 完成后做 T068；US4 T079
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Phase 1 Setup
2. Phase 2 Foundational，**先做 T009 / T010 两个 spike**，结论写回 research.md
3. Phase 3 US1
4. **停下来验证**：`scripts/test.ps1` 全部通过，在干净的 Windows Sandbox 中人工走一遍首页 → 进度 → 完成
5. 可以拿 MVP 演示（没有轮播和扫光，进度页上方是静态图）

### Incremental Delivery

1. Setup + Foundational → 空壳窗口，PMv2 生效
2. US1 → 可用的安装器（MVP）
3. US2 → 轮播
4. US3 → 扫光
5. US5 → DPI 矩阵、键盘、读屏、英文
6. US4 → 标题栏精修和退出确认
7. Polish → 体积报告、Sandbox、性能和启动时间验收、文档

---

## Notes

- [P] 表示不同文件、互不依赖；同一文件的任务按编号顺序做
- 所有像素值在 XML 中按 100% 书写，C++ 中出现的像素值都必须经过 `ScalePx` / `GetDPIObj()->Scale()`（Constitution VI）
- Section 中不得直接调用 `DuiInstaller::*`，只能通过 `DuiInstaller.nsh` 中的宏（Constitution I）
- 修改 Duilib 源码只能通过 `patches/duilib/*.patch`
- 每完成一个任务或一组相关任务就提交（Conventional Commits）

---

## Implementation Notes（/speckit-implement 记录，2026-11-10）

与任务原文的差异（行为已覆盖，只是实现位置或方式不同）:

- **T048 / T052**：通用对话框没有单独的 `OverlayDialog.cpp` / `RetryFlow.cpp`，而是实现为 `InstallerWindow::ShowDialog`
  （遮罩层在 `ui/skin/dialogs.xml`）；重试 / 错误流程在 `ui/src/plugin/App.cpp`（`AskRetry` / `ShowError`），原生错误框拦截在
  `ui/src/app/NativeErrorBox.cpp`。另外新增 `App::ScheduleFailureClose`：界面模式下 NSIS 只有在隐藏的“取消”按钮被按下后才运行
  `.onInstFailed`（research R16）。
- **T050 / T063**：进度页直接使用轮播控件；轮播列表用 `Carousel` 的 `slides="…;…"` 属性，而不是单独的 `slides.xml`
  （skin-resources 契约已更新）。
- **T073**：没有单独的 `Mnemonic.cpp`：`&X` 由 GDI+ `HotkeyPrefixShow` 渲染下划线，`GradientButton` / `VectorCheckBox`
  从文字中解析快捷键；Alt 快捷键由 `InstallerWindow` 自行处理（只匹配可见控件）。
- **T074**：焦点框显示条件用 `UiState::focusCues`（键盘导航时开启、鼠标点击时关闭）实现，效果等同 `UISF_HIDEFOCUS`。
- **T076**：原生 EDIT 字体随 DPI 更新通过“DPI 变化时让编辑框失焦再聚焦、重建原生窗口”解决，不需要 `0002-edit-font-dpi.patch`。
  两块不同缩放显示器之间拖动的人工核对仍需在多显示器环境中完成（开发机只有一块 200% 显示器）。
- **T082**：阴影与圆角参数已调整并在 Windows 11 本地截图（不入库）；Windows 10 截图因环境只有 Win11 未完成，任务保持未勾选。
- **T085**：`tests/smoke/sandbox.wsb` / `run-in-sandbox.ps1` 已提供；开发会话未提权，无法确认 / 启用 Windows Sandbox，未实际运行。
- **新增**：`DUI_MOTION=on|off` 调试开关（开发机关闭了系统“动画效果”，用于在不改系统设置的前提下验证扫光与滑动动画）；
  `tests/smoke/helpers/Win32.psm1`（DPI 正确的截图）、`tests/smoke/helpers/Smoke.psm1`（测试安装包与清理）。- **评审后变更（2026-11-11）**：轮播改为由进度驱动（25/50/75% 切换、0.3 s 淡出淡入、不循环），删除箭头与圆点
  （FR-021 修改，FR-022~024 删除，T059~T062 的实现随之替换：`CarouselModel` / `CarouselUI` 重写，`Carousel.Tests.ps1`
  改为跟随一次慢速安装检查切换点）；扫光自已完成部分 75% 起变淡；扫光与轮播淡出淡入不再受系统“动画效果”影响（FR-054 修改）。
- **评审后变更（2026-12-13）**：轮播改回按时间驱动，每 4 秒循环一次；`CarouselModel` / `CarouselUI` 与
  `Carousel.Tests.ps1` 随之调整（FR-021 修改，SC-003 修改）。
