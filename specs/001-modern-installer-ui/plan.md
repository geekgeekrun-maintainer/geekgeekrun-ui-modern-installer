# Implementation Plan: 现代化安装向导界面

**Branch**: `001-modern-installer-ui` | **Date**: 2026-11-10 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/001-modern-installer-ui/spec.md`

## Summary

用 NSIS 3.13 实现示例产品 “ABCD” 的完整安装流程（释放文件、注册表、卸载程序、桌面快捷方式、失败回滚），
用一个基于 DuiLib_Ultimate 的 NSIS 插件 `DuiInstaller.dll` 呈现图1–图5 的三页现代化界面：首页、带轮播和
扫光进度条的安装页、完成页。

NSIS 负责页面流转。插件在 `.onGUIInit` 中隐藏 NSIS 原生窗口，用一个分层的圆角窗口在 custom 页里运行模态循环。
到 instfiles 页时，插件子类化 NSIS 进度条，把进度转发到界面上（见 [research.md](research.md) R3）。
HiDPI 方面：`!packhdr` + `mt.exe` 把 Per-Monitor v2 写进 manifest，插件统一处理 `WM_DPICHANGED`，
位图提供 6 个倍率（R2、R12）。

## Technical Context

**Language/Version**: C++17（VS 2022 17.14，MSVC v143 工具集 14.44，Windows SDK 10.0.22621.0，
Win32/x86 Unicode，`/MT` 静态运行库）；CMake 3.31；NSIS 3.13 脚本（x86-unicode）；PowerShell 7（构建与测试脚本）。
版本全部固定，见 research R14

**Primary Dependencies**: DuiLib_Ultimate @ `6c06c41`（静态库，git submodule，补丁见 `patches/duilib/`）；
GDI+（系统自带）；NSIS 3.13 插件 API 源码（固定拷贝在 `third_party/nsis-pluginapi/`，见 research R15）；
doctest 2.4.11（仅测试）

**Storage**: 无数据库。安装日志 `$INSTDIR\dui-install.log`（回滚 / 卸载用）；卸载信息写入
`HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD`

**Testing**: doctest（`ui/src/core` 单元测试）；Pester 5（契约、冒烟、UIA 驱动的 UI 流程测试）；
`scripts/dpi-screens.ps1`（DPI 截图矩阵）；可选 Windows Sandbox

**Target Platform**: Windows 10 1809+ / Windows 11 x64（安装器本身是 x86 进程，产品装到 64 位 Program Files）

**Project Type**: 桌面安装器，由 NSIS 脚本和原生 C++ UI 插件 DLL 两部分组成

**Performance Goals**: 双击到首页可交互 ≤ 1.5 s；轮播与扫光动画约 60 fps（16 ms 定时器，按真实时间插值）；
拖动窗口响应 ≤ 100 ms；轮播在进度 25/50/75% 处淡出淡入切换（0.3 s）

**Constraints**: 单个 `setup.exe`，不依赖任何运行库；UI 体积增量 ≤ 3 MB（预计约 1.4 MB）；
支持 100%–250% 缩放并能跨显示器切换；`/S` 静默安装不加载插件；简体中文 / 英文

**Scale/Scope**: 3 个页面和 3 个模态对话框（退出确认、用户协议、错误重试）；约 6 个自定义控件；
插件导出约 10 个函数；6 组位图 × 6 个倍率

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 文件、注册表、快捷方式、启动、回滚、磁盘与权限校验都在 NSIS 中完成；插件只负责呈现、收集输入、做纯文本路径规则检查 | ✅ R3 / R8 / R9 / R10 |
| I. 静默安装 | `/S` 不执行 `.onGUIInit` 和页面；Section 里对插件的调用都包在 `${IfNot} ${Silent}` 宏中，静默时 DLL 不会被释放和加载 | ✅ 见 contracts/nsis-integration.md |
| II. 插件契约 | 导出函数、回调、栈约定、线程模型写在 [contracts/plugin-contract.md](contracts/plugin-contract.md)，实现时同步到 `docs/plugin-contract.md`，契约版本 1.0.0 | ✅ |
| II. 不阻塞 UI 线程 | Section 在 NSIS 工作线程执行；工作线程调用 `SetStage`/`AskRetry` 时，插件把调用转到 UI 线程（Post/SendMessage） | ✅ R3 |
| III. 零运行时依赖 | `/MT` 静态链接，DuiLib 静态库，GDI+ 为系统组件，皮肤 zip 嵌入 DLL 资源 | ✅ |
| III. 体积预算 | 预计约 1.4 MB，不超过 3 MB；每次构建由 `size-report.ps1` 输出 | ✅ R12（构建时持续验证） |
| III. 启动时间 | ≤ 1.5 s，由冒烟测试计时 | ✅ |
| IV. 现代体验与降级 | 分层窗口圆角和算法阴影在 Win10 与 Win11 上一致；性能不足时有回退方案（R5） | ✅（有 spike 验证） |
| IV. 键盘、读屏、多语言、减少动画 | `WH_GETMESSAGE` 钩子保证 Tab 导航，`shortcut` 属性实现 Alt 快捷键；自实现 MSAA；zh-CN 和 en-US；遵循 `SPI_GETCLIENTAREAANIMATION` | ✅ R4 / R7 / R11 / R6 |
| V. 一键构建 | `scripts/build.ps1`：校验工具版本 → CMake 构建 → 打包皮肤 → 校验资源倍率 → makensis → 体积报告 | ✅ |
| V. 冒烟与契约测试 | Pester 冒烟（静默与 UI 两条路径）+ 契约 `.nsi` + doctest | ✅ R13 |
| VI. HiDPI | 用 manifest 声明 PMv2（`!packhdr` + `mt.exe`，R2）；按窗口所在显示器取 DPI；统一处理 `WM_DPICHANGED`；XML 按 96 DPI 书写；6 倍率位图并由构建校验；阴影 DPI 补丁；图标矢量绘制 | ✅（R2 有 spike 验证和回退方案） |
| VII. 简单优先 | 不新增第三方运行时依赖（StdUtils 被否决，R10）；只做 spec 要求的 3 页和 3 个对话框 | ✅ |

**Gate 结论**: 通过，没有未说明理由的违规。R2 若走回退方案会与原则 VI 的 “MUST 通过 manifest 声明”
冲突，届时先 PATCH 修订 Constitution 再继续，记录在 Complexity Tracking。

## Project Structure

### Documentation (this feature)

```text
specs/001-modern-installer-ui/
├── plan.md                  # 本文件
├── research.md              # Phase 0
├── data-model.md            # Phase 1
├── quickstart.md            # Phase 1
├── contracts/
│   ├── plugin-contract.md   # 插件导出函数 / 回调 / 线程模型（契约 v1.0.0）
│   ├── nsis-integration.md  # .nsi 页面编排与宏约定
│   └── skin-resources.md    # 皮肤目录、语言包、位图倍率、品牌配置
├── assets/                  # 设计稿（图1–图5）
├── checklists/
└── tasks.md                 # Phase 2（/speckit-tasks 生成）
```

### Source Code (repository root)

```text
installer/
├── installer.nsi             # 主脚本：页面、Section、回调、卸载 Section
├── include/
│   ├── DuiInstaller.nsh      # 宏：DuiFile、DuiStage、静默保护、回调注册
│   └── Validate.nsh          # DuiValidate：磁盘空间、可写性、目录非空检测
├── lang/
│   ├── English.nsh           # LangString（阶段文字、错误原因）
│   └── SimpChinese.nsh
└── manifest/
    └── dpi.manifest          # PerMonitorV2 声明（R2）

