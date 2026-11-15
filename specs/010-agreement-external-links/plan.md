# Implementation Plan: 协议页外链由安装器打开

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

## Summary

在 `WebPane::Callbacks` 增加 `external` 回调；WebView2 的 `NavigationStarting` 与 IE 的 `BeforeNavigate2`
识别 `ggr-open-external:` 前缀，取消导航并回调 `AgreementWindow`。`AgreementWindow` 用一个共享
`OpenUrlInBrowser()`：校验 `http(s)`，通过 `CreateProcessW` 启动 `explorer.exe "<url>"`，让浏览器以
安装程序用户身份打开；`DUI_EXTERNAL_URL_FILE` 设置时改为写文件，供 Pester 断言。

页面侧由 landing-page 负责：顶层页面把链接点击转成 `ggr-open-external:<url>`；iframe 内仍走
`geekgeekrun:open-external` postMessage（程序界面既有链路）。

## Technical Context

**Language/Version**: C++17（MSVC，Win32/x86，/MT）；Vue 2.7 + Element UI 2

**Primary Dependencies**: WebView2（NavigationStarting）、mshtml（BeforeNavigate2）、shlwapi（URL 前缀判断）

**Storage**: `DUI_EXTERNAL_URL_FILE`（测试）；无生产落盘

**Testing**: `tests/smoke/ProductAgreement.Tests.ps1`：WebView2 用 UIA 触发链接；IE 用 `IeDom` 点击 `<a>`；
断言 URL 文件内容；现有协议用例回归

**Constraints**: 不改变插件契约；外链只允许 http/https；不关闭协议窗口

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 打开浏览器是界面动作，不影响安装步骤 | ✅ |
| II. 稳定的插件契约 | 无导出函数/回调签名变化 | ✅ |
| III. 零运行时依赖与体积 | 无新增依赖 | ✅ |
| IV. 可访问性 | 链接保持可聚焦、可点击 | ✅ |
| V. 可重复构建与验证 | 两种后端各有冒烟断言 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 复用现有导航拦截点，不引入宿主对象 | ✅ |

## Decisions

### D1：自定义 scheme 而不是 WebView2 宿主对象
`ggr-open-external:` 在 WebView2 与 IE 都表现为一次可拦截的导航，现有两处导航处理器直接可用；
`AddHostObjectToScript` / `window.external` 需要分别实现两套 COM 桥，且 IE 的 `window.external` 还要
`IDocHostUIHandler`。
**拒绝**：`window.chrome.webview.postMessage` + IE `window.external` 双实现。

### D2：用 `explorer.exe` 打开，不用 ShellExecute
机器级安装进程是提权的；直接 `ShellExecute` 启动的浏览器会带管理员令牌。`explorer.exe "<url>"`
与完成页打开网站的做法一致，交给用户 shell 以普通用户身份处理。按工程约定使用 `CreateProcessW`。
**拒绝**：`ShellExecuteW` / `ExecShell`。

### D3：页面用“是否被 iframe 嵌入”分流
`window.parent !== window` → 程序界面 iframe，发 `geekgeekrun:open-external`；顶层 → 安装器，导航到
`ggr-open-external:<url>`。不需要 UA 嗅探，也不依赖 WebView2 的 `chrome.webview` 是否可见。

### D4：测试钩子 `DUI_EXTERNAL_URL_FILE`
自动化测试不能真的拉起浏览器；宿主在该变量存在时把 URL 写入文件并返回。生产路径不受影响。

## Project Structure

```text
ui/src/app/WebPane.h               # Callbacks 增加 external
ui/src/app/WebView2Pane.cpp        # NavigationStarting 识别前缀
ui/src/app/IePane.cpp              # BeforeNavigate2 识别前缀
ui/src/app/AgreementWindow.cpp     # OpenUrlInBrowser + 回调接线
tests/smoke/ProductAgreement.Tests.ps1  # 两种后端点击链接、断言 URL 文件
specs/004-agreement-dialog/contracts/agreement-page.md  # 外链约定
```

## Risks / Trade-offs

- 自定义 scheme 会被 WebView2/IE 尝试解析；必须先于“只允许首次导航”的判断取消它。
- `explorer.exe` 启动失败时没有可见提示；只记录日志，不阻塞协议确认。

## Migration Plan

1. 与 landing-page 的 Element UI/外链改动一起发布。
2. 回滚：页面回到 postMessage-only（安装器不响应），宿主改动可独立回退。
