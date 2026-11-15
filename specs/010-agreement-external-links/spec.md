# Feature Specification: 协议页外链由安装器打开

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "安装程序中，如图所示的链接打不开；你看点击后是否可以调用 Shell 打开这个链接，做到安装程序中与程序界面中都可以打开？"

## Context

产品协议页（landing-page）里的《BOSS直聘用户协议》链接在安装器中点击无反应：协议窗口的 WebView2 / IE
宿主会取消一切后续导航，页面也没有向原生侧传递“打开这个 URL”的通道。程序界面里的 iframe 宿主已通过
`postMessage` 把链接转给 Electron 的 `open-external-link`，安装器需要一条等价的通道。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 安装器里点击协议外链用系统浏览器打开（Priority: P1）

用户在安装器的协议窗口点击《BOSS直聘用户协议》，默认浏览器打开该网址；协议窗口保持打开、条款勾选状态不变。

**Why priority**: 协议正文引用了 BOSS 直聘的条款，用户需要能实际读到它，否则无法完成知情确认。

**Independent Test**: 打开协议窗口，点击链接，观察浏览器打开 `https://about.zhipin.com/agreement/`，协议窗口仍在。

**Acceptance Scenarios**:

1. **Given** 协议窗口已加载，**When** 点击《BOSS直聘用户协议》，**Then** 系统默认浏览器打开该 URL。
2. **Given** 同一次点击，**When** 浏览器已打开，**Then** 协议窗口仍显示原页面，未导航离开，勾选状态不变。
3. **Given** WebView2 不可用、走 IE 兜底，**When** 点击链接，**Then** 行为相同。

### Edge Cases

- 页面传入非 `http`/`https` 的 URL：宿主 MUST NOT 交给系统打开，也不得导航。
- 用户连续点击：每次都打开（或聚焦）浏览器，不累积导航。
- 机器级安装（提权）时：浏览器应以当前用户身份打开（通过 Explorer），而不是以管理员身份运行。
- `DUI_EXTERNAL_URL_FILE` 已设置（测试）：宿主把 URL 写入该文件而不是真的打开浏览器。

## Requirements *(mandatory)*

- **FR-001**: 页面 MUST 在顶层（安装器）时把外链表达为 `ggr-open-external:<url>` 导航；MUST NOT 直接导航到目标 URL。
- **FR-002**: WebView2 的 `NavigationStarting` 与 IE 的 `BeforeNavigate2` MUST 在取消导航前识别该前缀，
  取出 URL、取消导航，并交给宿主打开。
- **FR-003**: 宿主 MUST 只接受 `http://` / `https://` URL；其它协议 MUST 忽略且不导航。
- **FR-004**: 打开浏览器 MUST 通过 `explorer.exe` + `CreateProcessW`（当前用户上下文），不使用
  `ShellExecuteEx` / `ExecShell`；打开失败只记录日志，不影响协议窗口。
- **FR-005**: 打开外链 MUST NOT 关闭协议窗口、改变勾选状态或影响 `window.checkAgreement()`。
- **FR-006**: 插件契约 MUST NOT 变化（`agreement` 回调与 `ShowWelcome` 语义不变）。
- **FR-007**: 测试构建 MUST 支持 `DUI_EXTERNAL_URL_FILE`：设置时把 URL 写入该文件，便于自动化断言。

## Success Criteria *(mandatory)*

- **SC-001**: WebView2 与 IE 两种后端点击链接都能记录/打开正确的 URL，协议窗口保持。
- **SC-002**: 非 http(s) 链接不会被打开。
- **SC-003**: 现有协议勾选、同意、首次运行标志、静默安装用例全部继续通过。
