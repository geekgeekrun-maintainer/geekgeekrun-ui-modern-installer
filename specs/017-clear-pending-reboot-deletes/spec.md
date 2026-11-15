# Feature Specification: 安装时清除待重启删除

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-16

**Status**: Draft

**Input**: User description: "卸载后未重启情况下，安装新版时，你把计划任务删除？"

## Context

015 让安装器在发现 `PendingFileRenameOperations` 里有目标安装目录的待删项时要求先重启。用户希望
**直接清除这些待删项并继续安装**，而不是被迫重启。该注册表值在 HKLM，写入需要管理员权限；
待删列表可能还包含其它软件（如 Chrome 临时文件）的项，只能删除属于本安装目录的成对条目。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 清理并继续安装（Priority: P1）

安装器发现目标目录有待重启删除项时，弹窗询问是否清除并继续；用户选“是”，安装器以管理员权限
运行一个 `/CLEARPENDING` 维护进程，只删除源/目标位于目标安装目录下的成对条目，然后继续安装。

**Acceptance Scenarios**:

1. **Given** 待删项 `app.asar` 位于目标目录，**When** 点击开始安装并选“是”，**Then** 待删项被移除，
   安装继续；重启后新文件不被删除。
2. **Given** 选“否”，**Then** 不安装；用户可重启后重试。
3. **Given** 用户拒绝 UAC / 无管理员权限，**Then** 显示“无法清除…请重启”，不安装。
4. **Given** 待删列表还有 Chrome 临时文件等其它项，**Then** 只移除本安装目录的项，其它项保留。
5. **Given** 没有待删项，**Then** 行为与现在一致（无此弹窗）。

### Edge Cases

- 待删项带 `*1` / `\??\` 前缀；解析与比较必须与 015 一致。
- 待删项是重命名（目标非空）：源或目标任一在安装目录下即删除该对。
- 清除后安装写入仍可能因文件被其它程序锁住而失败（例如 `app.asar` 正被预览程序持有）；此时按现有
  写入重试/退出流程处理。
- 维护子进程只为清除注册表而启动；不初始化 UI、不安装任何文件。

## Requirements *(mandatory)*

- **FR-001**: 安装器检测到目标路径待删项时 MUST 提供“清除并继续 / 否”选择；默认“是”。
- **FR-002**: 选“是” MUST 以管理员权限启动自身 `/CLEARPENDING /D=<目标路径>`；子进程只调用
  `ClearPendingRebootDeletes`，以退出码 0/10/11 表示 ok/denied/error，然后退出。
- **FR-003**: `ClearPendingRebootDeletes <path>` MUST 只删除源或目标位于 `<path>` 下的成对条目，
  保留其它条目；需要已提权。
- **FR-004**: 清除失败或 UAC 被拒 MUST 显示“请重启”提示并停止安装。
- **FR-005**: 测试构建 MUST 支持 `GGR_PENDING_DELETE_TEST=<path>` 模拟待删项，并在该模式下跳过提权子进程。
- **FR-006**: 插件新增只读/维护导出 `ClearPendingRebootDeletes`（契约 2.6.0）；不改变已有函数。
- **FR-007**: 没有待删项、静默安装、卸载其它行为 MUST 不变。

## Success Criteria

- **SC-001**: 模拟待删项时，选“是”能继续完成安装；不再停在“请重启”。
- **SC-002**: 真实待删项（如 `app.asar`）经清理后从注册表消失，其它软件的待删项保持不变。
- **SC-003**: 契约 `GetVersion` 2.6.0；现有用例回归通过。
