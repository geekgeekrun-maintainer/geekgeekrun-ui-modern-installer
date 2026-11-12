# Tasks: 用户协议弹窗（逐条确认）

**Input**: Design documents from `specs/004-agreement-dialog/`
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

## Phase 1: Setup

- [X] T001 `cmake/webview2.cmake`：NuGet 缓存 → 否则下载 nupkg 到 `build/_deps`、校验 SHA-512、解压；`-DWEBVIEW2_SDK_DIR=` 可覆盖；版本记入 `scripts/Toolchain.psm1`
- [X] T002 `ui/CMakeLists.txt`：链接 `WebView2LoaderStatic.lib`（+ `version`）

## Phase 2: Foundational

- [X] T003 [P] `ui/src/core/AgreementPage.{h,cpp}`：`HtmlEscape`、`ComposeAgreementPage(template, vars)`；单测 `tests/unit/test_agreement_page.cpp`（注册到 `tests/unit/CMakeLists.txt`）
- [X] T004 [P] 网页：`ui/skin/agreement/page.html`（CSS + ES5 脚本，`checkAgreement()`、高亮、toast、`no-motion`）、`agreement/2052.html`、`agreement/1033.html`（7 条，与图1一致）
- [X] T005 [P] 语言包 `ui/skin/lang/2052.xml` / `1033.xml`：增 `agreement.*`；删 `welcome.agree_prefix` / `license_link` / `agree_suffix` / `need_agree`、`license.close`、`a11y.chk_agree`；删 `ui/skin/license/`
- [X] T006 `ui/skin/agreement.xml`：标题行（`dlg_title`、`btn_close`）、`web_host`、底部按钮行（`btn_disagree`、`btn_agree`）
- [X] T007 `ui/src/app/WebPane.h`：后端接口（`Create`、`SetBounds`、`SetScale`、`Focus`、`Check(callback)`、`Destroy`、`onReady` / `onFailed` / `onEscape` / `onTabOut`）

## Phase 3: User Story 1 + 3 — 弹窗、同意与拒绝 (P1) 🎯 MVP

**Independent Test**: 首页无协议复选框；开始安装 → 协议窗口 → 全选同意 → 安装；不同意 / 关闭 / Esc → 回首页

- [X] T008 [US1] `ui/src/app/WebView2Pane.cpp`：环境（用户数据 `<插件目录>\wv2`）→ 控制器 → 设置 / 事件（导航白名单、新窗口、Esc、焦点出界）→ 导航；`RasterizationScale`；`ExecuteScript` 检查
- [X] T009 [US1] `ui/src/app/AgreementWindow.{h,cpp}`：创建（非分层、DWM 圆角、阴影、居中于 owner、按显示器 DPI）、写 `agreement.html`、选择后端、模态循环、按钮 / 关闭 / Esc / Alt+F4、`WM_DPICHANGED`、Tab 顺序、MSAA（`AccessibleWindow`）
- [X] T010 [US1] `ui/skin/welcome.xml` + `ui/src/app/WelcomePage.cpp` / `Pages.h`：删协议复选框 / 链接 / `OnLicense`；`OnInstall` 路径检查通过后弹协议窗口；本次运行记住已同意（FR-003）；`Failed` 显示 `agreement.err`
- [X] T011 [US1] 冒烟辅助 `tests/smoke/helpers/Smoke.psm1`：`Get-AgreementWindow`、`Get-AgreementCheckBoxes`、`Complete-Agreement`；改造 `Caption` / `Carousel` / `Hooks` / `Keyboard` / `Rollback` / `UiFlow` 冒烟、`tests/contract/Contract.Tests.ps1`、`scripts/dpi-screens.ps1`、`scripts/perf-check.ps1`

## Phase 4: User Story 2 — 未勾选提示 (P1)

