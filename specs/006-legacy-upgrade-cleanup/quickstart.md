# Quickstart: 单包多范围安装与升级前旧版本清理

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md)

## 1. 构建

```powershell
./scripts/build.ps1                      # dist/setup.exe（现在是单包，默认用户级）
./scripts/build.ps1 -TestHooks           # dist/setup-hooks.exe（冒烟测试用）
./scripts/build.ps1 -Hooks installer/hooks/test-hooks.nsh
```

`-InstallMode` 已移除。想验证机器级路径，用命令行参数而不是重新构建（见 §3）。

**签名只用于测试**：加 `-Sign` 会用当前用户的自签证书给安装包和卸载器签名，目的只有一个——避免
Windows 在自动化运行中弹出「无法验证发布者」，那种弹框没人能点，测试会卡死。**生产打包不要加这个开关**，
产物保持未签名；需要发布签名时由发布流水线用正式证书完成。测试夹具
（`tests/fixtures/legacy/build.ps1`）同样只在本地测试时签名。

## 2. 全新安装（默认：当前用户，零 UAC）

```powershell
.\dist\setup.exe
```

预期：不弹 UAC；路径默认 `%LOCALAPPDATA%\Programs\abcd` 且可编辑；装完后文件在用户目录、
快捷方式只在当前用户、「应用和功能」里出现一条 `ABCD`。

## 3. 指定安装范围

```powershell
.\dist\setup.exe /allusers                 # 直接机器级（会先提权）
.\dist\setup.exe /currentuser              # 明确用户级（等同默认）
.\dist\setup.exe /choose-install-scope     # 欢迎页出现「所有用户 / 当前用户」单选，默认当前用户
$env:ABCD_SHOW_INSTALL_SCOPE_UI='1'; .\dist\setup.exe    # 同上
```

后两种会**先请求提权**——选择行出现之前就可能弹 UAC，因为用户可能在里面选「所有用户」。
从非提权命令行启动时，安装器以**退出码 4** 结束且不显示界面。

若机器上已有旧版本，这些参数**全部被忽略**，安装范围跟随旧版本；`dui-install.log` 里会有一行
`; scope param ignored (legacy upgrade)`。

## 4. 升级（旧版本自动清理）

在装有旧版本的机器上直接运行新包：

```powershell
.\dist\setup.exe
```

预期：

1. 欢迎页路径框只读，下方一行「将自动卸载已安装的旧版本，保留您的配置，安装位置保持不变。」
2. 点击「开始安装」→ 不出现协议页（升级跳过）。
3. 进度页出现「清理旧版本」阶段。
4. 结束后旧版本条目消失、配置仍在、默认浏览器**没有**被打开，新版在原位置。

静默：

```powershell
.\dist\setup.exe /S
```

清理失败也不会弹框、不会改变退出码——查 `$INSTDIR\dui-install.log` 里以 `; legacy` 开头的行。

## 5. 手工构造旧版本（不走自动化测试）

```powershell
$key = 'HKCU:\Software\ABCDTest3\Legacy\Uninstall'
New-Item -Path $key -Force | Out-Null
New-ItemProperty -Path $key -Name DisplayName      -Value 'Old ABCD' -Force | Out-Null
New-ItemProperty -Path $key -Name InstallLocation  -Value "$env:TEMP\old-abcd" -Force | Out-Null
New-ItemProperty -Path $key -Name UninstallString  -Value '"C:\path\to\fake-uninstaller.exe"' -Force | Out-Null
```

然后用 `ABCD_LEGACY_UNINST_KEY` 指向它（仅 `-TestHooks` 构建）：

```powershell
$env:ABCD_LEGACY_UNINST_KEY = 'Software\ABCDTest3\Legacy\Uninstall'
.\dist\setup-hooks.exe
```

`InstallLocation` 不存在也没关系：锁定路径校验会临时创建它、写完探测文件再删掉（空目录不残留）。
只有目录不可写、空间不足或落在盘符根时才会以**退出码 5** 结束。上面那条 `UninstallString` 指向
不存在的文件，清理会走「死键」分支：注册项被丢弃、什么也不执行——正好用来只看界面。

