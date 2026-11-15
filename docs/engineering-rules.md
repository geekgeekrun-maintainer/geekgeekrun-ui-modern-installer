# 工程约定

几条踩过坑才定下来的规则。改动涉及这些地方时，先读完再动手。

## 1. 启动进程一律走 CreateProcess，不要走 Shell

| 场景 | 用 | 不要用 |
|---|---|---|
| 测试（PowerShell） | `Start-ProcessDirect`（`tests/smoke/helpers/Smoke.psm1`，内部 `UseShellExecute = $false`） | `Start-Process` |
| 安装器（NSIS） | `Exec`、`System::Call` 调 `kernel32::CreateProcessW` | `ExecShell`、`shell32::ShellExecuteExW` |

**为什么**：shell 会把调用交给附着管理器（Attachment Manager）。只要文件带着
Zone.Identifier（网络来源标记），它就弹一个「你想运行此文件吗？」的模态框；这台机器上没人点，
进程就不会启动。表现不是报错，而是**挂起**——安装器一直等到 60 秒上限，或者测试跑满 120 秒超时，
看起来像是产品卡死。

这个坑踩过两次：

- 测试里用 `Start-Process -Wait` 启动安装包；
- 安装器清理旧版本时用 `ShellExecuteEx` 运行旧卸载器（`installer/include/Legacy.nsh`）。
  旧卸载器从仓库复制到 `%TEMP%` 时会把标记一起带过去，于是副本弹框，整个升级从 1 秒变成 88 秒。

补充两点：

- `Delete "$path:Zone.Identifier"` 能去掉标记，但它治标——**启动路径本身**也要绕开 shell。
- `ProcessStartInfo` 的 `EnvironmentVariables` 必须在 `UseShellExecute = $false` **之后**设置，
  否则覆盖会被静默丢弃。

## 2. 签名只用于自动化测试，生产打包不签

`scripts/build.ps1 -Sign` 用当前用户的自签证书（`CN=ABCD Demo Dev`）给安装包和卸载器签名，
唯一目的是让自动化运行不被「无法验证发布者」拦住。

**生产打包不要加 `-Sign` / `-SignThumbprint`**，产物保持未签名；需要发布签名时由发布流水线
用正式证书完成，不复用这里的开发自签证书。测试夹具（`tests/fixtures/legacy/build.ps1`）同样只在
本地测试时签名，且**先签名后 `Unblock-File`**——顺序反了标记会留下。

## 3. 跑测试只跑受影响的**用例**，不是"最近的那个文件"

先从 diff 推出改动落在哪条流程，再挑**最小的**测试范围——按文件挑仍然太粗：

| 改动 | 该跑 |
|---|---|
| 卸载流程（`un.DuiScope*`、`un.onInstSuccess`） | `Uninstall.Tests.ps1` 里的卸载用例，不是 `Agreement` / `InstallScope` |
| 旧版本检测或清理 | `LegacyUpgrade.Tests.ps1` |
| 范围解析、提权、锁定路径 | `InstallScope.Tests.ps1` |
| 首页布局与控件 | `UiFlow.Tests.ps1` |
| 协议页引擎 | `Agreement.Tests.ps1` |
| 插件导出函数 | `tests/contract/Contract.Tests.ps1` |

套件内的其它用例与该改动无关时，用名字过滤，而不是把整个文件跑一遍：

```powershell
Invoke-Pester tests/smoke/Uninstall.Tests.ps1 -FullNameFilter '*machine*'
Invoke-Pester tests/smoke/LegacyUpgrade.Tests.ps1 -FullNameFilter '*legacy range*'
```

**全套只用于产交付记录**，不是每次改动的默认动作。跑得越宽，越容易撞上与被测改动无关的
环境失败（提权下的 WebView2、残留注册项），那些噪音会盖住真正的回归。

**控制台程序必须隐藏窗口启动。** `taskkill.exe` 等控制台程序用 `installer/include/HiddenExec.nsh` 的
`DuiTaskkillHidden`（`CreateProcessW` + `CREATE_NO_WINDOW`），不要用 `Exec` 直接启动——`Exec` 会闪出控制台窗口。
`nsExec` 会在早期/静默路径额外解包插件，仍优先用 `CreateProcessW`。

**在受沙箱约束的会话里，把安装器复制到仓库外再跑。** 进程映像在沙箱目录内时写不了 `%TEMP%`，
NSIS 解包插件的步骤失败，整个安装以退出码 2 结束——看起来像代码回归。`Get-TestInstaller` 支持用
`$env:ABCD_INSTALLER_DIR` 指向仓库外的 `dist` 副本：

```powershell
$env:ABCD_INSTALLER_DIR = Join-Path $env:TEMP 'abcd-dist'
Invoke-Pester tests/smoke/LegacyUpgrade.Tests.ps1 -ExcludeTag Elevation
```

### 套件按权限分三组

公共（无标签）、`Elevation`（写 HKLM，如机器级安装/卸载）、`NonElevated`（提权下不成立，如
WebView2 断言）。`scripts/test.ps1` 会按当前令牌自动拼出"公共 + 一半"。直接 `Invoke-Pester` 整个
文件**不会**过滤标签——在提权会话里跑 `Agreement.Tests.ps1` 会看到三条必然失败的 WebView2 用例，
那不是回归。

### 串行，并且每个用例自立门户

各套件共用 HKCU 卸载项、快捷方式和 `%TEMP%` 路径，**必须串行**。每个用例开始前要清掉上一次留下的
安装（`New-TestTarget` / `Invoke-Silent` / `Start-Installer` 都这么做）：残留记录会被识别成
"又一个旧版本"，每清一个都要耗掉自己的 60 秒上限。

测试用的注册项只在 `HKCU\Software\ABCDTest3`（`$script:LegacyKeyRoot`）下，**永远不要**在这里加
Deny ACE：覆盖 `ReadKey` 的拒绝规则连安全描述符一起挡住，之后规则撤不掉、键也删不掉，整棵树报废。

## 4. 产品专属内容走产品分支，主分支只留通用逻辑

`master` 是可复用的安装器骨架：产品身份由 `-ProductConfig` 的 JSON 注入，`Legacy.nsh` 里"被替换的
旧 electron-builder 包"也从同一个 JSON 的 `legacy` 块取（`LEGACY_UNINST_KEY` / `LEGACY_EXE` /
`LEGACY_OLD_UNINSTALLER`），没有配置时全部为空。皮肤文案、协议正文这类只属于某个产品的内容放在
产品分支（当前是 `geekgeekrun`，`git diff master geekgeekrun` 只应有 `ui/skin/agreement/*.html`）。

- 通用改动提交到 `master`，再 `git cherry-pick`（或 merge）到产品分支。
- 产品分支相对 `master` 只多出产品文案；`master` 上永远不要提交产品协议或产品名，否则以后合并会把
  它们带回产品分支。
- 产品打包必须在产品分支上做；`packages/ui/scripts/build-nsis-installer.ps1` 会检查分支并拒绝其它分支。
- 不要为某个产品在 `master` 上加硬编码名字——加配置项。
