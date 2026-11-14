# Quickstart: 运行中产品检查

## 构建

```powershell
pwsh -NoProfile -File scripts/build.ps1 -TestHooks -Sign
```

产物：`dist/setup-hooks.exe`（测试用，已签名——未签名时 Windows 会对每个新 exe 弹「未知发布者」，自动化测试会挂住）。
`-Sign` 只用于自动化测试；正式打包不加。

## 自动化测试

公共组（无提权）即可，串行运行，按用例挑范围（见 [docs/engineering-rules.md](../../docs/engineering-rules.md) §3）。

契约（2.3.0 两个导出 + 版本号）：

```powershell
pwsh -NoProfile -Command "& { `$c = New-PesterConfiguration; `$c.Run.Path = 'tests/contract/Contract.Tests.ps1'; `$c.Filter.FullName = @('*running*'); Invoke-Pester -Configuration `$c }"
```

冒烟（安装 / 静默 / 卸载共 7 条）：

```powershell
pwsh -NoProfile -Command "Invoke-Pester -Configuration @{ Run = @{ Path = 'tests/smoke/RunningApp.Tests.ps1' }; Output = @{ Verbosity = 'Detailed' } }"
```

| 用例 | 断言 |
|------|------|
| 重试 / 取消 | 对话框保持、产品不动；取消后安装器退出码 0、文件与卸载项不变 |
| 关闭程序 | 产品自行退出、对话框自动关闭、安装走到「完成安装」 |
| 终止进程 | 产品被结束、对话框自动关闭、安装完成 |
| 静默重装 | 产品被停止，安装退出码 0 |
| 静默 + `--ignore-installer-request-quit` | `/F` 兜底后安装成功 |
| 静默卸载 | 产品被停止，`abcd.exe` 与卸载项被删除 |
| 卸载对话框 | 终止进程 → 下一步 → 关闭，文件被删除 |

与既有对话框的回归：改动了 `DialogSpec` 与 `dialogs.xml`（新增第 4 个按钮槽），至少重跑一条两按钮用例：

```powershell
pwsh -NoProfile -Command "& { `$c = New-PesterConfiguration; `$c.Run.Path = 'tests/smoke/Rollback.Tests.ps1'; `$c.Filter.FullName = @('*retry fails again*'); Invoke-Pester -Configuration `$c }"
```

## 手工走查

1. 静默安装一次：`dist\setup-hooks.exe /S /D=%TEMP%\run-manual`，启动 `%TEMP%\run-manual\abcd.exe`。
2. 交互运行 `dist\setup-hooks.exe`，点「开始安装」→ 看到「ABCD 正在运行」。
3. 什么都不点，手动关闭产品窗口 → 对话框约 1 s 内消失，安装继续到「完成安装」。
4. 重新启动产品，再走一次：点「关闭程序」→ 产品退出、安装继续；点「终止进程」同理；点「取消」→ 安装器退出，
   安装目录内容不变。
5. 卸载：产品运行中运行 `uninstall.exe`，点「开始卸载」→ 同一对话框与卸载文案。
6. 静默：`dist\setup-hooks.exe /S /D=...`，产品运行中执行 → 产品被关闭，退出码 0；用
   `abcd.exe --ignore-installer-request-quit` 启动产品后再静默运行 → 产品被强制结束。

## 待补的门禁项

- DPI 矩阵截图：100% / 150% / 200% / 250% 下运行中对话框（4 按钮，卡片 520），以及两块不同缩放显示器间拖动。
  功能实现时未截图，回填规格时记录为后续手工验证项。
- 英文界面（`/LANG=1033`）下的对话框文案人工确认一次。
