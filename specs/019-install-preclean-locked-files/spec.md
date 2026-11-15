# Feature Specification: 安装侧预清理锁文件

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-16

**Status**: Draft

**Input**: User description: "加上安装侧预清理"

## Context

018 的墓碑重命名只在**卸载**侧生效。若卸载时文件既不能被删除、也不能被改名（占用者未授予
DELETE 共享），文件会留在安装目录；未重启就重装时，`File` 写入该路径会失败，只能让用户
重试或退出。安装侧预清理在写入每个目标文件之前先检测它是否可写：不可写且是普通文件时，
先把它改名到唯一的 `.ggr-install-<tick>` 目录，让原路径空出来再写入。

## Requirements

- **FR-001**: 安装每个 payload 文件之前，若目标已存在、是普通文件、且以追加方式打开失败
  （只读/被占用/无写权限），安装器 MUST 尝试用 `MoveFileW` 把它移到唯一的
  `<安装目录父目录>\.ggr-install-<tick>\<相对路径>`；父目录不可写时回退到 `$INSTDIR\.ggr-install-<tick>`。
- **FR-002**: 改名成功 MUST 继续写入新文件；只对墓碑文件/墓碑目录使用 `/REBOOTOK`，
  MUST NOT 对安装目录或原路径使用 `/REBOOTOK`。
- **FR-003**: 改名失败 MUST 保留原文件，并把占用者（`WhoLocks`）追加到
  `~/.geekgeekrun/log/install-lock.log`，随后沿用现有“重试 / 退出安装”流程；静默安装 Abort 并回滚。
- **FR-004**: 目标路径是目录或 reparse point 时 MUST NOT 移动，交给现有写入失败流程。
- **FR-005**: 安装成功或失败后 MUST 清理墓碑目录：空目录立即删，非空只对唯一墓碑目录
  `RMDir /r /REBOOTOK`。018 的卸载侧行为 MUST 不变。
- **FR-006**: 测试构建 MUST 支持 `GGR_INSTALL_TOMBSTONE_TEST=<相对路径>` 强制走墓碑分支，
  `GGR_INSTALL_LOCK_LOG` 重定向日志；生产构建不包含这些行为。

## Success Criteria

- **SC-001**: 目标路径上的只读/可改名锁文件在安装前被移到唯一墓碑目录，安装成功，原路径为新文件。
- **SC-002**: 不可改名的共享读锁文件保持原处，安装（静默）失败/回滚，日志记录 `locked:` 与 `holders:`。
- **SC-003**: 安装目录和 `PendingFileRenameOperations` 中没有 `$INSTDIR` 下的路径。
- **SC-004**: 现有安装/卸载/墓碑用例回归通过。
