# Implementation Plan: 卸载清空安装目录 / 隐藏控制台窗口

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

## Summary

- 卸载末尾新增递归清理：在 `un.DuiRemoveLogged` 与已知文件删除之后，对 `$INSTDIR` 做安全边界检查，
  然后 `RMDir /r`，失败再 `/REBOOTOK`；不再要求 `$DuiRootLogged == "1"`。
- 新增 `installer/include/HiddenExec.nsh`：用 `System::Call kernel32::CreateProcessW` 以
  `CREATE_NO_WINDOW` 运行 `taskkill.exe`。替换 `installer.nsi`、`RunningApp.nsh`、`Legacy.nsh`
  里的全部 `Exec '"$SYSDIR\taskkill.exe" ...'`。
- 不改变产品停止的探测/等待/`/F` 重试逻辑，不改变插件契约。

## Technical Context

**Language/Version**: NSIS 3.13；C++ 插件不变

**Primary Dependencies**: `System` 插件（已由预检使用）；`kernel32::CreateProcessW`

**Testing**: `Uninstall.Tests.ps1` 增加“卸载后目录不存在”；现有 UiFlow/Uninstall/RunningApp 回归；
人工观察控制台窗口

**Constraints**: 安装目录安全边界；静默/保留配置语义不变；无插件契约变更

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 清理/停止仍全部在 NSIS 脚本 | ✅ |
| II. 稳定的插件契约 | 无导出函数/回调变化 | ✅ |
| III. 零运行时依赖 | 只用系统 `CreateProcessW` | ✅ |
| IV. 可访问性 | 不涉及 | ✅ |
| V. 可重复构建与验证 | Uninstall 用例 + 现有套件 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 一个清理块 + 一个隐藏执行宏 | ✅ |

## Decisions

### D1：卸载无条件递归删除安装目录（带安全边界）
旧逻辑依赖 `DuiRootLogged`，而根节点在“目录已存在”时不会写 `D|.`；应用更新新增文件也不在日志里。
用户明确要求卸载后目录为空并删除，因此在日志删除后递归清理整个 `$INSTDIR`。
安全边界照搬 `DuiValidateLockedPath` 的根/系统目录限制。

### D2：用 `System::Call CreateProcessW + CREATE_NO_WINDOW`
`Exec` 对控制台程序会创建可见控制台。`nsExec` 需要额外插件提取（静默路径的早期阶段不宜引入），
而 `System` 已由预检使用；`DuiLegacyRun` 已有同款调用。宏只负责隐藏窗口，调用点的等待/复核逻辑不变。

### D3：不把隐藏执行做成插件契约
这是 NSIS 脚本内部实现，不新增导出，插件版本不变。

## Project Structure

```text
installer/include/HiddenExec.nsh    # DuiTaskkillHidden 宏（CreateProcessW + CREATE_NO_WINDOW）
installer/include/RunningApp.nsh    # 替换 Exec taskkill
installer/include/Legacy.nsh        # 替换 Exec taskkill
installer/installer.nsi             # 替换 DuiRunningAppQuit / un.DuiRunningAppQuit/Kill；卸载末尾递归清理
tests/smoke/Uninstall.Tests.ps1     # 卸载后目录不存在
docs/engineering-rules.md           # 记录“控制台程序用隐藏 CreateProcess”
```

## Risks / Trade-offs

- 递归删除会移除用户放在安装目录里的个人文件。安装目录按产品专用目录对待；这是用户明确要求的取舍。
- `CreateProcessW` 的 `STARTUPINFO` 通过 `System::Alloc` 构造，沿用 `DuiLegacyRun` 的既有写法。
- 文件被锁时目录要到重启后才消失；安装器不阻塞。

## Migration Plan

1. 新安装包安装后，下一次卸载即使用新逻辑。
2. 现有残留目录：重新安装新包（升级）后再卸载，或手动删除。
