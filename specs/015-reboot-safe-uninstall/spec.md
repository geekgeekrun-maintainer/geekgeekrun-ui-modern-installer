# Feature Specification: 重启删除计划不伤害后续安装

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "正在卸载，遇到文件锁住，计划重启后删除；然后我又安装成功。下次重启，这个计划删除的文件还会被删除吗？如果删的话可能会弄坏后面这次的安装。"

## Context

NSIS 的 `Delete /REBOOTOK` / `RMDir /r /REBOOTOK` 通过 `MOVEFILE_DELAY_UNTIL_REBOOT` 把**路径**写进
`HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\PendingFileRenameOperations`。重启时系统按路径删除，
**不区分**该路径上现在是不是后来重装的新文件。因此：卸载时对安装目录内的文件/目录安排重启删除，
用户若在重启前重装，新文件会在重启时被删，安装被弄坏。用户机器上已出现
`*1\??\C:\...\geekgeekrun-ui\resources\app.asar` 的待删项。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 卸载不安排安装目录内的重启删除（Priority: P1）

卸载时文件被占用，文件保留在原处并记录；卸载器**不**把安装目录内的文件/目录加入重启删除计划。
用户之后重装不会被旧计划删文件；被占用的文件由下一次卸载（或用户手动）处理。

**Acceptance Scenarios**:

1. **Given** 卸载时 `$INSTDIR\resources\app.asar` 被占用，**When** 卸载完成，**Then** 该文件仍在，
   `PendingFileRenameOperations` 中没有 `$INSTDIR` 下的路径。
2. **Given** 上述状态，**When** 立即重装，**Then** 安装写入的新 `app.asar` 不会在重启时被删除。
3. **Given** 没有被占用的文件，**When** 卸载，**Then** 安装目录仍像现在一样被清空/删除。

---

### User Story 2 - 安装前发现旧的重启删除计划就要求先重启（Priority: P1）

安装器在目标路径上发现已有待重启删除项（旧卸载器留下的）时，提示先重启，不开始安装；避免装完又被删。

**Acceptance Scenarios**:

1. **Given** `PendingFileRenameOperations` 中有目标安装目录下的路径，**When** 点击开始安装，
   **Then** 显示“需要重启”提示，安装不开始、不写任何文件。
2. **Given** 用户重启后（待删项已执行），**When** 再安装，**Then** 正常安装。
3. **Given** 待删项在其它目录（例如 Chrome 临时文件），**When** 安装，**Then** 不影响本次安装。

### Edge Cases

- 注册表值带 `*1` / `\??\` 前缀：解析时剥离后比较。
- 没有权限读取 HKLM：跳过检测（无法读取时不阻止安装；卸载侧已不再新增风险）。
- 待删项是目录 / 重命名目标：只要源或目标位于目标安装目录下，都提示重启（保守）。
- 安装到与旧安装不同的路径：旧计划不冲突，允许安装。

## Requirements *(mandatory)*

- **FR-001**: 卸载器 MUST NOT 对 `$INSTDIR` 下的任何文件/目录使用 `/REBOOTOK`；被占用时保留文件并记录。
- **FR-002**: 卸载完成时可删除的文件仍删除；目录为空时仍删除目录（012）。
- **FR-003**: 安装器 MUST 在开始安装前检查 `PendingFileRenameOperations`（和 `...2`），
  若 src/target 位于目标 `$INSTDIR` 下，显示“需要重启”对话框并停止安装。
- **FR-004**: 解析 MUST 处理 `*<n>` 前缀与 `\??\` NT 路径前缀，比较大小写不敏感。
- **FR-005**: 测试构建 MUST 支持 `GGR_PENDING_DELETE_TEST=<path>`，把该路径模拟为有待删项。
- **FR-006**: 静默安装、卸载其它行为、012 的默认路径判断 MUST 不变。

> 已被 `specs/017-clear-pending-reboot-deletes` 扩展：安装器现在提供提权清除这些待删项并继续的选项；
> 拒绝/清除失败时才回落到“请重启”。

## Success Criteria *(mandatory)*

- **SC-001**: 锁住一个文件卸载后，注册表没有该安装目录的待删项；文件保留。
- **SC-002**: 有旧待删项时安装器显示“需要重启”，不写文件。
- **SC-003**: 现有 Uninstall / UiFlow / 安装用例回归通过。
