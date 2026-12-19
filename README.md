# NSIS Modern UI Demo

基于 **NSIS** + **Duilib** 的现代化界面 Windows 安装包示例。

- NSIS 负责全部安装逻辑（释放文件、注册表、快捷方式、启动产品、失败回滚、卸载）。
- 基于 Duilib（DuiLib_Ultimate）编写的 NSIS 插件 `DuiInstaller.dll` 只负责现代化界面：无边框圆角分层窗口、
  渐变按钮、轮播图、带扫光的进度条、窗口内对话框、多语言、读屏支持。
- HiDPI 为硬性要求：Per-Monitor v2 感知，100%–250% 缩放清晰显示，跨显示器拖动时即时重排。
- 产物为单个、无需额外运行库的 `setup.exe`，支持 `/S` 静默安装（静默时插件不会被加载）。

项目原则见 [.specify/memory/constitution.md](.specify/memory/constitution.md)；功能规格、方案与任务见
[specs/001-modern-installer-ui/](specs/001-modern-installer-ui/)；插件接口见 [docs/plugin-contract.md](docs/plugin-contract.md)。

## 环境要求（版本固定，`scripts/build.ps1` 会逐项校验）

| 工具 | 版本 |
|------|------|
| Windows | 10 1809+ / 11 |
| Visual Studio 2022 | 17.14，MSVC 工具集 14.44，Windows SDK 10.0.22621.0 |
| CMake | 3.31.x（VS 17.14 自带） |
| NSIS | 3.13 |
| PowerShell | 7.x；构建脚本也可在 Windows PowerShell 5.1 下运行（产品侧 wrapper 就是这么调的），测试需要 Pester ≥ 5.5（`Install-Module Pester -Scope CurrentUser`） |

```powershell
git clone <repo> nsis-modern-ui-demo
cd nsis-modern-ui-demo
git submodule update --init --recursive
```

## 构建

```powershell
./scripts/build.ps1                          # dist/setup.exe（所有用户，需要管理员）
./scripts/build.ps1 -TestHooks            # dist/setup-hooks.exe（单包；默认当前用户，无需管理员）
./scripts/build.ps1 -Payload firefox         # 用 C:\Program Files\Mozilla Firefox 作为 payload 打包验证
./scripts/build.ps1 -TestHooks -Slow      # 冒烟测试用的慢速安装包
./scripts/build.ps1 -TestHooks -Sign      # 仅测试用：自签名，避免自动化运行被系统弹框拦住
```

**关于签名**：`-Sign` / `-SignThumbprint` **只用于自动化测试**。未签名的 exe 可能被 Windows 弹出
「无法验证发布者」，而无头运行里没有人能点它，测试会一直等下去——签名只是为了消除这个弹框。
**生产打包不签名**，直接不带这两个开关构建即可；如需发布签名，应由发布流水线用正式证书离线完成，
不要复用这里的开发自签证书。

一次构建依次完成：校验工具链 → 应用 `patches/duilib` → CMake 构建插件 / 演示程序 / 单元测试
→ 检查插件导入表（`verify-imports.ps1`：不得静态导入 Windows 10 1507 没有的 API）→ 运行单元测试
→ 校验位图倍率（`check-assets.ps1`）→ 生成 payload 脚本 → makensis → 校验 Per-Monitor v2 manifest
→ 与经典 MUI2 基线包对比体积（`dist/*-size-report.txt`，UI 增量预算 3 MB）。

### 预编译发布包与产品 CI

在 `ggr` 分支上执行 `./scripts/release.ps1`：

1. 生成 `ggr-installer-<YYYYMMDDHHmmss>` 版本并写入 `installer-release.json`，提交到当前分支；
2. 创建并推送 `releasing/ggr-installer-<YYYYMMDDHHmmss>` 分支，触发
   `.github/workflows/release-prebuilt.yml`；
3. workflow 构建自包含的 `prebuilt/nsis-modern-ui-prebuilt.zip`，创建版本化 GitHub Release 和同名
   tag `ggr-installer-<YYYYMMDDHHmmss>`；
