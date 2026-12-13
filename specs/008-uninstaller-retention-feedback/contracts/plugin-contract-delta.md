# Plugin Contract Delta: v2.3.0 → v3.0.0（MAJOR）

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

`DuiInstaller::GetVersion` 返回 `3.0.0`。本版本包含两类变更：

1. **MAJOR**：`ShowUninstallDone` 的语义改变——不再等待“下一步”、不再发送 HTTP 问卷；进度到 100% 后自动显示完成页。
2. **新增**：`SetUninstallFeedbackEnabled`、`GetUninstallFeedback`、`WaitMs`。

已有的 `Init`、`InitUninstaller`、`ShowUninstallConfirm`、`AttachUninstallProgress`、`SetProgress`、`SetStage`、`ShowFinish`、`ShowError`、`Close`、回调和其它导出签名不变；`ShowUninstallConfirm` 的返回值顺序不变。

## `ShowUninstallDone` — 语义变化（MAJOR）

| | 2.x | 3.0.0 |
|---|-----|-------|
| 进度条 | 填满到 100%，解锁“下一步” | 填满到 100%，播放填充/扫光动画 |
| 用户操作 | 等待“下一步” / 关闭 / Alt+N | 不等待用户 |
| 问卷 | 收集 `SurveyForm` 并 `POST /uninstall_survey` | 不收集、不发送 |
| 完成页 | 用户点击后切换 | 动画结束后自动切换 |
| 返回 | 完成页关闭后 | 完成页关闭后（不变） |

`AttachUninstallProgress` 不再有 `btn_next` 可禁用；区段结束时 `AdvanceTimer` 仍会自动按下隐藏的 NSIS Next，触发 `un.DoneCreate`。

## `SetUninstallFeedbackEnabled <0|1>` — UI 线程

在 `ShowUninstallDone` 之前调用。

| 输入 | 行为 |
|------|------|
| `1` | 完成页显示 `chk_feedback`（默认） |
| `0` | 完成页隐藏 `chk_feedback`；用户只会看到“关闭” |

- 静默模式（`/S`）为空操作。
- 只控制复选框可见性，不改变 `GetUninstallFeedback` 的默认值。
- 脚本 MUST 同时以构建期的 `UNINSTALL_FEEDBACK` 为门：为 `0` 时即使本函数返回 `1` 也不得打开网址。

## `GetUninstallFeedback` — UI 线程

在 `ShowUninstallDone` 返回之后、`DuiInstaller::Close` 之前调用。

| 栈顶 | 含义 |
|------|------|
| `1` | 完成页复选框为勾选（默认） |
| `0` | 用户取消勾选 |

- 没有完成页（静默、UI 未初始化、`ShowUninstallDone` 异常提前返回）时压 `1`。
- 必须在 `Close` 之前调用；关闭后再调用返回 `1`。

## `WaitMs <ms>` — UI 线程

供 `installer/include/PreUninstall.nsh` 在交互模式下等待预卸载命令与固定 5 秒间隔。

- 运行一个消息泵，最多 `ms` 毫秒后返回；期间窗口保持可拖动、可最小化、可重绘。
- 不改变页面状态，不触发卸载逻辑。
- 静默 / 无 UI 时立即返回（静默卸载不会加载插件；脚本在静默路径使用 `Sleep`）。
- 预卸载的进程轮询用 `WaitMs 100`；5 秒等待与 taskkill 由产品 `--uninstall` 命令自己完成，`WaitMs` 只负责让窗口在等待命令期间保持响应。
- 不能从页面显示回调里重入调用 `ShowUninstallDone` 等阻塞函数；本函数只等待。

## 调用顺序（`un.DoneCreate`）

```nsis
DuiInstaller::SetUninstallFeedbackEnabled ${UNINSTALL_FEEDBACK}
DuiInstaller::ShowUninstallDone   ; 自动到完成页；关闭后返回
DuiInstaller::GetUninstallFeedback
Pop $UninstallFeedback
${DuiHook} un_done_closed
DuiInstaller::Close
; "${UNINSTALL_FEEDBACK}" == "1" 且 $UninstallFeedback == "1" 时才 Call un.FeedbackUrl 并打开浏览器
```

## 退役的契约

| 项目 | 处理 |
|------|------|
| `POST http://127.0.0.1/uninstall_survey` | 3.0.0 起不再发送；`SurveyClient` / `core::Survey` 删除 |
| `GetUninstallSurveyText` | 不新增；问卷数据不再存在 |
| “下一步” / `btn_next` / Alt+N | 过程页移除；`WaitForNext()` 删除 |
| 过程页调查控件（原因 / 建议 / 联系方式） | 移除；改为占位插图 |

## 兼容性

- 旧 NSIS 脚本不调用新导出时仍能运行：完成页显示复选框，`ShowUninstallDone` 自动完成。
- 依赖 HTTP 问卷或“下一步”的外部脚本/监听器会失效；这是本 feature 的预期 MAJOR 变更。
- `GetVersion` 返回 `3.0.0`；`docs/plugin-contract.md` 同步更新。
