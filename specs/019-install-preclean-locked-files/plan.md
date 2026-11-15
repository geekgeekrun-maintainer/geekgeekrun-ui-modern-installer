# Implementation Plan: 安装侧预清理锁文件

**Branch**: `geekgeekrun` | **Date**: 2026-11-16 | **Spec**: [spec.md](spec.md)

## Summary

- 在 `_DuiFile` 写入前调用 `DuiInstallPreClean`：普通文件 + 追加打开失败 → 改名到唯一
  `.ggr-install-<tick>`；成功则原路径空出，失败则写 `install-lock.log` 后走现有重试/退出。
- 新增安装侧墓碑变量与函数（`DuiInstallTombstoneInit`、`DuiInstallPreClean`、
  `DuiInstallLogTombstone`、`DuiInstallLogLocked`、`DuiInstallTombstoneCleanup`）。
- 安装成功/失败回调清理墓碑目录；只对唯一墓碑路径 `/REBOOTOK`。

## Technical Context

**Language/Version**: NSIS 3.13

**Testing**: `tests/smoke/InstallPreclean.Tests.ps1`：强制墓碑成功；共享读锁静默失败 + holder 日志。

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 清理在安装脚本；插件只提供 WhoLocks | ✅ |
| II. 稳定的插件契约 | 无新导出/版本变化 | ✅ |
| III. 零运行时依赖 | kernel32 `GetFileAttributesW`/`MoveFileW` | ✅ |
| IV. 可访问性 | 不涉及 | ✅ |
| V. 可重复构建与验证 | 测试钩子 + 真实文件句柄 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 写入前一次检查 + 唯一墓碑 | ✅ |

## Risks

- 每次写入前对已存在目标做一次 `FileOpen a`；仅升级/覆盖时有成本（233 次打开），可忽略。
- 可改名但不可写的文件被移走后，旧进程仍从墓碑路径读取；重启后墓碑删除。
- 改名失败时仍是现有重试/回滚行为；日志只帮助定位占用者，不自动杀进程。
- 安装失败回滚不会恢复被移走的旧文件（与现有升级失败语义一致），墓碑按唯一路径清理。