4. 删除旧 tag 后把标记 tag `ggr-installer-latest` 指向同一提交（仅作最新版本指针，不单独维护 Release）；
5. 发布完成后删除远端的 `releasing/ggr-installer-<YYYYMMDDHHmmss>` 分支（之前任一步失败则保留分支以便排查）。

包内包含预编译的 `DuiInstaller.dll` / `HookRunner.dll`、`prebuilt.json`（含 `installerVersion` 与
`installerCommit`）、打包脚本、`installer/` 与 `ui/skin/`。产品仓库 GeekGeekRun 的打包流程先通过
`ggr-installer-latest` 标签解析对应提交上的版本化 tag，再下载该 Release 的 zip；只需 NSIS 3.13 和
runner 上的 `mt.exe`，无需 checkout 本仓库或编译 C++。产品脚本通过 `-PrebuiltBundle <zip>` 调用，会
在临时目录解压后以预编译模式运行 `scripts/build.ps1`，将 `ggr-installer-*` 版本与安装器提交写入埋点，
并用产品协议页重新生成皮肤、注入 DLL 后执行 `makensis`。

## 安装前检查

安装界面出现之前（见 [specs/005-preflight-checks](specs/005-preflight-checks/spec.md)）：

- **安装包完整性**：`CRCCheck force`，NSIS 启动时校验整个安装包（耗时超过 1 秒时显示校验进度），损坏时弹出原生的
  “Installer integrity check has failed”并退出；`/NCRC` 不能跳过。
- **系统要求**：Windows 10 1507（10.0.10240）或更高版本、x86_64 处理器（或支持 x64 模拟的 ARM64，如 Windows 11 on ARM）、至少 1 GB 物理内存。不满足时用原生提示框列出全部不满足项
  （含检测值）并以退出码 3 退出，安装界面插件不会加载；静默安装不弹框、只返回退出码 3。测试构建可用 `ABCD_FAKE_WINVER`、
  `ABCD_FAKE_CPU`、`ABCD_FAKE_RAM_MB` 伪造检测值。

## 用户协议

首页没有“同意协议”复选框。点击“开始安装”并通过路径检查后，弹出独立的“用户协议”窗口（设计与验收见
[specs/004-agreement-dialog](specs/004-agreement-dialog/spec.md)）：正文是打包在皮肤里的网页（`ui/skin/agreement/`），优先用
WebView2 显示，没有 WebView2 Runtime 时自动改用系统自带的 IE 控件（测试开关 `DUI_AGREEMENT_ENGINE=ie`）。
**进程是提权的时候直接用 IE**：WebView2 不支持在提权进程里运行，会弹出「无法读取和写入其数据目录」的
模态框，而机器级安装必然提权（见 `AgreementWindow::StartEngine`）。每一条款都勾选后，
“我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)”才会继续安装；否则网页高亮未勾选的条款并提示剩余条数。
点击“我不同意上方协议(D)”、关闭或按 Esc 会先弹出“退出安装”确认（否返回首页，是退出安装）。网页与原生窗口的接口
（全局方法 `checkAgreement()`）见 [contracts/agreement-page.md](specs/004-agreement-dialog/contracts/agreement-page.md)。
安装成功后在 `~` 写入 `ABCD_INSTALLED_FLAG.txt`（内容 `1234`；卸载时随“保留所有程序配置和用户记录”保留或删除）。
是否显示用户协议取决于应用的首次运行标志 `~/.geekgeekrun/storage/ui-first-launch-notice-flag`：
标志存在时（应用已完成首次运行流程，或本安装器在同意后写入）不再显示；标志缺失时，全新安装和升级都显示。
安装状态与该标记文件都不再参与该判断。
安装/升级写入每个文件前会检查目标是否可写：只读或可改名的锁文件先移到安装目录旁唯一的
`.ggr-install-<tick>`，原路径空出后再写入；改名失败则把占用者写进 `~/.geekgeekrun/log/install-lock.log`
并进入“重试 / 退出安装”。只对墓碑路径安排重启删除。
WebView2 Loader 静态链接进插件（SDK 版本固定在 `cmake/webview2.cmake`，构建时从本机 NuGet 缓存或 nuget.org 获取并校验）。

