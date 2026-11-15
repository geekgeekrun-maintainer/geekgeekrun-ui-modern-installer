# Feature Specification: 锁文件墓碑重命名

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-16

**Status**: Draft

**Input**: User description: "加上墓碑重命名"

## Context

015 不再对安装目录使用 `/REBOOTOK`；锁住的文件保留原处，只能等下一次重装/卸载或手动删。
墓碑重命名可以安全地自动清理：把锁文件改名到一个唯一的旁路目录（安装目录的兄弟目录），
只对**墓碑路径**安排重启删除；原路径恢复为空，重装写入的新文件不会被误删。

## Requirements

- **FR-001**: 卸载删除文件失败且文件仍存在时 MUST 尝试用 `MoveFileW` 把它移动到唯一的墓碑目录
  `<父目录>\.ggr-uninstall-<tick>\<相对路径>`（父目录不可写时回退到 `$INSTDIR\.ggr-uninstall-<tick>`）。
- **FR-002**: 改名成功 MUST 释放原路径，并只对墓碑文件/墓碑目录使用 `/REBOOTOK`；MUST NOT 对
  安装目录或原路径使用 `/REBOOTOK`。
- **FR-003**: 改名失败（占用者共享模式不允许）MUST 保留原文件并调用 `DuiLogLockedFile` 写诊断日志。
- **FR-004**: 墓碑目录为空时 MUST 立即删除；有文件时 `RMDir /r /REBOOTOK` 只作用于唯一墓碑目录。
- **FR-005**: 现有 012/015/017 行为（默认路径判断、待删项检测/清除、诊断日志）MUST 不变；
  插件契约不变。

## Success Criteria

- **SC-001**: 无法 `Delete` 但可改名的锁文件被移动到唯一墓碑目录，原安装目录可继续清理。
- **SC-002**: 改名失败的锁文件保持原处，日志有 holder；`PendingFileRenameOperations` 没有安装目录路径。
- **SC-003**: 现有锁文件/待删项/卸载用例回归通过。
