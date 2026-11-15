# Tasks: 卸载锁诊断日志

**Input**: Design documents from `specs/016-lock-diagnostics/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 插件导出

- [x] T001 `exports.cpp`/`DuiInstaller.def`/CMake：新增 `WhoLocks <path>`，链接 `rstrtmgr`
- [x] T002 契约版本 2.5.0；`docs/plugin-contract.md`、`tests/contract/Contract.Tests.ps1` 同步

## Phase 2: 卸载器

- [x] T003 `installer.nsi`：`un.DuiLogLockedFile` 调 `WhoLocks`，追加到
      `~/.geekgeekrun/log/uninstall-lock.log`；`GGR_LOCK_LOG` 测试重定向
- [x] T004 删除失败分支调用日志；`ClearErrors` 避免插件遗留错误标志跳过写日志

## Phase 3: 测试/验证

- [x] T005 `Uninstall.Tests.ps1`：锁文件（FileShare.Read）→ 日志含路径与非空 holders；无待删项
- [x] T006 生产包构建与 `GetVersion` 2.5.0；现有用例回归

## 验证记录

- 2026-11-16：锁文件卸载用例 1/1：日志包含 `locked: ...abcd.exe` 与 `holders: <pid>|...`；
  `PendingFileRenameOperations` 无安装目录路径。
- 契约 `GetVersion` 2.5.0 通过。
- 生产安装包：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，113.45 MB，
  SHA256 `5D08BB9A58A95BB513EAAE9CB8F47D874973837775FA87F9829365CC79C4BB56`。