完成页默认勾选“访问 example.com”，点击“立刻启动 / 完成安装”后用默认浏览器打开网站（经 Explorer，以用户的普通权限打开，避免以管理员身份运行）；
点击右上角关闭按钮则直接退出，即使该选项仍勾选也不会打开任何内容。

## 卸载界面

`uninstall.exe` 同样使用现代化界面（见 [specs/002-modern-uninstaller-ui](specs/002-modern-uninstaller-ui/spec.md) 与
[specs/008-uninstaller-retention-feedback](specs/008-uninstaller-retention-feedback/spec.md)）：

确认页（“暂不卸载”直接退出；取消勾选“保留所有程序配置和用户记录”会先弹出窗口内确认对话框，默认按钮是“取消”）→
卸载前先运行产品配置的预卸载命令（geekgeekrun 为 `geekgeekrun --uninstall`：命令自己优雅停止所有进程、等待 5 秒并
`taskkill /F /IM`；安装器限时等待，失败/超时自己兜底 taskkill）→ 占位过程页（“期待再见!” + 进度条 + 状态文字，没有调查
表单和“下一步”）→ 进度 100% 后自动进入完成页（“我期望反馈卸载原因”默认勾选；勾选时关闭后用默认浏览器打开产品配置的
反馈网址，正文预填版本号(构建号)、提交、操作系统信息的 footer）。

旧的 `http://127.0.0.1/uninstall_survey` 问卷已移除。静默卸载（`/S`）不显示界面、执行同样的预卸载、保留用户配置、不打开网页。
卸载完成后会递归清理并删除安装目录（包括自动更新新增、不在 `dui-install.log` 里的文件），再次安装到同一路径不会再问“是否覆盖”；
停止运行中的产品时使用隐藏的 `CreateProcessW` 启动 `taskkill`，不会闪出控制台窗口。

## 生命周期钩子

在安装 / 卸载流程的 12 个时刻执行打包者配置的命令（主程序命令、系统程序、批处理），把安装信息（路径、用户选择等）交给命令，
并按命令留下的返回值、标准输出和结构化结果决定继续、提示、中止或回滚。配置在构建时确定：

```powershell
./scripts/build.ps1 -Hooks installer/hooks.nsh                     # dist/setup-withhooks.exe
./scripts/build.ps1 -Hooks C:\pkg\my-hooks.nsh   # dist/setup-withhooks.exe（可用仓库外的路径）
```

未配置任何钩子时安装包与以前完全相同（不含 `HookRunner.dll`）。打包说明与示例见 [docs/hooks.md](docs/hooks.md)，
设计与验收见 [specs/003-lifecycle-hooks](specs/003-lifecycle-hooks/spec.md)。

## 测试

**测试按终端权限自动分两组跑**（详见 `scripts/test.ps1 -Explain`）：

| 分组 | 标记 | 何时跑 |
|---|---|---|
| 公共 | 无标签 | 总会跑 |
| 需要提权 | `-Tag Elevation` | **提权**终端：写 HKLM、机器级安装/卸载 |
| 不能提权 | `-Tag NonElevated` | **非提权**终端：提权后 WebView2 回落 IE，相关断言不成立 |

结果按模式分开存放：`dist/test-results/elevated/` 与 `dist/test-results/standard/`（每次一份带时间戳的
XML，外加一行 `summary.txt`）。两边的用例合起来才是全集。

```powershell
./scripts/test.ps1                 # 跑本会话能跑的全部（自动判断提权与否）
./scripts/test.ps1 -Explain        # 只打印这次会跑哪一组
./scripts/test.ps1 -Skip smoke     # 只跑单元 + 契约
./scripts/dpi-screens.ps1          # 100–250% 截图矩阵 -> dist/screens/index.html
./scripts/perf-check.ps1           # 250% 下的帧间隔与 CPU（SC-004）
```

冒烟测试通过 UI Automation 操作真实窗口（插件提供 MSAA / UIA 无障碍树），使用当前用户模式安装到临时目录，
结束后自动卸载清理。干净环境运行：双击 `tests/smoke/sandbox.wsb`（Windows Sandbox）。

调试开关（环境变量）：`DUI_LOG=<file>` 输出日志与控件树；`DUI_FORCE_SCALE=150` 强制缩放；
`DUI_MOTION=on|off` 覆盖系统“动画效果”设置；`DUI_AUTOMATION=1` 关闭淡入淡出。