ui/                           # DuiInstaller.dll（Win32 Unicode, /MT）
├── CMakeLists.txt
├── src/
│   ├── plugin/               # NSIS 边界：exports.cpp、NsisBridge（栈/变量/回调）、UiThreadDispatcher
│   ├── app/                  # InstallerWindow（WindowImplBase）、WelcomePage、ProgressPage、FinishPage、
│   │                         # ConfirmDialog、LicenseDialog、RetryDialog、ModalLoop、NsisWindowHider
│   ├── controls/             # GradientButtonUI、CaptionButtonUI、CarouselUI、ShimmerProgressUI、
│   │                         # VectorCheckBoxUI、LinkTextUI（全部 GDI+ 自绘，DPI 感知）
│   ├── core/                 # 纯逻辑（无 Win32 UI 依赖，可单测）：PathRules、CarouselModel、
│   │                         # ShimmerModel、ProgressMapper、Easing、Scale
│   ├── dpi/                  # DpiController：初始 DPI、WM_DPICHANGED、DUI_FORCE_SCALE 调试覆盖
│   └── a11y/                 # AccessibleWindow（MSAA IAccessible 服务端）
├── skin/                     # 打包为 skin.zip 嵌入 DLL 资源
│   ├── window.xml、welcome.xml、progress.xml、finish.xml、dialogs.xml
│   ├── lang/1033.xml、lang/2052.xml
│   ├── license/1033.txt、license/2052.txt
│   └── images/hero*.jpg、slide1..4*.jpg、finish_bg*.jpg（各 6 个倍率）
└── res/DuiInstaller.rc

demo-app/                     # 演示用 payload：abcd.exe（最小 Win32 窗口程序）
├── CMakeLists.txt
└── main.cpp

third_party/
├── duilib/                   # submodule: qdtroy/DuiLib_Ultimate @ 6c06c41
├── doctest/                  # submodule: doctest/doctest @ v2.4.11
└── nsis-pluginapi/           # 固定拷贝：kichik/nsis v313 的 Contrib/ExDLL（pluginapi.c/.h、api.h、nsis_tchar.h）

patches/duilib/               # 0001-shadow-dpi.patch 等，构建前自动应用

scripts/
├── build.ps1                 # 一键构建（V）
├── gen-placeholders.ps1      # 生成占位位图（6 倍率）
├── check-assets.ps1          # 位图倍率校验（VI）
├── size-report.ps1           # 体积增量报告（III）
└── dpi-screens.ps1           # DPI 截图矩阵

