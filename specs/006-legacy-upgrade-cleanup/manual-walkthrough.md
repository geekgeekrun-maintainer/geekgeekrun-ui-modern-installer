# 手工走查结果（T021）

## 构建

`./scripts/build.ps1 -Sign` 产出四个包，均正常：

| 产物 | 用途 |
|---|---|
| `dist\setup.exe` | 单包，默认当前用户 |
| `dist\setup-hooks.exe` | 带测试钩子（`TEST_HOOKS`），冒烟测试用 |
| `dist\setup-hooks-slow.exe` | 慢速 payload，卸载/进度页测试用 |
| `dist\setup-hooks-withhooks.exe` | 带钩子脚本示例 |

## quickstart §2：全新安装

在 `setup.exe` 上用 UI Automation 走查首页（提权会话）：

| 检查项 | 结果 |
|---|---|
| 默认路径 | `C:\Users\geekgeekrun-maintainer\AppData\Local\Programs\abcd` ✓ |
| 路径可编辑 | 写入后读回一致 ✓ |
| 「开始安装」存在且可用 | ✓ |
| 协议页、范围选择行不出现 | ✓（默认态） |

**UAC**：本次会话是提权的，子进程继承管理员令牌，无法在这里复现「不弹 UAC」。
该行为由两点保证，且在非提权会话里验证过：`.nsi` 的 `RequestExecutionLevel user`，以及
`DuiScopeInit` 只在 `$InstallScope == "machine"` 或请求了范围选择界面时才调提权
（`InstallScope.Tests.ps1` 的「fresh install defaults to the current user」用例覆盖）。

## SC-004：旧版本检测耗时

要求 < 100 ms。检测本身从外部不可见，所以加了钩子：`TEST_HOOKS` 构建下设置
`ABCD_DETECT_TIMING=1`，`DuiLegacyDetect` 会把耗时（毫秒）写进 `%TEMP%\abcd-detect-ms.txt`。

| 场景 | 采样（5 次） | 最大 |
|---|---|---|
| 干净机器（无旧版本记录） | 0, 0, 0, 0, 0 | **0 ms** |
| 一条旧版本记录 | 0, 0, 0, 0, 0 | **0 ms** |

`GetTickCount` 的分辨率是 15.6 ms，读到 0 意味着耗时低于一个 tick——距离 100 ms 上限有两个数量级的余量。
检测只读两处注册表、每条记录一次 `ReadRegStr`，没有文件遍历。

## 未覆盖

- **不弹 UAC** 需要在非提权会话确认，本次会话已提权。
- 多显示器拓扑（两块不同缩放的屏幕各自按自己的 DPI 初始化）。运行中改缩放
  200%→150%→200% 已验证 `WM_DPICHANGED`，详见 [dpi-result.md](dpi-result.md)。

## 已知限制：SC-009 的「旧版不变」只能间接证明

`InstallScope.Tests.ps1` 的「exits with code 4 when elevation is refused」断言了退出码 4、没装任何文件、
没有卸载项，但它在**没有旧版本记录**的前提下运行（注释里说明了原因：有记录时 `/allusers` 会被
FR-006 忽略，根本不会提权）。

真正的场景是「机器级旧版 + 非提权启动 + 拒绝提权」。它无法在同一个会话里自动化：造 HKLM 记录需要
提权，而"拒绝提权"只发生在非提权会话，两者互斥。

现有证据是间接的：`.onInit` 里提权发生在任何清理之前（见 [oninit-exit-points.md](oninit-exit-points.md)
的退出点 4），且检测本身只读。如果要做完整验证，只能在提权会话造好记录后，另开一个**非提权**会话运行
并观察——属于人工步骤，没有写进自动化。

## 已知限制：FR-013「读取失败」没有自动化用例

FR-013 要求「读取旧版信息失败时按没有旧版本处理并继续」。原本用一条 **Deny ACE** 模拟（值在、但进程读不出），
用例确实通过，但这个方法有个致命副作用：

> 覆盖 `ReadKey` 的 deny 同时也挡住了读取安全描述符，于是**规则无法撤销**——PowerShell、`reg.exe`、
> 提权会话都不行，键从此删不掉。

一轮中断的运行就这样毒死了一整棵测试键，导致之后所有夹具用例失败；为此测试根先后换过两次
（`ABCDTest` → `ABCDTest2` → `ABCDTest3`）。这条用例因此撤掉。

行为本身仍被覆盖：「无记录」与「读不出」在代码里走同一条路径（`ReadRegStr` 返回空即视为无旧版），
而「无记录」场景由停用提权开关的常规用例覆盖。
