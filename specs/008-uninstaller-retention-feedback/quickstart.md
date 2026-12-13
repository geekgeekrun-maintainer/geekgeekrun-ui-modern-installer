# Quickstart: 卸载程序的保留配置确认与卸载后反馈

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

## 构建

```powershell
# 交互测试用（推荐：签名避免自动化被“未知发布者”弹框挡住）
./scripts/build.ps1 -TestHooks -Sign

# 慢速构建：卸载过程页停留更久，便于 UI 自动化
./scripts/build.ps1 -TestHooks -Slow -Sign

# 产品配置构建（geekgeekrun 的打包脚本会传入同样的键）
./scripts/build.ps1 -ProductConfig C:\pkg\geekgeekrun-installer.json -TestHooks -Sign
```

产品配置至少包含：

```json
{
  "version": "0.17.4",
  "buildVersion": 41,
  "buildHash": "9d3408d1f3fd5bba0e44736233408e2be2e48536",
  "uninstallDoneUrl": "https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey",
  "preUninstallArgs": "--uninstall",
  "preUninstallTimeoutMs": 60000,
  "dataDirs": ["$PROFILE\\.geekgeekrun"]
}
```

产品打包脚本从 `packages/ui/src/common/build-info.json` 读取 `version` / `buildVersion` / `buildHash`，原样写入上面三个键。

## 手动走查

1. 安装演示包（静默即可）：`setup-hooks.exe /S /D=%TEMP%\abcd-walk`。
2. 在 `%LOCALAPPDATA%\ABCD` 放一个 `settings.ini`；在产品配置构建中改为在 `~/.geekgeekrun` 放文件。
3. 启动产品，再运行 `uninstall.exe`：
   - 确认页：复选框显示“保留所有程序配置和用户记录”（产品分支显示“求职记录”），默认勾选。
   - 点击复选框：出现确认对话框，两段正文，右下角为“确认 / 取消”，“取消”是渐变主按钮且有焦点。
   - 依次验证：取消按钮、Esc、对话框关闭按钮都保持勾选；按“确认”后复选框变为未勾选；再次点击直接恢复勾选。
4. 点击“开始卸载”：
   - 过程页显示“期待再见!”占位插图、进度条与“正在停止程序(0%)”；**没有调查表单，也没有“下一步”**。
   - 产品配置构建会先运行 `geekgeekrun.exe --uninstall`；该命令自己停进程、等 5 秒并 taskkill，安装器等它退出后开始删除。
   - 等待期间窗口应可拖动、可最小化；命令挂起时安装器在超时后兜底 taskkill。
5. 保持勾选卸载：数据目录与 `%USERPROFILE%\<产品名>_INSTALLED_FLAG.txt` 保留。
6. 重复安装并确认清除：数据目录与标记被删除。
7. 进度到 100% 后**自动**进入完成页，不需要点击“下一步”。
8. 完成页：
   - 默认勾选“我期望反馈卸载原因”；点击“关闭”后 URL 文件（测试构建）或浏览器出现。
   - 网址形如：
     ```text
     http://example.com/uninstall-survey?os=Windows%2011%20%2810.0.26100%2C%20x64%29&version=1.0.0&product=ABCD&title=...&body=...
     ```
   - 取消勾选后点击“关闭”：进程退出，不生成 URL 文件，不打开浏览器。
   - 解码后的正文只有引言与 footer，不含任何调查答案或联系方式：
     ```text
     > 版本号：0.17.4(41)
     > 提交：9d3408
     > 操作系统信息: `Windows_NT` / `10.0.26100` / `x64`
     ```
     前两行末尾应有两个空格（Markdown 换行），三个系统值应带反引号。
9. 用 `scripts/survey-listener.ps1` 监听 `127.0.0.1:80`，再卸载一次：监听器不应收到任何请求。
10. 静默卸载：`uninstall.exe /S` 不显示界面、执行同样的预卸载、保留数据、不打开网页。

## 自动化测试（只跑受影响用例，串行）

