# Contract delta: DuiInstaller.dll 1.1.0 → 1.2.0

只新增，已有导出与回调语义不变（MINOR）。实现后同步到 `docs/plugin-contract.md`。

## 新增导出

### `SetBusy <1|0>`

界面线程或工作线程均可调用（内部转到界面线程）。

- `1`：当前页面的按钮、复选框、链接、输入框暂不可用；关闭按钮、Alt+F4、Esc 的关闭请求被记下，`SetBusy 0` 后再处理；
  鼠标在窗口内显示 `IDC_APPSTARTING`；窗口仍可拖动、最小化；不改变控件的禁用外观以外的布局。
- `0`：恢复进入忙碌前的可用状态；若期间有关闭请求，按当前页面原有规则处理一次。
- 静默模式不调用（`DuiHooks.nsh` 保证）。

### `HookDialog <mode> <message>` → `ok | retry | skip | exit`

在窗口内显示模态对话框（与现有对话框同一层、同一样式），阻塞调用者直到用户选择。

| mode | 标题 | 按钮（左 → 右，最后一个为默认 / 主按钮） | 返回 |
|------|------|------------------------------------------|------|
| `info` | `hook.dlg.title`（“提示” / “Notice”） | 确定(O) | `ok` |
| `ask` | `hook.dlg.title_ask`（“步骤未完成” / “Step did not complete”） | 退出(X)、跳过(S)、重试(R) | `exit` / `skip` / `retry` |
| `fatal`（实现时新增） | 同 `info` | 确定(O) | `ok`；随后像 `AskRetry → exit` 一样按下 NSIS 隐藏的“取消”，使 `.onInstFailed` / `un.onUninstFailed` 运行（区段内钩子中止时用） |

- 对话框层的按钮槽位从 2 个扩展到 3 个；Esc / 对话框关闭按钮：`info` → `ok`，`ask` → `exit`。
- 长文本自动换行并可滚动（沿用现有对话框的规则）。

## 新增回调名（`RegisterCallback <name> <address>`）

| 名称 | 何时调用 | 线程 |
|------|----------|------|
| `finish_shown` | `ShowFinish` 显示完成页并完成首次绘制之后，调用一次 | 界面线程（在 `ShowFinish` 的模态循环中） |
| `un_done_shown` | `ShowUninstallDone` 显示卸载完成页并完成首次绘制之后，调用一次 | 同上 |

- 回调函数运行期间，`ShowFinish` / `ShowUninstallDone` 不会返回；脚本在回调里调用 `SetBusy 1`，因此用户在回调结束前无法点击完成页按钮
  （保证钩子点 5 → 6、11 → 12 的顺序）。
- **重入**：回调函数内 MAY 再次调用本插件的 `SetBusy`、`HookDialog`、`GetVersion`（以及其它插件，如 `HookRunner::Run`）。
  插件在调用回调前保存 NSIS 插件接口的全局状态（栈指针、变量区、`extra` 参数、父窗口），回调返回后恢复，
  保证外层 `ShowFinish` / `ShowUninstallDone` 压入的返回值不受影响。回调内 MUST NOT 调用 `ShowWelcome`、`ShowFinish`、
  `ShowUninstallConfirm`、`ShowUninstallDone`、`Close`（未定义行为）。
- 未注册时行为与 1.1.0 相同。

## `GetVersion`

返回 `1.2.0`。
