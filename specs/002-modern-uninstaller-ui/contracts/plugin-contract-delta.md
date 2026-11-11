# Contract delta: DuiInstaller 插件 v1.0.0 → v1.1.0（MINOR，只新增）

已有函数（`Init`、`RegisterCallback`、`ShowWelcome`、`AttachProgress`、`SetStage`、`AskRetry`、`ShowFinish`、`ShowError`、`Close`、`GetVersion`）
语义不变；安装脚本不需要修改。`GetVersion` 返回 `1.1.0`。通用约定（栈、静默、线程）同 v1.0.0。

### `InitUninstaller <langId> <productName> <productDirName>` — UI 线程，`un.onGUIInit`

同 `Init`，但创建卸载皮肤（`window_un.xml`）。返回 `ok` 或 `error:<原因>`。静默时压 `ok` 立即返回。

### `ShowUninstallConfirm` — UI 线程，`UninstPage custom` 的 create 函数

显示确认页并运行模态循环。返回（先 `Pop` 得到动作，再 `Pop` 得到保留配置标志）：

| 栈顶 | 含义 |
|------|------|
| `start` / `cancel` | 开始卸载 / 退出 |
| `1` / `0` | 保留所有配置 |

“暂不卸载”、关闭按钮、Esc、Alt+C 均返回 `cancel`，**不弹任何对话框**。

### `AttachUninstallProgress` — UI 线程，instfiles 页的 show 函数

切换到过程页，禁用关闭按钮，“下一步”置灰，启动进度条，状态文字为“准备卸载”。

### `SetProgress <percent>` — 任意线程

0–100；插件投递到 UI 线程更新进度条与状态文字，值只增不减。

### `ShowUninstallDone` — UI 线程，`UninstPage custom` 的 create 函数

1. 进度条填满到 100%，“下一步”解禁，关闭按钮解禁并等同于“下一步”。
2. 模态等待“下一步” / 关闭 / Alt+N。
3. 发送问卷（后台线程，不等待响应）。
4. 切换到完成页，等待“关闭(L)” / 关闭 / Esc / Enter。
5. 返回，窗口保持，由脚本随后调用 `Close`。

不压栈。

### 问卷 HTTP 约定

`POST http://127.0.0.1/uninstall_survey`，`Content-Type: application/x-www-form-urlencoded; charset=UTF-8`，字段见
[data-model.md](../data-model.md) §2。响应被忽略；任何网络错误静默。
