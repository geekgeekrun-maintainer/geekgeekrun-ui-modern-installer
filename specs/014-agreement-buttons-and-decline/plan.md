# Implementation Plan: 协议按钮文案/快捷键与拒绝确认

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

## Summary

- 语言文件更新按钮文案并加 `(D)` / `(A)`；`agreement.xml` 加宽主按钮。
- 原生窗口 `MessageHandler` 处理 `WM_SYSKEYDOWN` 的 D/A；WebView2 `AcceleratorKeyPressed` 与 IE
  `TranslateAccelerator` 在网页焦点时处理 Alt+D/A，并通过 `WebPane::Callbacks::agree` 调 `OnAgree`。
- `WelcomePage` 提取 `ConfirmExit()`：首页关闭与协议拒绝共用；`AskAgreement` 的 `Declined` 分支显示确认，
  `是` 设 `Result::Cancel`，`否` 留在首页。

## Technical Context

**Language/Version**: C++17（MSVC Win32/x86）；NSIS/DuiLib

**Testing**: `Agreement.Tests.ps1`（文案、拒绝确认、原生 Alt+A/Alt+D）、`ProductAgreement`（同意按钮名称）；
现有协议/安装/UiFlow 回归

**Constraints**: 不改插件契约；同意/协议内容/静默不变

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 确认退出仍由 NSIS/首页结果驱动 | ✅ |
| II. 稳定的插件契约 | 无变化 | ✅ |
| III. 零运行时依赖 | 无新增 | ✅ |
| IV. 可访问性 | 按钮文案/快捷键/焦点顺序保持 | ✅ |
| V. 可重复构建与验证 | UIA 用例覆盖文案、确认、快捷键 | ✅ |
| VI. HiDPI | 按钮宽度按 DuiLib 缩放 | ✅ |
| VII. 简单优先 | 复用现有确认对话框与同意函数 | ✅ |

## Decisions

### D1：三处快捷键处理
网页焦点时按键由 WebView2/IE 先收到，必须在这两处拦截；原生按钮/窗口焦点时由 `WM_SYSKEYDOWN` 处理。
WebPane 增加 `agree` 回调，拒绝复用现有 `escape` 回调（语义都是 Declined）。

### D2：拒绝确认复用首页的退出对话框
`WelcomePage` 已有 `confirm.exit_title` / `confirm.exit` + `否/是`；提取 `ConfirmExit()` 供两处使用，
行为与截图一致（默认/取消为「否」）。

### D3：按钮宽度
主按钮从 300 加到 480（窗口 860，次按钮 190），14px 字体下新文案不裁切；DuiLib 按 DPI 缩放。

## Project Structure

```text
ui/skin/lang/2052.xml, 1033.xml  # button text
ui/skin/agreement.xml            # button widths
ui/src/app/WelcomePage.cpp/.h    # ConfirmExit + AskAgreement
ui/src/app/AgreementWindow.cpp    # WM_SYSKEYDOWN, agree callback
ui/src/app/WebPane.h             # agree callback
ui/src/app/WebView2Pane.cpp      # Alt+D/A
ui/src/app/IePane.cpp            # Alt+D/A
tests/smoke/Uia.psm1             # Complete-Agreement name
tests/smoke/Agreement.Tests.ps1  # labels, confirm, native shortcuts
tests/smoke/ProductAgreement.Tests.ps1  # agree name
README.md / specs/004             # wording
```

## Risks / Trade-offs

- Alt+letter 在网页中可能被浏览器消费；三处都拦截并消费。
- 拒绝确认多一步；用户明确要求，测试同步。
