# Tasks: 安装侧预清理锁文件

**Input**: Design documents from `specs/019-install-preclean-locked-files/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 安装器

- [x] T001 `installer.nsi`：安装侧墓碑变量、`DuiInstallTombstoneInit`、`DuiInstallPreClean`、
      `DuiInstallLogTombstone`、`DuiInstallLogLocked`、`DuiInstallTombstoneCleanup`
- [x] T002 `installer/include/DuiInstaller.nsh`：`_DuiFile` 写入前调用预清理
- [x] T003 安装成功/失败回调清理墓碑目录
- [x] T004 测试钩子 `GGR_INSTALL_TOMBSTONE_TEST` / `GGR_INSTALL_LOCK_LOG`

## Phase 2: 测试/文档

- [x] T005 新增 `tests/smoke/InstallPreclean.Tests.ps1`：强制墓碑成功；共享读锁失败 + holder
- [x] T006 构建测试包/生产包；记录 hash
- [x] T007 README 说明安装侧预清理；`.specify/feature.json` / `CLAUDE.md` 指向 019

## 验证记录

- 2026-11-16：`DuiInstallPreClean` 在 `_DuiFile` 写入前检查目标；只读/不可写普通文件移到唯一
  `.ggr-install-<tick>`，原路径空出后继续写入；改名失败写 `install-lock.log`（holder）并走现有
  重试/退出；目录与 reparse point 不移动。安装成功/失败都清理墓碑目录，只对唯一墓碑路径 `/REBOOTOK`。
- `tests/smoke/InstallPreclean.Tests.ps1` 3/3 通过：
  - 测试钩子强制墓碑：安装成功，`tombstoned:` 日志，无 `.ggr-install-*` 残留；
  - 只读目标：真实 `FileOpen a` 失败 → 墓碑 → 安装成功；
  - `FileShare.Read` 锁：改名失败、holder 日志、静默安装非零退出；安装目录无待删项。
- 静默安装两次同一路径回归通过（第一次安装 + 第二次覆盖，均退出 0，无墓碑残留）。
- 生产包实机：目标 `geekgeekrun.exe` 设为只读，静默安装退出 0、新文件 210,882,560 字节、
  无 `.ggr-install-*` 残留；随后静默卸载目录删除干净。
- 生产包：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，118,958,576 字节（113.45 MB），
  SHA256 `1AC709E2BF49C51CDA77BDB49239CCBF5105F0CF27EBACF4CCA03BB7E562B8BF`。
