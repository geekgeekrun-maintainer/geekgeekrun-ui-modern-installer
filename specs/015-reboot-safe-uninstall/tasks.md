# Tasks: 重启删除计划不伤害后续安装

**Input**: Design documents from `specs/015-reboot-safe-uninstall/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 不再安排安装目录的重启删除

- [x] T001 `installer/installer.nsi`：`un.DuiRemoveLogged` 的 `Delete /REBOOTOK` → 立即 `Delete`；
      失败的文件保留并 `DetailPrint`
- [x] T002 `installer/installer.nsi`：卸载末尾只 `RMDir /r "$INSTDIR"`，去掉 `/REBOOTOK` 回退

## Phase 2: 安装前检测

- [x] T003 `ui/src/app/WelcomePage.{h,cpp}`：`HasPendingRebootDelete` 读
      `PendingFileRenameOperations` / `...2`，剥离 `*<n>` / `\??\`
- [x] T004 `ui/src/app/WelcomePage.cpp`：命中时弹“需要重启”对话框并中止；测试钩子
      `GGR_PENDING_DELETE_TEST`
- [x] T005 `ui/skin/lang/2052.xml` / `1033.xml`：`reboot.pending_title` / `reboot.pending` / `common.ok`

## Phase 3: 测试/文档

- [x] T006 `tests/smoke/UiFlow.Tests.ps1`：待删项提示、不安装
- [x] T007 `tests/smoke/Uninstall.Tests.ps1`：锁住文件卸载后保留文件、无该目录的待删项
- [x] T008 `specs/012...` 标注 `/REBOOTOK` 部分被 015 取代；`.specify/feature.json` / `CLAUDE.md` 指向 015
- [x] T009 重建安装包；确认 `PendingFileRenameOperations` 的现有旧项会被提示


## 验证记录

- 2026-11-15：`GGR_PENDING_DELETE_TEST` 用例 1/1：目标路径有待删项时显示“需要重启”，不安装。
- 锁定 `abcd.exe` 后卸载：文件保留，`PendingFileRenameOperations` 中无该安装目录路径，1/1。
- 现有 Uninstall flow / 默认路径残留用例继续通过。
- 生产安装包实测：真实待删项（app.asar）被识别，点击开始安装即显示“需要重启”，未进入安装。
  首次实测发现解析在两对之间的空目标处提前停止，已修正为跳过空串继续扫描，复测通过。
- 生产安装包：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，113.49 MB，
  SHA256 `20D3AEFCD1D1B744AE6C5AA9B69358E28921B33875B219502D5F3B2B11A32A8C`。
