# Feature Specification: 协议按钮文案/快捷键与拒绝确认

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "NSIS安装包，协议窗口按钮内容改下，并加键盘快捷键：我不同意上方协议(D)、我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)。选择不同意上方协议后，出现'是否取消安装'的弹窗（如图）。"

## Context

协议窗口的两个原生按钮目前是「我不同意上方协议」「我已经阅读，并同意上方协议全部内容」；按钮有焦点顺序与
Tab 处理，但没有 Alt 快捷键。点击不同意 / 关闭 / Esc 后直接回到首页，没有任何“是否真的退出安装”的确认。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 新文案与快捷键（Priority: P1）

协议窗口底部按钮显示：
- 次按钮：`我不同意上方协议(D)`
- 主按钮：`我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)`

按 `Alt+D` 等同于次按钮；按 `Alt+A` 等同于主按钮。快捷键在网页获得焦点和原生按钮/窗口获得焦点时都生效。

**Acceptance Scenarios**:

1. **Given** 协议窗口，**When** 查看按钮，**Then** 文案分别为上述两段（含 `(D)` / `(A)`）。
2. **Given** 条款未全部勾选，**When** 按 `Alt+A`，**Then** 与点击主按钮一致：不关闭、未勾选项高亮/提示。
3. **Given** 条款全部勾选，**When** 按 `Alt+A`，**Then** 协议关闭、继续安装。
4. **Given** 协议窗口（网页或原生控件有焦点），**When** 按 `Alt+D`，**Then** 等同于点击次按钮。

---

### User Story 2 - 拒绝后确认是否退出安装（Priority: P1）

点击「我不同意上方协议(D)」、右上角关闭按钮或按 Esc 后，显示确认对话框：
标题「退出安装」，正文「确定要退出 {product} 的安装吗？」，按钮「否(N)」「是(Y)」。
- 「否」：回到首页，什么都不安装；
- 「是」：退出安装程序，什么都不安装。

**Acceptance Scenarios**:

1. **Given** 协议窗口，**When** 点击不同意，**Then** 出现退出确认；点「否」回到首页且未安装，点「是」退出安装器。
2. **Given** 协议窗口，**When** 点击右上角关闭或按 Esc，**Then** 同上。
3. **Given** 退出确认中，**When** 点「否」，**Then** 首页可再次点击“开始安装”并重新显示协议（勾选状态重置）。
4. **Given** 用户同意协议，**When** 安装继续，**Then** 不出现退出确认。

### Edge Cases

- 退出确认的默认/取消按钮与现有首页关闭确认一致（`confirm.exit_title` / `confirm.exit`，否是取消、是才退出）。
- 快捷键在网页里不应被浏览器自身消费（WebView2 `AcceleratorKeyPressed` / IE `TranslateAccelerator` 拦截）。
- 英文界面使用对应英文文案与相同的 `(D)` / `(A)`。

## Requirements *(mandatory)*

- **FR-001**: `agreement.disagree` / `agreement.agree` MUST 更新为上述文案（中英文），按钮宽度 MUST 容得下新文案。
- **FR-002**: `Alt+D` MUST 触发拒绝；`Alt+A` MUST 触发同意（调用现有 `OnAgree`/`checkAgreement()`）。
- **FR-003**: 快捷键 MUST 在网页焦点与原生焦点两种情况下生效：WebView2 `AcceleratorKeyPressed`、IE
  `TranslateAccelerator`、原生窗口 `WM_SYSKEYDOWN` 三处都要处理，并消费按键。
- **FR-004**: 拒绝（按钮/关闭/Esc/Alt+D）MUST 先显示 `confirm.exit_title` + `confirm.exit` 确认：
  `否` 留在首页，`是` 取消安装（`WelcomePage::Result::Cancel`）。
- **FR-005**: 同意、协议内容、首次运行标志、插件契约、静默安装 MUST 不变。
- **FR-006**: 键位与文案 MUST 写入规范与测试；UIA 名称包含 `(D)` / `(A)`。

## Success Criteria *(mandatory)*

- **SC-001**: 两个按钮的 UIA 名称与文案完全一致；Alt+A/Alt+D 在两种焦点下都生效。
- **SC-002**: 拒绝后出现退出确认；否/是的行为符合上述描述。
- **SC-003**: 现有同意/安装/错误路径回归通过。
