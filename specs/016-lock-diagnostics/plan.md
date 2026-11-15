# Implementation Plan: 卸载锁诊断日志

**Branch**: `geekgeekrun` | **Date**: 2026-11-16 | **Spec**: [spec.md](spec.md)

## Summary

插件新增 `WhoLocks <path>`：Restart Manager 查询持锁进程，返回 `pid|image;...`。卸载器在
`$INSTDIR\$3` 删除失败后调用它，把路径与持有者追加到
`~/.geekgeekrun/log/uninstall-lock.log`（测试 `GGR_LOCK_LOG` 重定向）。删除行为不变。

## Technical Context

**Language/Version**: C++17（MSVC Win32/x86）；NSIS 3.13

**Primary Dependencies**: `rstrtmgr`（Restart Manager）、`QueryFullProcessImageNameW`

**Testing**: `Uninstall.Tests.ps1` 锁文件用例断言日志；契约 `GetVersion` 2.5.0

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 诊断只观察，不改变删除流程 | ✅ |
| II. 稳定的插件契约 | 只新增导出 → MINOR 2.5.0 | ✅ |
| III. 零运行时依赖 | 系统 rstrtmgr.dll | ✅ |
| IV. 可访问性 | 不涉及 | ✅ |
| V. 可重复构建与验证 | 锁文件日志用例 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 一个只读导出 + 一段追加日志 | ✅ |

## Decisions

### D1：Restart Manager 而不是遍历句柄
`RmRegisterResources`/`RmGetList` 是系统支持、无需管理员权限的查询方式；`handle.exe` 需要额外分发。
### D2：日志写应用日志目录
`~/.geekgeekrun/log/uninstall-lock.log` 与应用日志同处，用户/支持人员容易找到；删除配置时随配置消失。
### D3：测试重定向
`GGR_LOCK_LOG`（TEST_HOOKS）避免冒烟测试写真实 `~`。

## Risks

- Restart Manager 对 `FileShare.None` 的锁可能无法读取，日志会写 `(none reported)`；真实应用/预览的锁是
  可共享读取的，能拿到进程。测试用 `FileShare.Read` 模拟可诊断的锁。
- 插件新增导入 `rstrtmgr.dll`；Windows 10 1507 已存在，导入检查通过。
