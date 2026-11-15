# Tasks: 卸载清空安装目录 / 隐藏控制台窗口

**Input**: Design documents from `specs/012-uninstall-clean-and-hidden-console/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 卸载清理

- [x] T001 `installer/installer.nsi`：卸载末尾用安全边界检查 + `RMDir /r "$INSTDIR"`，
      失败 `/REBOOTOK`；去掉 `$DuiRootLogged == "1"` 前置
- [x] T002 `tests/smoke/Uninstall.Tests.ps1`：卸载成功后 `Test-Path $target` 为 false；
      再安装同一路径不出现覆盖确认

## Phase 2: 隐藏控制台

- [x] T003 新增 `installer/include/HiddenExec.nsh`：`DuiTaskkillHidden` 宏（CreateProcessW、
      `CREATE_NO_WINDOW`、等待/关闭句柄）
- [x] T004 `installer.nsi`：`DuiRunningAppQuit`、`un.DuiRunningAppQuit`、`un.DuiRunningAppKill`
      替换 `Exec taskkill`
- [x] T005 `RunningApp.nsh` / `Legacy.nsh`：替换全部 `Exec taskkill`
- [x] T006 `installer.nsi` 在 `Legacy.nsh` 之前 include `HiddenExec.nsh`

## Phase 3: 文档与回归

- [x] T007 `docs/engineering-rules.md` / `README.md` 记录隐藏执行与卸载清理
- [x] T008 `.specify/feature.json` / `CLAUDE.md` 指向 012
- [x] T009 运行 Uninstall / UiFlow / RunningApp 相关用例；人工确认无控制台窗口
- [x] T010 重建安装包，验证一次安装→卸载→再安装
- [x] T011 `WelcomePage::OnInstall`：非空目录含 `dui-install.log` 时按升级处理，跳过覆盖确认
- [x] T012 `Uninstall.Tests.ps1`：遗留 `dui-install.log` 目录不提示覆盖，直接进入协议/安装


## 验证记录

- 2026-11-15：`setup-hooks-slow.exe` 上 Uninstall flow 5/5、Silent uninstall 1/1 通过：
  卸载后 `Test-Path $target` 为 false；同一路径再次安装不再出现覆盖确认。
- `RunningApp.Tests.ps1` 7/7 通过：静默重装/卸载停止产品、忽略 WM_CLOSE 时 `/F` 回退、交互“关闭程序/终止进程”
  都使用新的隐藏 `taskkill`，行为不变。
- 控制台窗口无法用 UIA 断言；代码中已无 `Exec taskkill.exe`，统一走
  `CreateProcessW` + `CREATE_NO_WINDOW`。
- 2026-11-15：新增“遗留 dui-install.log 目录不提示覆盖”用例 1/1；新增“默认安装路径残留（app.asar 被占用）不提示覆盖”用例 1/1。
- 生产安装包已重建：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，113.46 MB，
  SHA256 `20D3AEFCD1D1B744AE6C5AA9B69358E28921B33875B219502D5F3B2B11A32A8C`。
