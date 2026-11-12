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
| PowerShell | 7.x；测试需要 Pester ≥ 5.5（`Install-Module Pester -Scope CurrentUser`） |

```powershell
git clone <repo> nsis-modern-ui-demo
cd nsis-modern-ui-demo
git submodule update --init --recursive
```

## 构建

```powershell
./scripts/build.ps1                          # dist/setup.exe（所有用户，需要管理员）
./scripts/build.ps1 -InstallMode user        # dist/setup-user.exe（当前用户，无需管理员）
./scripts/build.ps1 -Payload firefox         # 用 C:\Program Files\Mozilla Firefox 作为 payload 打包验证
./scripts/build.ps1 -InstallMode user -TestHooks -Slow   # 冒烟测试用的慢速安装包
```

一次构建依次完成：校验工具链 → 应用 `patches/duilib` → CMake 构建插件 / 演示程序 / 单元测试
→ 检查插件导入表（`verify-imports.ps1`：不得静态导入 Windows 10 1507 没有的 API）→ 运行单元测试
→ 校验位图倍率（`check-assets.ps1`）→ 生成 payload 脚本 → makensis → 校验 Per-Monitor v2 manifest
→ 与经典 MUI2 基线包对比体积（`dist/*-size-report.txt`，UI 增量预算 3 MB）。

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
WebView2 显示，没有 WebView2 Runtime 时自动改用系统自带的 IE 控件（测试开关 `DUI_AGREEMENT_ENGINE=ie`）。每一条款都勾选后，
“我已经阅读，并同意上方协议全部内容”才会继续安装；否则网页高亮未勾选的条款并提示剩余条数。网页与原生窗口的接口
（全局方法 `checkAgreement()`）见 [contracts/agreement-page.md](specs/004-agreement-dialog/contracts/agreement-page.md)。
安装成功后在 `~` 写入 `ABCD_INSTALLED_FLAG.txt`（内容 `1234`；卸载时随“保留所有配置”保留或删除）；文件内容包含 `1234` 时不再显示用户协议，点击“开始安装”后直接安装。
WebView2 Loader 静态链接进插件（SDK 版本固定在 `cmake/webview2.cmake`，构建时从本机 NuGet 缓存或 nuget.org 获取并校验）。

完成页默认勾选“查看Readme”“访问 example.com”，点击“立刻启动 / 完成安装”后用记事本打开 `readme.txt`（当前用户模式；
所有用户模式经 Explorer 用默认编辑器打开，避免以管理员身份运行）并用默认浏览器打开网站。

## 卸载界面

`uninstall.exe` 同样使用现代化界面（设计与验收见 [specs/002-modern-uninstaller-ui](specs/002-modern-uninstaller-ui/spec.md)）：
确认页（“暂不卸载”直接退出，不再二次确认）→ 带卸载调查问卷的进度页（卸载完成前“下一步”不可点；点击时把问卷以
HTTP POST 发到 `http://127.0.0.1/uninstall_survey`，不等待响应）→ 完成页（关闭后用默认浏览器打开
`http://example.com/uninstall-survey?os=<系统>&version=<版本>&product=<产品>`，各参数经 URL 编码；网址前缀可用
`/DUNINSTALL_DONE_URL=` 覆盖）。本机收问卷：`./scripts/survey-listener.ps1`。静默卸载（`/S`）不显示界面、保留用户配置。

## 生命周期钩子

在安装 / 卸载流程的 12 个时刻执行打包者配置的命令（主程序命令、系统程序、批处理），把安装信息（路径、用户选择等）交给命令，
并按命令留下的返回值、标准输出和结构化结果决定继续、提示、中止或回滚。配置在构建时确定：

```powershell
./scripts/build.ps1 -Hooks installer/hooks.nsh                     # dist/setup-withhooks.exe
./scripts/build.ps1 -InstallMode user -Hooks C:\pkg\my-hooks.nsh   # dist/setup-user-withhooks.exe（可用仓库外的路径）
```

未配置任何钩子时安装包与以前完全相同（不含 `HookRunner.dll`）。打包说明与示例见 [docs/hooks.md](docs/hooks.md)，
设计与验收见 [specs/003-lifecycle-hooks](specs/003-lifecycle-hooks/spec.md)。

## 测试

```powershell
./scripts/test.ps1                 # doctest 单元测试 + 插件契约测试 + 冒烟测试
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

## 换品牌

替换 `ui/skin/images` 中的图片（每张 6 个倍率：1x、@125、@150、@175、@200、@250，可先用
`scripts/gen-placeholders.ps1` 生成占位）、`ui/skin/agreement/<语言>.html`（协议条款）、`ui/skin/lang/*.xml` 文案，修改
`scripts/build.ps1` 中的 `PRODUCT_*` 定义后重新构建，无需改动 C++ 代码。详见
[skin-resources 契约](specs/001-modern-installer-ui/contracts/skin-resources.md)。

## 开发流程（Spec Kit）

`/speckit-constitution` → `/speckit-specify` → `/speckit-clarify` → `/speckit-plan` → `/speckit-tasks`
→ `/speckit-analyze` → `/speckit-implement`。
