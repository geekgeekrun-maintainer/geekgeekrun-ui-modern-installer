# Implementation Plan: 安装时清除待重启删除

**Branch**: `geekgeekrun` | **Date**: 2026-11-16 | **Spec**: [spec.md](spec.md)

## Summary

- 插件新增 `ClearPendingRebootDeletes <path>`：读/写 `PendingFileRenameOperations` / `...2`，
  按 source/target 成对过滤，只删除目标安装目录下的条目。
- 安装器 `OnInstall` 检测到待删项时弹“清除并继续 / 否”；“是”通过 `ShellExecuteExW runas`
  启动自身 `/CLEARPENDING /D=<path>`，等待退出码；0 → 继续安装，10/11 → 提示重启。
- 维护子进程在 `.onInit` 最早处识别 `/CLEARPENDING`，调用导出后 `Quit`，不初始化 UI/预检。
- 测试钩子 `GGR_PENDING_DELETE_TEST` 让 UiFlow 用例跳过高程/提权，验证“清除后继续”。

## Technical Context

**Language/Version**: C++17（MSVC Win32/x86）；NSIS 3.13

**Primary Dependencies**: `SHGetValueW`/`SHSetValueW`、`ShellExecuteExW`、Restart Manager（WhoLocks）

**Testing**: `UiFlow.Tests.ps1`（模拟待删 → 清除 → 安装）；契约 2.6.0；现有用例回归

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 注册表维护在 NSIS 子进程，安装仍按原流程 | ✅ |
| II. 稳定的插件契约 | 只新增导出 → MINOR 2.6.0 | ✅ |
| III. 零运行时依赖 | 系统 API | ✅ |
| IV. 可访问性 | 复用现有对话框 | ✅ |
| V. 可重复构建与验证 | 模拟待删用例 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 一个过滤函数 + 一个维护模式 | ✅ |

## Decisions

### D1：只删除目标路径的成对条目
待删列表是 source/target 对；按对过滤，绝不整体清空，避免影响其它软件。
### D2：提权由安装器自身承担
`/CLEARPENDING` 挂在 `.onInit` 最早处，子进程只做注册表维护；父进程等待退出码，避免 UI/安装副作用。
### D3：失败回落到重启
UAC 拒绝或写注册表失败时，保留 015 的“请重启”安全路径。

## Risks

- 清除待删项后，旧文件仍在且可能被其它程序锁住；安装写入可能失败，按现有重试/退出处理。
- HKLM 写入需要管理员；无权限时提示重启。
