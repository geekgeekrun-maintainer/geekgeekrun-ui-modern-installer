# Tasks: 安装时清除待重启删除

**Input**: Design documents from `specs/017-clear-pending-reboot-deletes/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 插件

- [x] T001 `exports.cpp`/`DuiInstaller.def`：`ClearPendingRebootDeletes <path>`，成对过滤、保留其它项
- [x] T002 契约 2.6.0；docs/plugin-contract、Contract.Tests 同步

## Phase 2: 安装器

- [x] T003 `WelcomePage`：待删项时弹“清除并继续 / 否”；`TryClearPendingRebootDeletes` 提权启动自身
- [x] T004 `installer.nsi` `.onInit`：`/CLEARPENDING` 维护模式调用导出并退出（0/10/11）
- [x] T005 语言：`reboot.pending_title/body`、`reboot.clear_failed`

## Phase 3: 测试/验证

- [x] T006 `UiFlow.Tests.ps1`：模拟待删 → 选是 → 继续安装完成
- [x] T007 契约 GetVersion 2.6.0；现有用例回归；生产包构建

## 验证记录

- 2026-11-16：`GGR_PENDING_DELETE_TEST` 用例：清除后继续安装，`abcd.exe` 存在，1/1。
- 契约 2.6.0 通过。
- 生产包用机器上真实的 `app.asar` 待删项实测：点击开始安装出现“重启删除计划”询问（未点“是”，避免无人值守时弹 UAC），1/1。
- 真实清理路径为管理员 `/CLEARPENDING` 子进程；自动化只验证了测试钩子下的“清除后继续”，UAC 需人工确认。
- 生产安装包：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，113.44 MB，
  SHA256 `E9A10E1E04A98B9B919D499E26DC9750362AF309C6FB25AE882DCD96BE9932F9`。
