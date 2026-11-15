# Tasks: 协议页外链由安装器打开

**Input**: Design documents from `specs/010-agreement-external-links/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 宿主

- [x] T001 `ui/src/app/WebPane.h`：`Callbacks` 增加 `external(std::function<void(const std::wstring&)>)`
- [x] T002 `ui/src/app/WebView2Pane.cpp`：`NavigationStarting` 先识别 `ggr-open-external:`，取消并回调；
  保留“只允许首次导航”的既有行为
- [x] T003 `ui/src/app/IePane.cpp`：`BeforeNavigate2` 同样识别并取消
- [x] T004 `ui/src/app/AgreementWindow.cpp`：`OpenUrlInBrowser()`（仅 http/https；`DUI_EXTERNAL_URL_FILE`
  写文件；否则 `CreateProcessW` 启动 `explorer.exe "<url>"`），并接到 `cb.external`
- [x] T005 文档：`specs/004-agreement-dialog/contracts/agreement-page.md` 增加外链 scheme 约定

## Phase 2: 测试

- [x] T006 `tests/smoke/ProductAgreement.Tests.ps1`：WebView2 用 UIA 点击链接 + URI 文件断言
- [x] T007 同文件 IE 用例：经 `IeDom` 点击 `<a>` + URI 文件断言
- [x] T008 回归：协议勾选/同意、首次运行标志、静默安装、009 的安装状态跳过

## Phase 3: 验证

- [x] T009 构建 `setup-agreement-test.exe` 与产品页，运行 ProductAgreement（3 例 + 外链断言）
- [x] T010 重建生产安装包，确认页面与宿主行为一致（2026-11-15：113.43 MB；`packages/ui/dist` 的同名旧包被运行中的安装程序占用，新包以 `...-new.exe` 落盘）


## 验证记录

- 2026-11-15：`setup-agreement-test.exe`（landing-page 产品页）上 ProductAgreement 5/5 通过：
  WebView2 / IE 的 10 条条款、高亮/提示、同意写首次运行标志，以及两种后端的外链
  URL 文件断言（`https://about.zhipin.com/agreement/`）。
- 回归：009 的 4 个协议跳过用例 + 006 升级用例全通过。
- `DUI_EXTERNAL_URL_FILE` 记录路径；生产路径用 `explorer.exe` 打开（未在测试中真的拉起浏览器）。
