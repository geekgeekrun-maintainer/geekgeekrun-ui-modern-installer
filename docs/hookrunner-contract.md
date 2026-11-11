<!-- Published copy of specs/003-lifecycle-hooks/contracts/hookrunner-contract.md, updated to the implementation
     (hookrunner/src/exports.cpp). Keep them in sync. -->
# Contract: HookRunner.dll（v1.0.0）

**Status**: Implemented (HookRunner.dll 1.0.0)，正式文档（Constitution 原则 II）

无界面的 NSIS 插件，只负责启动并等待一个进程、把结果交回脚本。由 `installer/include/DuiHooks.nsh` 调用，打包者通常不直接使用
（见 [hooks.md](hooks.md)）。可在任何线程调用；静默模式下也会被加载（它不是 UI 插件，原则 I 不受影响）。
只在配置了钩子时才被打包进安装包。

## `Run <cmdline> <workDir> <timeoutMs> <contextFile> <resultFile> <logFile>`

参数按书写顺序（第一个先出栈）:

| 参数 | 说明 |
|------|------|
| `cmdline` | 完整命令行，原样交给 `CreateProcessW` |
| `workDir` | 工作目录（空 = 继承） |
| `timeoutMs` | 超时毫秒；`0` = 不限 |
| `contextFile` | 上下文 INI：`[context]` 每一项以 `DUI_HOOK_<KEY 大写>` 设为子进程环境变量；另设 `DUI_HOOK_CONTEXT` |
| `resultFile` | 结果文件：执行前删除；子进程退出后若存在，统一转为 UTF-16LE + BOM（命令可写 UTF-8 / UTF-8 BOM / UTF-16 / ANSI）；另设 `DUI_HOOK_RESULT` |
| `logFile` | 钩子日志（UTF-16LE）：追加状态、返回值、耗时、stdout / stderr（各截断到 64 KB）、结果文件内容；启动失败时追加系统错误描述 |

返回（依次 `Pop`）:

| # | 值 |
|---|----|
| 1 | `ok`（进程已退出）/ `timeout`（已结束整棵进程树）/ `error:<Win32 错误码>`（无法启动） |
| 2 | 返回值（十进制；非 `ok` 时为空） |
| 3 | stdout 解码后的前 1000 个字符 |

行为:

- `CREATE_SUSPENDED | CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT`，`SW_HIDE`；只继承 stdin（NUL）、stdout、stderr 三个句柄。
- 子进程放入 Job 对象（`KILL_ON_JOB_CLOSE`）后再恢复运行：超时时 `TerminateJobObject` 结束整棵进程树；正常退出时先取消该限制，
  命令有意留下的进程（例如 `start app.exe`）不受影响。
- stdout / stderr 各由一个读线程持续读取，内存中只保留各 64 KB；子进程不会因管道写满而卡住。命令退出后，若孙进程仍占着管道，
  最多再等 1 秒后取消读取。
- 解码顺序：UTF-16LE BOM → UTF-8（含 BOM、合法 UTF-8）→ OEM 代码页（stdout / stderr）或 ANSI 代码页（结果文件）。
- 等待时用 `MsgWaitForMultipleObjectsEx` 并分发调用线程的窗口消息：在界面线程上调用时窗口保持响应
  （research R2 的实测：10 秒等待期间 0 次“未响应”，nsExec 为 18/23 次）。
- 不显示任何界面；不修改安装器进程自身的环境变量与当前目录。

## `MergeResult <resultFile> <runIni> <hook> <keepList>`

把一个钩子的 `[result]` 段合并进本次运行的 INI（`$PLUGINSDIR\hooks\run.ini`）：

- 除 `message`、`action`、`keep.*` 外的每个键 → `[results]` 段的 `<hook>.<key>`；
- `keep.<key>`，以及 `keepList`（逗号分隔）中列出的普通键 → `[kept]` 段的 `<key>`（后写覆盖先写）。

结果文件不存在时什么也不做。不压栈。

## `GetVersion`

返回 `1.0.0`（C++ 名 `HrGetVersion`，经 `HookRunner.def` 以 `GetVersion` 导出）。

## 契约测试

`tests/contract/hookrunner.nsi` + `tests/contract/Hooks.Contract.Tests.ps1`：返回值、上下文 / 工作目录 / 参数原样（含中文、空格、
`&`、`%`、`^`）、完整性级别与安装器相同、超时结束整棵进程树、1 MB 输出不卡且日志截断、启动失败的错误码与描述、
UTF-8 结果文件转码与合并。
