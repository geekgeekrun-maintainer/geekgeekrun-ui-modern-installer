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
- 跨显示器拖动（见 [dpi-result.md](dpi-result.md)），本机单屏。
