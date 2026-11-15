# Tasks: 协议按钮文案/快捷键与拒绝确认

**Input**: Design documents from `specs/014-agreement-buttons-and-decline/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 文案与布局

- [x] T001 `ui/skin/lang/2052.xml` / `1033.xml`：`agreement.disagree` / `agreement.agree` 新文案 + `(D)+(A)`
- [x] T002 `ui/skin/agreement.xml`：主按钮加宽到 480、次按钮 190

## Phase 2: 快捷键

- [x] T003 `ui/src/app/WebPane.h`：Callbacks 增加 `agree`
- [x] T004 `ui/src/app/WebView2Pane.cpp`：AcceleratorKeyPressed 处理 Alt+D/A（put_Handled）
- [x] T005 `ui/src/app/IePane.cpp`：TranslateAccelerator 处理 WM_SYSKEYDOWN Alt+D/A
- [x] T006 `ui/src/app/AgreementWindow.cpp`：WM_SYSKEYDOWN D/A；接 cb.agree = OnAgree

## Phase 3: 拒绝确认

- [x] T007 `ui/src/app/WelcomePage.{h,cpp}`：提取 `ConfirmExit()`；关闭处理器复用
- [x] T008 `AskAgreement` 的 Declined 分支显示确认：是 → `Result::Cancel`，否 → 留在首页

## Phase 4: 测试与文档

- [x] T009 `tests/smoke/Uia.psm1` / `Agreement.Tests.ps1` / `ProductAgreement.Tests.ps1`：
      新按钮名、拒绝确认、原生 Alt+A/Alt+D
- [x] T010 `README.md` / `specs/004-agreement-dialog/spec.md`：文案与确认行为同步
- [x] T011 `.specify/feature.json` / `CLAUDE.md` 指向 014
- [x] T012 构建 test installer，运行 Agreement / ProductAgreement / 拒绝确认用例；重建正式包


## 验证记录

- 2026-11-15：Agreement.Tests 非提权用例全部通过：WebView2/IE 按钮文案、拒绝后的“退出安装”确认（否返回首页）、
  原生 Alt+A（全选同意）/Alt+D（拒绝并确认）；013 的 5 个标志用例；改造后的 Upgrade 2/2
  （有标志→跳过，无标志→展示协议）。
- ProductAgreement 5/5：Element UI 页面、外链、静默安装；同意按钮新名称可被 UIA 找到。
- 网页焦点下的 Alt+D/A 由 WebView2 `AcceleratorKeyPressed` / IE `TranslateAccelerator` 处理；
  自动化只覆盖原生窗口快捷键，网页焦点路径未单独注入按键。
- 生产安装包：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，113.46 MB，
  SHA256 `20D3AEFCD1D1B744AE6C5AA9B69358E28921B33875B219502D5F3B2B11A32A8C`。
