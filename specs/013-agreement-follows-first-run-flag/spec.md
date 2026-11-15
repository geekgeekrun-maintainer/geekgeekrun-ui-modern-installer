# Feature Specification: 重装/升级按首次运行标志决定协议

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "我们之前约定重装/升级时，不会弹出用户协议；这个逻辑改一下，重装/升级时，如果发现 ui-first-launch-notice-flag 不存在，那么也需要展示用户协议，否则直接继续。"

## Context

009 把协议跳过条件改成了“检测到已有安装（`$LegacyFound == "1"`）就跳过”。这会让“卸载时保留了配置但
删除了首次运行标志 / 标志被手动删除”的用户在重装/升级时不再看到协议。应用自己的
`~/.geekgeekrun/storage/ui-first-launch-notice-flag` 才是用户已逐条确认过条款的可靠记录：
它由用户在应用内同意时写入，也会在安装器里同意且安装成功时写入（008）。

本变更把判断改回这个标志：**标志存在 → 跳过；标志不存在 → 展示**。不再看 `$LegacyFound`，
也不再读旧的 `GeekGeekRun_INSTALLED_FLAG.txt`（后者仅保留生命周期标记）。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 标志存在时重装/升级不弹协议（Priority: P1）

用户之前已经同意过条款（`ui-first-launch-notice-flag` 存在），重装或升级时直接继续安装。

**Acceptance Scenarios**:

1. **Given** 本产品已安装且 `~/.geekgeekrun/storage/ui-first-launch-notice-flag` 存在，**When**
   再次安装，**Then** 不显示协议窗口。
2. **Given** 标志存在，**When** 安装，**Then** 不重写或删除标志。

---

### User Story 2 - 标志不存在时必须展示协议（Priority: P1）

用户没有可确认的同意记录（标志不存在），即使检测到旧安装，也重新展示协议；同意并安装成功后写入标志。

**Acceptance Scenarios**:

1. **Given** 本产品已安装但标志不存在，**When** 再次安装，**Then** 显示协议窗口。
2. **Given** 第 1 条的场景，**When** 用户勾选全部条款并同意、安装成功，**Then** 标志被重新写入。
3. **Given** 全新机器（无安装、无标志），**When** 安装，**Then** 显示协议窗口（与之前一致）。
4. **Given** 全新机器但保留了旧的用户配置（标志存在），**When** 安装，**Then** 直接继续，不显示协议。

### Edge Cases

- 标志文件不可读/是目录：按“不存在”处理，展示协议（安全侧）。
- 静默安装：不加载 UI，行为不变；不写标志。
- 安装器里用户同意但安装失败回滚：不写标志（现有逻辑）。
- 旧的 `GeekGeekRun_INSTALLED_FLAG.txt` 存在与否不再影响协议显示；它仍按 004 FR-020 写入/保留/删除。

## Requirements *(mandatory)*

- **FR-001**: `agreement` 回调 MUST 仅在 `$FirstRunFlag` 存在时返回 `skip`；否则返回 `show`。
  `$FirstRunFlag` = `$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag`（测试构建用
  `GGR_FLAG_DIR` 重定向）。
- **FR-002**: 回调 MUST NOT 再使用 `$LegacyFound` 判断协议，也 MUST NOT 读取
  `GeekGeekRun_INSTALLED_FLAG.txt` 的内容。
- **FR-003**: `skip` 时 MUST NOT 写应用首次运行标志；`show` 且用户同意、安装成功时 MUST 写入标志（现状）。
- **FR-004**: 静默安装、插件契约、`finish`/`close`、卸载清理等其它行为 MUST 不变。
- **FR-005**: 测试 MUST 覆盖“有安装+有标志→跳过”“有安装+无标志→展示”“无安装+无标志→展示”。

## Success Criteria *(mandatory)*

- **SC-001**: 已安装且标志存在时再次安装不出现协议；标志不存在时出现。
- **SC-002**: 全新安装始终按标志决定（通常没有标志 → 出现）。
- **SC-003**: 009 的 `Installed flag` 测试改为新语义后通过；ProductAgreement 的 fresh/link 用例继续通过。