tests/
├── unit/                     # doctest：core/*
├── contract/                 # 最小 .nsi + Pester：插件导出函数契约
├── smoke/                    # Pester：静默 / UI 安装 → 校验 → 卸载 → 无残留；sandbox.wsb
└── requirements.psd1

docs/
└── plugin-contract.md        # 契约正式文档（由 contracts/plugin-contract.md 发布）

CMakeLists.txt、CMakePresets.json  # 顶层：ui、demo-app、tests/unit
```

**Structure Decision**: 一个仓库，三个可构建单元：`ui/`（插件 DLL）、`demo-app/`（payload）、
`installer/`（NSIS 脚本，由 `build.ps1` 调用 makensis 编译）。纯逻辑放在 `ui/src/core/`，和 Win32/Duilib
代码分开，这样单元测试不需要创建窗口。

## Key Design Decisions（摘要，详见 research.md）

1. **页面编排**（R3）：`Page custom Welcome` → `Page instfiles`（隐藏，进度通过子类化转发）→
   `Page custom Finish`，三页共用一个 Duilib 窗口，用页面容器切换，过渡为 ≤ 300 ms 淡入淡出。
2. **窗口外观**（R5）：分层窗口逐像素 alpha 实现圆角；`CShadowUI` 算法阴影（打 DPI 补丁）；
   渐变和图标都用 GDI+ 自绘。
3. **进度条扫光**：`ShimmerProgressUI` 每帧按 `ShimmerModel(t, filledWidth)` 算出高光中心；高光是宽度约为
   进度条 6 倍高度的水平径向渐变，裁剪在已完成区域内。单次扫光 1.5 s，间隔 0.5 s，进度为 0 时不绘制；
   扫过已完成部分 75% 后线性变淡，到右端完全透明；不受系统“动画效果”设置影响。
4. **轮播**：`CarouselUI` 持有 `CarouselModel`（当前索引、淡出项、淡入起点）。进度页每帧把显示百分比
   交给轮播：4 张图在 25/50/75% 切换，300 ms 淡出淡入，停在最后一张；没有箭头 / 圆点，不可交互
   （2026-11-11 变更）。
5. **进度映射**：NSIS 进度范围 0–30000 → 百分比；`ProgressMapper` 平滑插值（200 ms 内追上目标值，不回退）。
6. **DPI**（R2）：manifest 声明 PMv2；窗口创建时调用 `CDPI::GetDPIOfMonitor(MonitorFromPoint(...))`；
   `WM_DPICHANGED` → `SetDPI` + `ResetDPIAssets` + 按建议矩形 `SetWindowPos` + 重建阴影。
7. **错误处理**（R8）：`DuiFile` 宏配合 `AskRetry`，在应用内重试；退出时按 `dui-install.log` 回滚。

## Phase 1 Outputs

- [data-model.md](data-model.md)：安装选项、安装进度、轮播状态、扫光状态、品牌配置、校验结果码，以及页面状态机。
- [contracts/plugin-contract.md](contracts/plugin-contract.md)：插件导出函数、栈与变量约定、回调、线程模型、
  错误码、契约版本。
- [contracts/nsis-integration.md](contracts/nsis-integration.md)：`.nsi` 页面编排、宏、静默保护、回滚流程。
- [contracts/skin-resources.md](contracts/skin-resources.md)：皮肤 zip 结构、控件命名、语言包键、位图倍率规则、
  品牌替换点（FR-055）。
- [quickstart.md](quickstart.md)：环境准备、一键构建、运行与验证步骤。

## Post-Design Constitution Re-check

Phase 1 设计完成后复核（详见各契约文档）：

- 契约文档里所有会产生副作用的操作（创建快捷方式、启动产品、回滚）都由 NSIS 执行，插件只返回用户选择 → I ✅
- 插件中会在工作线程被调用的函数（`SetStage`、`AskRetry`）都标明了线程语义 → II ✅
- 皮肤资源规范要求所有位图提供 6 倍率，并约定图标不得用位图 → VI ✅、III ✅
- 静默模式下宏不调用插件，契约测试覆盖 “静默安装后 `$PLUGINSDIR` 中没有 DuiInstaller.dll” → I ✅

**结论**: 通过。

## Complexity Tracking

> 无违规，以下两项为需持续关注的风险（不是违规）：

| 风险 | 影响原则 | 处置 |
|------|----------|------|
| `!packhdr` + `mt.exe` 合并 manifest 的方案未经实测（R2） | VI | 第一个 spike 任务验证；失败则先 PATCH 修订 Constitution，再改用 `.onInit` 调用 API |
| 分层窗口在 250% 下整窗刷新的性能（R5） | IV / SC-004 | spike 测量；不达标则回退到 DWM 圆角 / `SetWindowRgn` |
| 部分 `File` 写入失败可能弹出 NSIS 原生对话框（R8） | FR-030 / IV | spike 验证 4 种失败；若会弹框，改用工作线程 `WH_CBT` 钩子转为应用内对话框 |
