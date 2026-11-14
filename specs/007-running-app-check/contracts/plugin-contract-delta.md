# 插件契约增量：2.2.0 → 2.3.0（只新增）

正式文档：[docs/plugin-contract.md](../../../docs/plugin-contract.md) 的「v2.3.0」小节。本文件记录本次增量与
其验收点；两者不一致时以 `docs/plugin-contract.md` 为准。

## 导出函数

已有函数签名、返回值与压栈顺序不变。

| 函数 | 线程 / 时机 | 栈输入 | 栈输出 |
|------|-------------|--------|--------|
| `IsProductRunning <exeName>` | 任意线程、任意时刻（不触碰 UI 状态；可在 `Init` / `InitUninstaller` 之前调用） | 映像名（如 `abcd.exe`） | `running` \| `gone` |
| `ShowRunningApp <exeName>` | UI 线程；`ShowWelcome` 返回 `next` 之后、`ShowUninstallConfirm` 返回 `start` 之后 | 映像名 | `gone` \| `cancel` |

- `IsProductRunning`：`CreateToolhelp32Snapshot` 遍历进程，`_wcsicmp` 匹配映像名，且候选进程与当前进程
  `ProcessIdToSessionId` 相同。快照失败时返回 `gone`（不因探测失败阻塞安装）。
- `ShowRunningApp`：静默运行时立即返回 `cancel`，不创建窗口。`cancel` 表示用户在对话框上按了「取消」
  （或 Esc / 关闭），调用方应退出安装器；`gone` 表示产品已退出（或「重试」时已退出），调用方可以继续。

## 回调

| 名称 | 触发 | 参数 | 输出 | 约定 |
|------|------|------|------|------|
| `running_quit` | 运行中对话框「关闭程序」 | — | — | 回调发起优雅退出；对话框保持打开，直到 1 s 轮询看到产品退出 |
| `running_kill` | 运行中对话框「终止进程」 | — | — | 回调强制结束产品；对话框由轮询关闭 |

回调在 NSIS 的 UI 线程上被调用（`nsis::CallFunction`，带 `StateGuard`）；回调内可以再次调用本插件。
注册时机：`.onGUIInit`（安装）/ `un.onGUIInit`（卸载）；未注册时按「没有可执行动作」处理，对话框只等待轮询。

## 对话框语义（契约级）

- 窗口内模态对话框，复用安装器皮肤；按钮左 → 右：**取消、终止进程、关闭程序、重试**，默认按钮「重试」。
- Esc、对话框右上关闭按钮、标题栏关闭按钮均等同「取消」。
- 每秒轮询；产品退出后自动关闭并返回 `gone`。
- 「重试」在产品仍运行时保持对话框；「关闭程序 / 终止进程」只发起动作，不关闭对话框。
- 正文在发起动作后改为「正在等待 {产品} 关闭……」。

## 版本与测试

- `GetVersion` 返回 `2.3.0`。
- 契约测试：`tests/contract/running.nsi`，由 `tests/contract/Contract.Tests.ps1` 驱动；覆盖两个导出的返回值、
  静默模式下的 `ShowRunningApp`、版本号。