## 目录结构

```text
installer/        NSIS 脚本：installer.nsi、include/（DuiInstaller.nsh / DuiUninstaller.nsh / DuiHooks.nsh 宏、Validate.nsh）、
                  lang/、manifest/、tools/、hooks.nsh（钩子配置模板）、hooks/（示例与测试用钩子配置）
hookrunner/       HookRunner.dll：无 UI 的钩子命令运行器（只在配置了钩子时打包）
ui/               DuiInstaller.dll：src/plugin（NSIS 边界）、src/app（窗口与页面）、src/controls（自绘控件）、
                  src/core（纯逻辑，可单测）、src/dpi、src/a11y；skin/（XML、语言包、协议网页 agreement/、图片）
demo-app/         演示 payload abcd.exe
third_party/      duilib（submodule）、doctest（submodule）、nsis-pluginapi（NSIS 3.13 插件 API 源码）
patches/duilib/   对 Duilib 的补丁（阴影随 DPI 缩放 / 圆角、CEditUI 多行）
scripts/          build / test / check-assets / gen-placeholders / dpi-screens / perf-check / size-report …
tests/            unit（doctest）、contract（插件契约）、smoke（端到端）、perf（分层窗口性能探针）
docs/             plugin-contract.md、hooks.md（钩子打包说明）、hookrunner-contract.md
```

## NSIS 脚本一览

入口只有一个：`installer/installer.nsi`（安装程序与卸载程序都由它生成）。其余 `.nsh` 都是被它 `!include` 的头文件，按职责分为四类。

### 1. 安装 / 卸载流程（`installer/include/`）

| 文件 | 用途 | 主要内容 |
|------|------|----------|
| `DuiInstaller.nsh` | 安装区段与插件之间的封装层 | `${DuiStage}`（进度页阶段文字）、`${DuiLogDir}` / `${DuiFile}`（释放文件并写入 `dui-install.log`，供回滚和卸载使用；写入失败时在新界面里询问“重试 / 退出”）。**区段代码不直接调用 `DuiInstaller::*`**，只通过这些宏；宏在静默模式下跳过插件，保证 `/S` 安装时根本不释放、不加载插件 |
| `DuiUninstaller.nsh` | 卸载区段的同类封装 | `${DuiUnStage}`、`${DuiUnProgress}`（卸载进度不经过 NSIS 进度条，由脚本直接告诉插件百分比） |
| `Validate.nsh` | 安装路径检查 | `DuiValidate`：插件在用户点“开始安装”时通过回调 `validate` 调用；检查磁盘是否存在、剩余空间、是否可写、目录是否非空，结果写进 `$R9` / `$R8`，不在磁盘上留下任何东西 |
| `Preflight.nsh` | 安装前的系统要求检查 | `DuiPreflight`：Windows 10 1507+、x86_64（或支持 x64 模拟的 ARM64）、≥ 1 GB 内存；不满足时弹原生提示框并以退出码 3 退出，插件不会被加载。测试构建可用 `ABCD_FAKE_*` 伪造检测值 |
| `HiddenExec.nsh` | 隐藏控制台窗口执行 | `DuiTaskkillHidden`：用 `CreateProcessW` + `CREATE_NO_WINDOW` 运行 `taskkill`，安装/卸载停止产品时不闪控制台窗口 |
| `DuiHooks.nsh` | 生命周期钩子引擎 | `${DuiHook} <钩子点>`：写上下文文件 → 调用 `HookRunner::Run` 启动命令 → 读取返回值与结果文件 → 按配置继续 / 记录 / 询问 / 中止（必要时回滚）→ 写钩子日志、保存给卸载程序用的安装记录。未配置的钩子点在编译期就不生成任何代码 |

### 2. 钩子配置（构建时用 `build.ps1 -Hooks <文件>` 选择其一，见 [docs/hooks.md](docs/hooks.md)）