- [X] T012 [US2] `tests/smoke/Agreement.Tests.ps1`：不勾选 / 部分勾选点同意 → 窗口仍在、安装未开始、toast 文本含正确条数；勾选后再同意 → 继续；取消勾选不高亮（读取 `.highlight` 的可访问描述）

## Phase 5: User Story 4 — IE 兜底 (P2)

- [X] T013 [US4] `ui/src/app/IePane.cpp`：`CWebBrowserUI`（强制 IE）+ 事件处理子类（右键、快捷键、导航白名单、Esc）、`OLECMDID_OPTICAL_ZOOM`、`InvokeMethod` 检查；WebView2 同步 / 异步失败或 10 s 未就绪时切换；`DUI_AGREEMENT_ENGINE=ie`
- [X] T014 [US4] `Agreement.Tests.ps1` 以两种后端各跑一遍（断言网页子窗口类名；IE 经 `WM_HTML_GETOBJECT` 访问 DOM，验证高亮）

## Phase 6: Polish

- [X] T015 [P] 文档：`README.md`、`docs/plugin-contract.md`（`ShowWelcome` 的 `next` 隐含已同意）、`specs/001-modern-installer-ui/contracts/skin-resources.md` 指向 delta
- [ ] T016 一键构建 + `scripts/test.ps1` 全部通过；`size-report.ps1` 体积增量 ≤ 300 KB
  （2026-11-12：92 / 94 通过，余下 2 项为卸载程序的环境相关测试，见 review/README.md；体积 +56 KB）
- [X] T017 DPI 截图 100% / 150% / 200% / 250%（WebView2 与 IE）→ `specs/004-agreement-dialog/review/`
- [X] T018 检查安装结束后 `%TEMP%` 中无 `agreement.html` / `wv2` 残留（SC-005）

## Phase 7: 验收后的修正与追加（2026-11-12 / 13）

- [X] T019 Windows 10 1507 无法加载（“无法加载安装界面： 2052”）：`dpi::WindowDpi` / `dpi::SystemDpi` 运行时查找
  `GetDpiForWindow` / `GetDpiForSystem`；新增 `scripts/verify-imports.ps1` 并接入 `build.ps1`（FR-023）
- [X] T020 测试：`Wait-WelcomeReady`（首页淡入期间点击会丢失），`Open-Agreement` 失败时结束自己启动的安装程序
- [X] T021 角上按钮直角：`CaptionButton` 删 `corner` / `cornerradius`，`BoxUI` 裁切子控件，flat 按钮直角（FR-024）
- [X] T022 原生文字 ClearType 渲染：`gfx::PrepareText`（FR-025）
- [X] T023 已安装标记 + 插件契约 2.1.0 回调 `agreement`：`installer.nsi`（写入 / 回滚 / 卸载删除、`DuiAgreementCheck`）、
  `App::AgreementRequired`、`WelcomePage::AskAgreement`；测试构建 `ABCD_FLAG_DIR`；契约测试版本 2.1.0（FR-020、FR-021）
- [X] T024 标记内容 `1234`、包含判断（逐行）、随“保留所有配置”保留 / 删除；`Agreement.Tests` / `Uninstall.Tests` 覆盖
- [X] T025 卸载进度结束后状态文字“卸载完成”：`ShimmerProgressUI::ShimmerFinished`、`UninstallProgressPage::UpdateStatus`（FR-022）
- [X] T026 WebView2 数据目录：创建前探测可写、每次打开新目录、异步失败 / 超时时结束浏览器进程；`DUI_WEBVIEW2_DATA` 回归测试（FR-026）
- [X] T027 文档同步：spec FR-020..026、plan、data-model、research R10..R14、contracts（plugin-contract-delta、skin-resources-delta）、
  002 spec / plan / quickstart 的卸载完成网址

## Dependencies

T001–T002 → T008；T003–T007 → T009；T009 → T010 → T011 → T012；T013 依赖 T009；T016–T018 最后。
T023 → T024；T019–T022、T025、T026 相互独立。
