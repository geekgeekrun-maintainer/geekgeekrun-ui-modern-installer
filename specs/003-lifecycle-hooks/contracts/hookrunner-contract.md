# Contract: HookRunner.dll 1.0.0

无界面的 NSIS 插件，只负责启动并等待一个进程。由 `DuiHooks.nsh` 调用，打包者不直接使用。
可在任何线程调用；静默模式下也会被加载（它不是 UI 插件）。

## `HookRunner::Run`

参数（按出栈顺序）:

| # | 参数 | 说明 |
|---|------|------|
| 1 | `cmdline` | 完整命令行，原样交给 `CreateProcessW` |
| 2 | `workDir` | 工作目录 |
| 3 | `timeoutMs` | 超时毫秒；`0` = 不限 |
| 4 | `contextFile` | 上下文 INI：`[context]` 每项设为子进程环境变量 `DUI_HOOK_<KEY>`；另设 `DUI_HOOK_CONTEXT` |
| 5 | `resultFile` | 结果文件路径：执行前删除；子进程退出后若存在则统一转为 UTF-16LE + BOM；另设 `DUI_HOOK_RESULT` |
| 6 | `logFile` | 钩子日志：追加写入 stdout / stderr（各截断到 64 KB）与耗时 |

返回（按入栈相反顺序，即先 `Pop` 到的是第一项）:

| # | 值 |
|---|----|
| 1 | `ok`（进程已退出）/ `timeout`（已结束整棵进程树）/ `error:<Win32 错误码>`（无法启动） |
| 2 | 返回值（十进制；非 `ok` 时为空） |
| 3 | stdout 解码后的前 1000 个字符 |

行为:

- 进程以 `CREATE_SUSPENDED | CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT` 创建，`SW_HIDE`；加入带 `KILL_ON_JOB_CLOSE`
  的 Job 后再恢复，Job 句柄在返回前关闭（命令已退出时无影响；超时时结束整棵树）。
- stdout / stderr 分别由读线程持续读取，内存中只保留各 64 KB；超出部分丢弃但继续读取，子进程不会因管道写满而卡住。
- 解码顺序：UTF-16LE BOM → 合法 UTF-8（含 BOM）→ OEM 代码页。
- 等待：若调用线程拥有窗口（`IsGUIThread` 且有可见顶层窗口），用 `MsgWaitForMultipleObjectsEx` 等待并 `PeekMessage` /
  `TranslateMessage` / `DispatchMessage`，消息钩子（DuiLib 键盘预处理）照常生效；否则直接 `WaitForMultipleObjects`。
- 不显示任何界面；不修改安装器进程自身的环境变量与当前目录。

## `HookRunner::MergeResult <resultFile> <runIni> <hook> <keepList>`（实现时新增）

NSIS 无法枚举 INI 键，结果传递（data-model §3 的 `[results]` / `[kept]`）由此函数完成：结果文件 `[result]` 中除
`message`、`action`、`keep.*` 外的键写入 `runIni` 的 `[results]`（`<hook>.<key>`）；`keep.<key>` 与 `keepList` 中列出的键写入 `[kept]`。
不压栈。

## `HookRunner::GetVersion`

返回 `1.0.0`。

正式文档：[docs/hookrunner-contract.md](../../../docs/hookrunner-contract.md)。