| 文件 | 用途 |
|------|------|
| `installer/hooks.nsh` | 配置模板：列出 12 个钩子点和每个钩子点可用的 `HOOK_<name>_*` 定义，默认全部关闭 |
| `installer/hooks/examples/main-exe.nsh` | 示例 1：调用产品自己的命令行（`abcd.exe --hook <上下文> <结果>`） |
| `installer/hooks/examples/system-exe.nsh` | 示例 2：调用系统自带程序（`reg.exe` 写入 / 删除注册表值） |
| `installer/hooks/examples/batch.nsh` | 示例 3：随安装包携带的批处理文件（`HOOK_FILES_DIR`），并演示自定义阶段文字 |
| `installer/hooks/test-hooks.nsh` | 冒烟测试专用：12 个钩子点全部运行 `tests/hooks/record-hook.ps1` 记录上下文 |

### 3. 文案（`installer/lang/`）

| 文件 | 用途 |
|------|------|
| `English.nsh` / `SimpChinese.nsh` | NSIS 侧的 `LangString`：进度阶段（`stage.*` / `un.stage.*`）、错误提示（`err.*`）、钩子阶段与错误（`hook.*`）、系统要求提示（`preflight.*`）。界面上的文字（按钮、页面）不在这里，而在插件皮肤 `ui/skin/lang/*.xml` 中 |

### 4. 测试与实验

| 文件 | 用途 |
|------|------|
| `tests/contract/common.nsh` | 契约测试脚本（`tests/contract/*.nsi`）的公共部分：用最小的 `.nsi` 直接调用插件导出函数并把结果写到文件 |
| `installer/spike/*.nsi` | 早期技术验证（DPI 感知、文件写入错误），不参与构建 |

`installer.nsi` 自身负责：编译期参数（产品名、安装模式、`TEST_HOOKS` 等）、页面顺序（`Page custom WelcomeCreate` → `Page instfiles` → `Page custom FinishCreate`，卸载为确认 / 进度 / 完成三页）、`.onInit` / `.onGUIInit`、安装与卸载区段、回滚（`.onInstFailed`）、已安装标记文件、完成页后打开网站、卸载后打开问卷网址。

## NSIS 与 DuiLib 如何通讯

DuiLib 界面打包在一个 **NSIS 插件 `DuiInstaller.dll`** 里（DuiLib 静态链接，皮肤 zip 嵌在 DLL 资源中）。NSIS 和它之间只有三种通道，全部定义在 [docs/plugin-contract.md](docs/plugin-contract.md)：

1. **脚本调用插件导出函数**（`DuiInstaller::ShowWelcome` 等）：参数用 NSIS 栈传入（插件从左到右 `Pop`），结果 `Push` 回栈上，脚本再 `Pop`。插件里的 `NsisBridge` 封装了 `pluginapi`（栈、`$INSTDIR` / `$R0..$R9` 等变量的读写）。
2. **插件回调脚本函数**：脚本用 `GetFunctionAddress` + `DuiInstaller::RegisterCallback <名字> <地址>` 登记函数，插件在需要 NSIS 做决定时用 `extra->ExecuteCodeSegment` 同步执行它，输入输出通过 NSIS 变量传递。现有回调：`validate`（路径检查）、`agreement`（是否跳过用户协议）、`finish_shown` / `un_done_shown`（页面已显示，供钩子点 5 / 11 使用）。
3. **进度**：安装时插件子类化 NSIS 自己的 instfiles 页进度条（控件 ID 1004），截获 `PBM_SETPOS` / `PBM_SETRANGE32` 转成自绘进度条；卸载时脚本用 `DuiInstaller::SetProgress` 直接给百分比。阶段文字由 `DuiInstaller::SetStage` 传入。

导出函数一览：`GetVersion`、`Init` / `InitUninstaller`、`RegisterCallback`、`ShowWelcome`、`AttachProgress`、`SetStage`、`AskRetry`、`ShowFinish`、`ShowError`、`ShowUninstallConfirm`、`AttachUninstallProgress`、`SetProgress`、`ShowUninstallDone`、`SetBusy`、`HookDialog`、`Close`。

### 一次安装的完整调用顺序

