# Implementation Plan: 用户协议弹窗（逐条确认）

**Branch**: `004-agreement-dialog` | **Date**: 2026-11-12 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/004-agreement-dialog/spec.md`

## Summary

首页去掉“我已阅读并接受用户协议”复选框与链接；“开始安装”通过路径检查后，弹出一个独立的模态“用户协议”窗口。窗口的标题栏与底部按钮
是 DuiLib 原生控件（风格同现有对话框），中部是打包在皮肤里的网页。网页暴露全局方法 `checkAgreement()`：全部勾选返回 `true`；否则高亮
未勾选条款、toast 提示并返回 `false`。原生“同意”按钮调用它，`true` 才关闭窗口并让 `ShowWelcome` 返回 `next`。

技术路线（详见 [research.md](research.md)）：

- **独立的非分层窗口**（`AgreementWindow`）：安装窗口是分层窗口（`WS_EX_LAYERED`），WebView2 / ActiveX 子窗口无法在其上绘制，
  所以协议窗口是安装窗口拥有的另一个顶层窗口；Windows 11 由 DWM 画圆角，阴影沿用 DuiLib 的阴影窗口。
- **WebView2 优先**：自写约 250 行的宿主（`WebView2Pane`），**静态链接** SDK 的 `WebView2LoaderStatic.lib`（不随包分发
  `WebView2Loader.dll`）；用户数据目录放在 `$PLUGINSDIR\wv2\<第 n 次打开>`，随 NSIS 临时目录一起删除。启动前先探测目录可写，
  否则直接用 IE（WebView2 自己的数据目录错误框无法关闭，见 research R2）。
- **IE 兜底**：WebView2 Runtime 不存在、或环境 / 控制器创建失败（同步或异步）时，改用 DuiLib 自带的 `CWebBrowserUI`
  （强制 IE 模式，`IEPane`）；脚本调用走 `IDispatch`。
- **网页**：`ui/skin/agreement/page.html`（样式 + ES5 脚本，IE11 与 Chromium 通用）+ 每种语言一个正文片段
  `agreement/2052.html` / `1033.html`；插件替换占位符后写到 `$PLUGINSDIR\agreement.html` 再导航（file:// URL）。
- **缩放**：网页缩放由插件按 DuiLib 当前缩放显式设置（WebView2 `RasterizationScale`，IE `OLECMDID_OPTICAL_ZOOM`），因此
  `DUI_FORCE_SCALE`、跨显示器拖动时网页与原生控件比例一致。
- **插件契约 2.1.0（只新增）**：`ShowWelcome` 仍返回 `next|cancel` + 快捷方式，`next` 隐含已同意；新增回调 `agreement`，
  在显示协议前由 NSIS 决定是否跳过（`~/ABCD_INSTALLED_FLAG.txt` 含 `1234` 时跳过），见
  [contracts/plugin-contract-delta.md](contracts/plugin-contract-delta.md)。皮肤资源契约有删改（见
  [contracts/skin-resources-delta.md](contracts/skin-resources-delta.md)）。

验收后追加的改动（spec FR-020..FR-026，tasks T019..T027）：已安装标记文件与 `agreement` 回调（NSIS 写入 / 判断 / 随配置删除）；
卸载完成后状态文字“卸载完成”；Windows 10 1507 可加载（运行时查找 1607+ DPI API，构建检查导入表）；角上按钮直角 + 圆角容器裁切；
原生文字改用 ClearType 渲染；WebView2 数据目录探测 / 每次打开新目录 / 失败时结束浏览器进程。

## Technical Context

**Language/Version**: C++17（MSVC 14.44，Win32/x86，`/MT`）；HTML + CSS + ES5 JavaScript；NSIS 3.13（`installer.nsi`：已安装标记文件、
`agreement` 回调）；PowerShell 7

**Primary Dependencies**: DuiLib_Ultimate @ `6c06c41`（含 `CWebBrowserUI` 与 WebView2 SDK 头文件副本）；Microsoft.Web.WebView2 SDK
**1.0.2903.40**（仅 `build/native/x86/WebView2LoaderStatic.lib`，构建时从本机 NuGet 缓存或 nuget.org 获取并校验 SHA-512）；
运行时：WebView2 Runtime（Evergreen，可缺失）/ `mshtml`（系统自带）

**Storage**: `$PLUGINSDIR\agreement.html`（每次打开时写入）、`$PLUGINSDIR\wv2\<n>\`（WebView2 用户数据），NSIS 退出时随 `$PLUGINSDIR` 删除；
`~/ABCD_INSTALLED_FLAG.txt`（`$PROFILE`，内容 `1234`；测试构建可由 `ABCD_FLAG_DIR` 改目录）

**Testing**: doctest（`core/AgreementPage` 占位符替换）；Pester 冒烟：新增 `Agreement.Tests.ps1`（WebView2 与 IE 两遍：不勾选 / 部分勾选 /
全部勾选、高亮与 toast、不同意 / 关闭 / Esc、二次打开状态重置）；改造现有冒烟测试的首页流程（`Complete-Agreement` 辅助函数）

**Target Platform**: Windows 10 1809+ / Windows 11 x64（安装器为 x86 进程）

**Project Type**: 桌面安装器（NSIS 脚本 + 原生 C++ 插件）

**Performance Goals**: 点击到窗口出现 ≤ 0.5 s；网页可交互 ≤ 2 s（WebView2 冷启动）（SC-002）

**Constraints**: 单个 exe，不分发额外 DLL；体积增量 ≤ 300 KB（SC-005）；网页离线；不得导航离开 / 弹窗 / 右键 / 开发者工具 / 缩放快捷键

**Scale/Scope**: 1 个新窗口（皮肤 `agreement.xml`）；2 个网页后端；1 个网页模板 + 2 个语言片段；首页删 3 个控件；约 15 项新测试

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 协议窗口只呈现与收集“是否同意”，不写文件（`$PLUGINSDIR` 中的临时网页与浏览器缓存不是安装步骤）；`ShowWelcome` 结果不变；静默安装不加载插件、视为同意 | ✅ |
| II. 稳定的插件契约 | 导出函数与返回值不变；新增回调 `agreement` → MINOR 2.1.0（[contracts/plugin-contract-delta.md](contracts/plugin-contract-delta.md)，同步 `docs/plugin-contract.md`）；“是否跳过协议”由 NSIS 判断（原则 I）；皮肤资源契约的删改记录在 delta 文档；网页 ↔ 原生的接口（`checkAgreement()`）写入 [contracts/agreement-page.md](contracts/agreement-page.md) | ✅ |
| III. 零运行时依赖与体积 | WebView2 Loader 静态链接；Runtime 缺失时用系统自带 IE 组件，不要求用户预装任何东西；体积增量由 `size-report.ps1` 输出，预计 ~150 KB | ✅（见 Complexity Tracking） |
| IV. 现代化且可访问 | DWM 圆角 + 阴影（Win10 方角，优雅降级）；Tab 在网页与按钮间移动、Esc 拒绝；网页复选框有 `aria-label`，toast 为 `role="alert"`；文案 zh-CN + en-US；toast / 高亮过渡尊重“显示动画”（`prefers-reduced-motion` 与系统设置） | ✅ |
| V. 可重复构建与自动化验证 | SDK 版本与哈希固定在 `cmake/webview2.cmake`（版本同时记入 `scripts/Toolchain.psm1`），一条命令自动获取；构建检查插件导入表（`scripts/verify-imports.ps1`，Windows 10 1507）；两种网页后端各有冒烟测试；附 DPI 截图 | ✅ |
| VI. HiDPI | 协议窗口按所在显示器 DPI 初始化、处理 `WM_DPICHANGED`；网页缩放跟随 DuiLib 缩放；截图覆盖 100% / 150% / 200% / 250% | ✅ |
| VII. 简单优先 | 只做 spec 要求的协议窗口；IE 兜底复用 DuiLib 现成控件；WebView2 宿主只实现所需的事件（导航拦截、焦点、按键、脚本调用） | ✅ |

## Project Structure

### Documentation (this feature)

```text
specs/004-agreement-dialog/
├── spec.md
├── plan.md              # 本文件
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── agreement-page.md         # 网页 ↔ 原生接口、占位符、样式约定
│   ├── plugin-contract-delta.md  # 插件契约 2.1.0：agreement 回调
│   └── skin-resources-delta.md   # 001 皮肤资源契约的删改
├── review/              # DPI 截图与完整测试记录
├── assets/              # 设计图 1–3
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
ui/
├── skin/
│   ├── agreement.xml               # 新：协议窗口皮肤（标题、关闭、web_host、两个按钮）
│   ├── agreement/page.html         # 新：网页模板（CSS + ES5 脚本，checkAgreement()）
│   ├── agreement/2052.html         # 新：中文正文片段
│   ├── agreement/1033.html         # 新：英文正文片段
│   ├── welcome.xml                 # 删 chk_agree / link_license / lbl_agree_suffix
│   ├── license/                    # 删
│   └── lang/2052.xml, 1033.xml     # 删 welcome.agree_* / need_agree / license.close；增 agreement.*
├── src/
│   ├── core/AgreementPage.{h,cpp}  # 新：占位符替换、HTML 转义（纯逻辑，可单测）
│   ├── app/AgreementWindow.{h,cpp} # 新：模态窗口、按钮、键盘、DPI、后端选择与回退
│   ├── app/WebPane.h               # 新：后端接口
│   ├── app/WebView2Pane.cpp        # 新：WebView2 宿主
│   ├── app/IePane.cpp              # 新：CWebBrowserUI（IE 模式）宿主
│   ├── app/WelcomePage.cpp         # 改：OnInstall 末尾弹协议窗口（先问 agreement 回调）；删 OnLicense
│   ├── app/UninstallPages.cpp      # 改：扫光结束后状态文字“卸载完成”
│   ├── controls/                   # 改：Gfx（ClearType 文字）、ButtonControls（角上按钮直角）、BasicControls（RoundBox 裁切）
│   ├── dpi/DpiController.{h,cpp}   # 改：WindowDpi / SystemDpi（运行时查找 1607+ API）
│   └── plugin/App.{h,cpp}          # 改：agreement 回调、契约 2.1.0、Close 时等待 WebView2 浏览器进程退出
└── CMakeLists.txt                  # 改：链接 WebView2LoaderStatic.lib（WEBVIEW2_SDK_DIR）
installer/installer.nsi             # 改：已安装标记文件（写入 / 回滚 / 随配置删除）、DuiAgreementCheck 回调
cmake/webview2.cmake                # 新：WebView2 SDK（NuGet 缓存 / nuget.org 下载 + SHA-512 校验）
scripts/verify-imports.ps1          # 新：插件导入表检查（build.ps1 调用）
tests/unit/test_agreement_page.cpp  # 新
tests/smoke/Agreement.Tests.ps1     # 新（含已安装标记、WebView2 数据目录回落）
tests/smoke/helpers/Uia.psm1        # 改：Complete-Agreement / Wait-WelcomeReady 等；其余测试改用它
tests/smoke/helpers/Smoke.psm1      # 改：ABCD_FLAG_DIR（测试不碰真实主目录）
```

**Structure Decision**: 沿用现有单插件结构；协议窗口与首页同属 `ui/src/app`，纯逻辑放 `ui/src/core`（可单测）。

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| 新增第三方依赖：WebView2 SDK 的静态 Loader（原则 VII） | 用户明确要求 WebView2 优先；静态链接避免分发 `WebView2Loader.dll`（原则 III 单 exe） | 只用 IE：用户要求 WebView2 优先，且 IE 组件已停止演进；动态加载 `WebView2Loader.dll`：需要随包释放额外 DLL，DuiLib 的 `CWebBrowserUI` WebView2 模式还会把用户数据写到 exe 旁边（下载目录 / Program Files） |
| 第二个顶层窗口（其它对话框都是安装窗口内的遮罩层） | 网页子窗口不能在分层窗口上绘制 | 把安装窗口改为非分层：会失去现有的抗锯齿圆角与淡入淡出，影响所有页面 |
