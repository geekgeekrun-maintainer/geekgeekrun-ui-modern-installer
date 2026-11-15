# Implementation Plan: 重启删除计划不伤害后续安装

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

## Summary

- `DuiRemoveLogged` 的卸载分支把 `Delete /REBOOTOK` 改为立即 `Delete`；失败的文件保留并 `DetailPrint`，
  不加入重启删除。012 末尾的 `RMDir /r /REBOOTOK "$INSTDIR"` 删除，只保留立即 `RMDir /r`。
- `WelcomePage` 增加 `HasPendingRebootDelete(path)`：读取 HKLM `Session Manager` 的
  `PendingFileRenameOperations` / `...2`，剥离 `*<n>` 与 `\??\`，检查 src/target 是否在目标路径下；
  命中时弹“需要重启”对话框并中止本次安装。
- 测试钩子 `GGR_PENDING_DELETE_TEST` 让 UiFlow 用例模拟待删项。

## Technical Context

**Language/Version**: NSIS 3.13；C++17（MSVC Win32/x86）

**Primary Dependencies**: `SHGetValueW`（shlwapi）、`REG_MULTI_SZ`

**Testing**: `Uninstall.Tests.ps1`（锁文件 + 无重启计划）、`UiFlow.Tests.ps1`（待删项提示）

**Constraints**: 不改变 012 的默认路径判断；不新增插件契约

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 提示/停止由首页逻辑完成 | ✅ |
| II. 稳定的插件契约 | 无变化 | ✅ |
| III. 零运行时依赖 | 读系统注册表 | ✅ |
| IV. 可访问性 | 对话框复用现有控件 | ✅ |
| V. 可重复构建与验证 | 两个新用例 + 回归 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 去掉危险的 `/REBOOTOK` + 一个检测 | ✅ |

## Decisions

### D1：不再对安装目录使用 `/REBOOTOK`
路径级延迟删除无法区分旧文件与重装后的新文件；唯一安全的做法是不安排安装目录内的重启删除。
被占用文件保留，下一次卸载（或用户关闭占用后）再删。

### D2：安装前检测并在必要时要求重启
旧版本可能已经写入了待删项；安装器读 HKLM 的待删列表，命中目标路径时提示“需要重启”。
权限不足读不到时只能跳过，但新版卸载器不会再产生新的风险。

### D3：保守匹配 src 与 target
`*1` 删除项的 src 在安装目录下；重命名项可能 src/target 任一在目录下；两者都提示重启。

## Project Structure

```text
installer/installer.nsi          # Delete/RMDir without /REBOOTOK
ui/src/app/WelcomePage.{h,cpp}   # HasPendingRebootDelete + dialog
ui/skin/lang/{2052,1033}.xml     # reboot.pending_title/body, common.ok
tests/smoke/Uninstall.Tests.ps1  # locked file leaves no pending delete
tests/smoke/UiFlow.Tests.ps1     # GGR_PENDING_DELETE_TEST prompt
```

## Risks / Trade-offs

- 被占用文件在卸载后保留，目录可能不空（直到下一次卸载/手动删除）；这是为了避免弄坏重装。
- 读 HKLM 失败时无法检测旧待删项；新卸载器已不再生成它们。
