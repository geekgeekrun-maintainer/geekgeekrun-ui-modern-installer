# Feature Specification: 完成页关闭按钮直接退出

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "如果用户在安装程序最后一页点击右上角关闭按钮，则直接退出安装程序即可，不必有其他操作，即使左下角有勾选一些其它项目"

## Context

完成页的关闭按钮（右上角 X）目前被当作“完成安装”：`FinishPage` 返回 `finish`，并带上
“查看 Readme / 访问网站”两个复选框的当前值，`FinishCreate` 据此打开文件或网页；若用户此前点过
“立刻启动”，X 也可能被映射为启动产品。用户期望 X 只是退出安装器，不执行完成页的任何动作。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 点 X 直接退出（Priority: P1）

用户在完成页点击右上角关闭按钮，安装程序直接退出；即使左下角的“查看 Readme”“访问 example.com”
保持勾选，也不打开任何内容，不启动产品。

**Why priority**: 关闭按钮的语义应是“退出”，不能因为页面上的默认勾选项而产生计划外动作。

**Independent Test**: 走到完成页（两个选项保持默认勾选），点 X；安装器退出，Readme/网页/产品都没有被打开。

**Acceptance Scenarios**:

1. **Given** 完成页显示且两个选项都勾选，**When** 点击右上角关闭按钮，**Then** 安装器退出，不打开 Readme、不打开网页。
2. **Given** 同上，**When** 点击关闭按钮，**Then** 不启动产品（即使此前焦点在“立刻启动”）。
3. **Given** 完成页，**When** 点击“完成安装”或“立刻启动”，**Then** 行为与原来完全一致（按勾选项打开/启动）。
4. **Given** 静默安装，**When** 安装结束，**Then** 行为不变（不显示完成页、不打开任何内容）。

### Edge Cases

- 完成页因窗口被外部关闭（`WM_QUIT` 等）结束，而不是用户点 X：同样按“直接退出”处理，不执行完成页动作。
- `finish_shown` 钩子已经在完成页显示时执行过，无法撤回；`finish_closed` 钩子与 launch/readme/website 动作在 X 路径上都不执行。
- 关闭按钮在完成页是启用的（进度页仍禁用），与现有 FR-005/FR-044 一致。

## Requirements *(mandatory)*

- **FR-001**: 完成页关闭按钮 MUST 返回新的动作值 `close`（插件契约 2.4.0）；MUST NOT 返回 `finish`/`launch`。
- **FR-002**: `FinishCreate` 收到 `close` 时 MUST 只调用 `DuiInstaller::Close`；MUST NOT 执行
  `DuiHookSetFinish` / `finish_closed`、打开 Readme、打开网站或启动产品。
- **FR-003**: 完成页的两个复选框在 X 路径上 MUST 被忽略；它们的值 MUST NOT 影响退出行为。
- **FR-004**: “完成安装”与“立刻启动”的行为 MUST 保持不变；静默安装路径 MUST 保持不变。
- **FR-005**: `finish_shown` 钩子仍在完成页显示时执行；`finish_closed` 只在 `finish`/`launch` 动作时执行。
- **FR-006**: 插件契约版本 MUST 升到 2.4.0（新增动作值，返回压栈顺序不变）。

## Success Criteria *(mandatory)*

- **SC-001**: 完成页点 X 后安装器退出，且 `%TEMP%\abcd-finish-open.txt`（测试构建）不产生，产品进程不出现。
- **SC-002**: “完成安装”“立刻启动”的现有 UiFlow / Hooks 用例继续通过。
- **SC-003**: 关闭按钮在完成页可用、在进度页仍禁用（Caption 用例继续通过）。