```powershell
# 卸载确认、预卸载、占位过程页、自动完成、数据保留/删除、反馈 URL
Invoke-Pester tests/smoke/Uninstall.Tests.ps1 -FullNameFilter '*Confirm*'
Invoke-Pester tests/smoke/Uninstall.Tests.ps1 -FullNameFilter '*Uninstall flow*'
Invoke-Pester tests/smoke/Uninstall.Tests.ps1 -FullNameFilter '*Silent*'

# 插件契约 3.0.0 与三个新导出（含 WaitMs）
Invoke-Pester tests/contract/Contract.Tests.ps1

# 产品配置生成（预卸载 / dataDirs / URL / PRODUCT_BUILD / PRODUCT_COMMIT）
Invoke-Pester tests/contract/ProductConfig.Tests.ps1

# 预卸载命令：产品忽略优雅退出，超时后兜底 taskkill 并继续（自己构建产品配置安装包）
Invoke-Pester tests/smoke/PreUninstall.Tests.ps1

# 移动后的运行中对话框与钩子点
Invoke-Pester tests/smoke/RunningApp.Tests.ps1 -FullNameFilter '*uninstall*'
Invoke-Pester tests/smoke/Hooks.Tests.ps1 -FullNameFilter '*uninstall*'
```

- 各套件共用 HKCU 卸载项与 `%TEMP%` 路径，**必须串行**。
- 机器级用例带 `Elevation` 标签，需在提权终端运行；其他用例在提权下跑 WebView2 相关断言会失败，不是回归。
- 在受沙箱约束的会话里，先把 `dist\` 复制到仓库外，并设置 `$env:ABCD_INSTALLER_DIR`（见 `docs/engineering-rules.md`）。

## DPI 截图

```powershell
./scripts/dpi-screens.ps1
```

需要额外确认三处：
- 确认页对话框在 100% / 150% / 200% 下正文两段之间有空白行，按钮未被裁切；
- 占位过程页的“期待再见!”与回收图标在 100% / 150% / 200% 下不遮挡进度条；
- 完成页复选框在深色背景上清晰可读，200% 下不换行裁切。

## 产品分支发布清单（`geekgeekrun`）

- cherry-pick 本 feature 到 `geekgeekrun` 后，在 `ui/skin/lang/2052.xml` / `1033.xml` 覆盖
  `un.keep` 与 `un.clear.body1`，把“用户记录”换成“求职记录”。
- 产品配置必须包含：`dataDirs: ["$PROFILE\\.geekgeekrun"]`、`uninstallDoneUrl`（GitHub 讨论页）、
  `preUninstallArgs: "--uninstall"`、`preUninstallTimeoutMs: 60000`。
- 产品打包脚本从 `packages/ui/src/common/build-info.json` 读取 `version` / `buildVersion` / `buildHash`，
  写入产品配置；否则 footer 会省略构建号或提交行。
- 发布构建不要加 `-Sign`（开发自签证书只用于自动化测试）。

## 排查

| 现象 | 检查 |
|------|------|
| 过程页还显示调查表单/“下一步” | `un_progress.xml` 是否仍引用 `un.survey.*` / `btn_next`；`UninstallPages.cpp` 是否还有旧控件 |
| 进度 100% 后停在过程页 | `ShowUninstallDone` 是否在 `Complete()` 后直接进入完成页；`AdvanceTimer` 是否按到 NSIS Next |
| 卸载结束后仍收到问卷 POST | `SurveyClient` / `core::Survey` 是否已删除；`App::Shutdown` 是否还在等待问卷 |
| 预卸载没有执行 | 产品配置是否包含 `preUninstallArgs`；`PRODUCT_PRE_UNINSTALL_ARGS` 是否生成 |
| 预卸载等待时窗口卡死 | 交互路径是否用了 `WaitMs` 而不是 `Sleep` |
| 产品命令挂起导致卸载卡住 | 是否按 `preUninstallTimeoutMs` 超时；超时后是否执行兜底 taskkill |
| taskkill 后对话框仍出现 | 这是兜底；检查 taskkill 是否失败或产品被重新启动 |
| 点击复选框没有弹窗 | `ConfirmPage` 是否只处理了 `CLICK`；必须处理 `SELECTCHANGED` |
| 按“确认”后勾选框又弹回 | 重入保护标志没有包住 `Selected(false, true)` |
| 完成页关闭后没有网址 | `UNINSTALL_FEEDBACK` 是否为 `1`；`GetUninstallFeedback` 是否在 `Close` 之前调用 |
| 网址分类丢失 | `UNINSTALL_DONE_SEP` 是否因网址含 `?` 而生成为 `&` |
| 中文预填乱码 | 是否仍走 `un.UrlComponent` 的 UTF-8 编码 |
| footer 缺少构建号 | 产品配置是否包含 `buildVersion`，`PRODUCT_BUILD` 是否生成 |
| footer 缺少提交 | 产品配置是否包含 `buildHash`，`PRODUCT_COMMIT` 是否生成 |
| footer 在 GitHub 上排版变形 | `> ` 前缀、反引号、前两行末尾两个空格是否保留 |
| 静默卸载打开了网页 | `un.DoneCreate` 不应在静默模式运行 |
