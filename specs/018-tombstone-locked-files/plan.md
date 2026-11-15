# Implementation Plan: 锁文件墓碑重命名

**Branch**: `geekgeekrun` | **Date**: 2026-11-16 | **Spec**: [spec.md](spec.md)

## Summary

- `un.DuiTombstoneInit`：首次需要时创建唯一墓碑目录（`$INSTDIR` 的兄弟目录；失败回退到
  `$INSTDIR` 内唯一子目录）。
- `un.DuiRemoveLogged`：`Delete` 后文件仍存在 → 改名到墓碑；成功则删/`/REBOOTOK` 墓碑文件；
  失败则保留并写锁诊断。
- 卸载末尾：墓碑目录为空 `RMDir`，有文件 `RMDir /r /REBOOTOK`（只针对唯一墓碑目录）。

## Technical Context

**Language/Version**: NSIS 3.13

**Testing**: 现有 `Uninstall.Tests.ps1` 锁文件用例（共享模式不允许改名时保留 + 日志）；
墓碑成功路径在真实占用（可改名）时生效，自动化不强行制造。

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 清理仍在卸载脚本 | ✅ |
| II. 稳定的插件契约 | 无变化 | ✅ |
| III. 零运行时依赖 | kernel32 `MoveFileW` | ✅ |
| IV. 可访问性 | 不涉及 | ✅ |
| V. 可重复构建与验证 | 现有锁文件用例 + 真实场景 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 一个唯一目录 + 改名 | ✅ |

## Risks

- 共享模式不允许 DELETE 访问时改名同样失败；此时保留原文件并记录 holder（015/016）。
- 墓碑目录在用户重启前会出现在安装目录旁；唯一名称，不影响重装/卸载。
- 若安装目录是驱动器根（不会通过安装校验），父目录不可写时回退到 `$INSTDIR` 内唯一子目录。