另外两个同类钩子：`ABCD_LEGACY_UNINST_KEY_HKLM`（机器级记录，需提权创建）、
`ABCD_LEGACY_UNINST_KEY_2`（同一 hive 的第二条记录，用来观察 `(1/2)`、`(2/2)` 阶段文字）。

## 6. 测试

用 **PowerShell 7**（`pwsh`）。`tests/smoke/helpers/Uia.psm1` 是 UTF-8 无 BOM，Windows PowerShell 5.1
会按 ANSI 解码、中文串吃掉引号，报「字符串缺少终止符」。

```powershell
./scripts/test.ps1 -Explain        # 这次会跑哪一组
./scripts/test.ps1                 # 跑本会话能跑的全部
```

**按权限分两组跑**，脚本自己判断：

| 分组 | 标记 | 说明 |
|---|---|---|
| 公共 | 无标签 | 两种会话都跑 |
| 需要提权 | `-Tag Elevation` | 3 条：机器级安装、FR-007 双记录、机器级卸载 |
| 不能提权 | `-Tag NonElevated` | 4 条：WebView2 协议页 ×3、Enter 启动安装 ×1（提权后引擎回落 IE） |

结果分开存：`dist/test-results/elevated/`、`dist/test-results/standard/`。
需要写 HKLM 的用例本身就带 `-Skip:(-not …IsInRole(Administrator))`，就算被选中也会在非提权下跳过。

**首次跑之前**建议执行一次 `./scripts/dev-trust.ps1 -SkipDefender`：它解除 `dist\` 与仓库脚本上的
「来自 Internet」标记。带标记的文件会被系统拦在「你想运行此文件吗」上，而自动化运行里没人回答，
表现是超时而不是报错。

**受限会话里跑测试**：如果本仓库处在一个文件沙箱（workspace-write）范围内，`dist\` 里的安装器起不来
（见 §7 最后一条）。把产物复制到工作区外，再指过去即可：

```powershell
$dst = 'C:\abcd-test-installers'
New-Item -ItemType Directory $dst -Force | Out-Null
Copy-Item dist\*.exe $dst -Force; Copy-Item dist\fixtures $dst -Recurse -Force
$env:ABCD_INSTALLER_DIR = $dst
Invoke-Pester tests/smoke/Agreement.Tests.ps1
```

**测试必须串行**：多个 Pester 文件并行跑会互相污染（共用 HKCU 卸载项、开始菜单快捷方式、`%TEMP%` 目标目录），
产生一堆假失败。

## 7. 常见问题

| 现象 | 原因 / 处理 |
|------|------------|
| 双击后一闪而过 | 需要机器级（命中机器级旧版或带了 `/allusers`），UAC 被拒 → 退出码 4 |
| 弹出「无法安装到原安装位置」后退出 | 旧版位置不可写 / 空间不足 / 是盘符根 → 退出码 5；路径被锁定，没有别的选择，先处理该目录再重跑 |
| 路径框灰了不能改 | 检测到旧版本，升级路径锁定；这是预期行为 |
| 旧版本还在「应用和功能」里 | 清理失败，见 `dui-install.log` 的 `; legacy` 行；本次安装仍算成功 |
| 升级后协议页又出现了 | 检查是否被识别为「无旧版本」——`; legacy` 行缺失说明检测没命中 |
| 带了 `/choose-install-scope` 却没有选择行，窗口也没出现 | 非提权运行：该开关会先请求提权，被拒即退出码 4。从提权终端启动，或接受 UAC |
| 双击没反应 / 进程立刻消失 | 同上，看退出码：4 = 提权被拒，5 = 锁定路径不可用，3 = 系统要求不满足 |
| 直接从仓库目录双击 `dist\setup.exe`（非提权）时报 **NSIS Error: Error writing temporary file** | 不是安装器的问题。这个仓库目录处在本会话的文件沙箱（workspace-write）范围内，从工作区内启动的进程写工作区外（`%TEMP%` 在 C:）会被拒绝，NSIS 解压插件失败后就报这个框。提权运行，或先把 exe 复制到工作区外（桌面 / 其它盘）再双击即可。已实测：同一个文件复制到 `E:\setup-test.exe`（工作区外）运行正常 |
