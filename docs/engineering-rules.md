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

## 5. 先装好页面（`Enter` / `Attach`），再 `Reveal()` 窗口

`App::ShowWelcome` / `ShowFinish` / `ShowUninstallConfirm` / `AttachProgress` /
`AttachUninstallProgress` 里，页面的 `Enter()`（或 `Attach()`）必须在 `window_->Reveal()` **之前**。

**为什么**：窗口一 `ShowWindow`，控件对 UIA / 鼠标就是可见可点的，但页面的 `notify` / `close`
处理器要到 `Enter()` 里才装好。`Reveal()` 自己会泵消息——开动画时是 180 ms 淡入，开 `DUI_LOG`
时还有一段 `RunFor(50)`——这段时间里到达的点击（包括无障碍层 `Defer` 过来的默认动作）找不到处理器，
被静默丢弃：表现是「窗口出现了，但点关闭 / 点按钮没反应」，而不是报错。以前的顺序（先 Reveal 再
Enter）下，契约测试里 `ShowFinish` 之后点关闭有 4/5 会卡到 30 秒超时，卸载确认页 0 ms 内点
「暂不卸载」3/3 无效；改成先 Enter 后两者全过。

**怎么改**：新加页面或调整 `Show*` / `Attach*` 时，保持「装处理器 → 设默认值 → `ShowPage` →
`Reveal` → `BringToFront`」的顺序。测试侧不要用「点一下、睡一会儿、再点一下」来绕——那会把同样的
竞态带回产品里。`Wait-WelcomeReady` 这类等待仍然保留：它们等的是页面内容就绪，与竞态无关。

**换过来的代价：第一帧得由 `Reveal()` 自己点名要。** 页面在窗口还隐藏时就 `Enter` 了，`ShowPage` 的
失效发生在控件还没有布局矩形的时候（`CControlUI::Invalidate` 在矩形为空时什么都不标脏），
`ShowWindow` + `UpdateWindow` 不会因此补一次绘制。少了 `Reveal()` 里那句 `m_pm.Invalidate()`，
窗口会一直**不布局、不给焦点**，直到用户第一次动鼠标或按键：

- 键盘用例里第一个 Tab 只是把默认焦点落下来，`安装路径 → 浏览 → 快捷方式 → 开始安装` 少走一格；
- 鼠标用例拿到的 UIA 矩形是空的，`Hover` 于是把指针挪到无效坐标，读到的光标是 `ARROW` 而不是 `HAND`。

两种表现都像"偶发的 UI 测试不稳"，其实是同一个根因。`Reveal()` 里「`m_pm.Invalidate()` → 循环
`UpdateWindow`」这段不能删。

## 6. `AGREEMENT_PAGE` 会被 CMake 缓存记住：做完产品页的包，测试包要重新配置

`scripts/build.ps1 -AgreementPage <产品>/dist/page.html` 会把 `AGREEMENT_PAGE` 写进 `build/win32-release`
的 CMake 缓存，**之后不带这个开关的构建仍然会打进产品协议页**——除非再跑一次 `scripts/build.ps1`
（它每次都显式传 `-DAGREEMENT_PAGE=`，见脚本里那句注释）。

**为什么危险**：产品协议页是 Element UI 的十来个 `.el-checkbox`，`label.clause` 的 demo 页结构完全不同。
测试里的 `Agreement.Tests`（7 个条款、`.clause` 高亮）以及 `Set-AgreementClauses` 都是按 demo 页写的，
打到产品页的包上就表现为：点完条款、按「同意」，产品日志是 `agreement: check -> 0`，窗口不关，
10 秒后测试报 `Timed out ... waiting for agreement closed`。契约测试更隐蔽——它们直接用
`build\win32-release\ui\Release\DuiInstaller.dll` 编译临时安装包，所以只重建一次产品页的包，就能让
之后所有契约用例的协议页都换成产品页，看起来像"提权下才失败"。

**怎么避免**：做产品页的包（`setup-product-test.exe`，`ProductAgreement.Tests` 用）之后，立刻重跑一次
不带 `-AgreementPage` 的 `scripts/build.ps1` 恢复缓存；`scripts/build.ps1 -InstallerOnly` 不会碰缓存，
可以放心用来出其余测试包。测试侧现在会先检查条款框是不是在 `label.clause` 里
（`Test-IeClauseBox`），不是就直接报「The agreement page is not the demo page」并指出这一条，而不是
等 20 秒超时。

## 7. 构建缓存跟着访问路径换位，不要手工改名

同一份 checkout 在两台机器上是两个绝对路径（工作站 `D:\repos\nsis-modern-ui-demo`，devbox 经 SMB
映射是 `Y:\nsis-modern-ui-demo`）。CMake 把 configure 时的源码目录写进 `build\win32-release\CMakeCache.txt`，
换一条路径再构建就报 "CMakeCache.txt directory ... is different"（2026-11-28 打产品包时撞到，当时是手工
把缓存目录改名绕过去的）。

`scripts/build.ps1` 现在在 configure 之前自动处理（`scripts/lib/BuildEnv.ps1` 的 `Resolve-BuildDirForPath`）：

- 缓存记录的路径与当前路径不一致 → 整个目录改名为 `build\win32-release@<hash8(记录路径)>`；
- 当前路径对应的 `@<hash8(当前路径)>` 存在 → 换回 `build\win32-release`，复用热缓存。

**不要手工改名**：手工名字（`win32-release.workstation-bak-*` 之类）不会被识别，宁可让它重建一次。
`build\win32-release` 必须始终是规范位置——`scripts/test.ps1` 的陈旧判定、契约测试和第 6 条都按这个
路径找 `DuiInstaller.dll`。

`@<hash8>` 目录按访问路径各留一份；确认不再使用后可整目录删除，下一次 configure 会重新生成。