```mermaid
sequenceDiagram
    participant N as NSIS 脚本（installer.nsi）
    participant P as DuiInstaller.dll（DuiLib 窗口）
    Note over N: 启动：CRC 校验 → .onInit（语言、静默时的系统检查）
    N->>N: .onGUIInit：DuiPreflight（系统要求，不满足即退出）
    N->>P: Init lang 产品名 目录名 → ok
    N->>P: RegisterCallback validate / agreement / finish_shown
    N->>P: ShowWelcome（Page custom 的 create 函数，模态等待）
    P->>N: 回调 validate（$INSTDIR → $R9）
    P->>N: 回调 agreement（→ $R9 = skip / show），需要时显示协议窗口
    P-->>N: Push 快捷方式标志、next | cancel
    N->>P: AttachProgress（instfiles 页 show 函数：接管进度条）
    Note over N: Install 区段在 NSIS 工作线程中运行
    N->>P: SetStage "解压文件"（工作线程 → 投递到 UI 线程）
    N->>P: AskRetry（写入失败时；阻塞工作线程直到用户选择）
    N->>P: ShowFinish（模态等待）
    P->>N: 回调 finish_shown（钩子点 5）
    P-->>N: Push website、readme、launch | finish
    N->>P: Close
```

### 线程与窗口

- **两个线程**：页面的 create / show 函数和回调运行在 NSIS 的 **UI 线程**；安装区段（`Section`）运行在 NSIS 的 **工作线程**。DuiLib 窗口属于 UI 线程。工作线程里调用的 `SetStage` / `AskRetry` / `SetBusy` / `HookDialog` 由 `UiThreadDispatcher`（一个隐藏的消息窗口）转发到 UI 线程：只更新界面的用 `Post`（不等待），需要用户回答的用 `Send`（工作线程等待，UI 线程照常处理消息，窗口不会“未响应”）。
- **模态等待**：`ShowWelcome` / `ShowFinish` 等函数在插件内部运行自己的消息循环，直到用户做出选择才返回，NSIS 的页面逻辑因此可以写成“调用 → 取结果”的顺序代码。
- **NSIS 原生窗口**：NSIS 仍然创建它自己的主窗口与 instfiles 页（进度、安装逻辑依赖它们），`NsisWindowHider` 把它移到屏幕外、全透明、去掉任务栏按钮并禁用；用户看到的只有 DuiLib 窗口。
- **键盘**：插件在 UI 线程装了 `WH_GETMESSAGE` 钩子，让 DuiLib 的 Tab / 快捷键 / 默认按钮处理在 NSIS 自己的消息循环里也能生效。
- **插件常驻**：插件通过 `RegisterPluginCallback` 保持加载，直到 NSIS 卸载插件时收到 `NSPIM_UNLOAD` 做清理；`Close` 关闭窗口并等待后台工作（问卷请求、WebView2 浏览器进程）结束，之后 NSIS 删除 `$PLUGINSDIR`。

### 设计原则（宪章原则 I / II）

- **决策全部在 NSIS**：释放文件、注册表、快捷方式、回滚、钩子、是否跳过协议、系统要求……都在脚本里；插件只负责呈现界面和收集用户的选择，不写安装相关的文件或注册表。
- **静默安装不加载插件**：所有 `DuiInstaller::*` 调用都包在 `${IfNot} ${Silent}` 或上面的宏里，`/S` 时插件既不会被释放也不会被加载，安装结果与界面安装的默认选项一致。
- **契约有版本**：`GetVersion` 返回契约版本（当前 2.1.0）；删除或改变已有函数为 MAJOR，新增函数 / 回调为 MINOR，契约测试（`tests/contract`）用最小 `.nsi` 驱动每个导出函数。

## 换品牌

替换 `ui/skin/images` 中的图片（每张 6 个倍率：1x、@125、@150、@175、@200、@250，可先用
`scripts/gen-placeholders.ps1` 生成占位）、`ui/skin/agreement/<语言>.html`（协议条款）、`ui/skin/lang/*.xml` 文案，修改
`scripts/build.ps1` 中的 `PRODUCT_*` 定义后重新构建，无需改动 C++ 代码。详见
[skin-resources 契约](specs/001-modern-installer-ui/contracts/skin-resources.md)。

## 开发流程（Spec Kit）

`/speckit-constitution` → `/speckit-specify` → `/speckit-clarify` → `/speckit-plan` → `/speckit-tasks`
→ `/speckit-analyze` → `/speckit-implement`。
