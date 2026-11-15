# Tasks: 锁文件墓碑重命名

**Input**: Design documents from `specs/018-tombstone-locked-files/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 卸载器

- [x] T001 `installer.nsi`：`Var DuiTombstone`、`un.DuiTombstoneInit`（兄弟目录优先，失败回退）
- [x] T002 `DuiRemoveLogged`：Delete 失败 → `MoveFileW` 到墓碑；成功删/`/REBOOTOK` 墓碑文件；
      失败保留 + `DuiLogLockedFile`
- [x] T003 卸载末尾：墓碑目录为空 `RMDir`，非空 `RMDir /r /REBOOTOK`（唯一目录）

## Phase 2: 测试/验证

- [x] T004 `Uninstall.Tests.ps1` 锁文件用例：共享模式改名失败 → 文件保留、日志、无安装目录待删项
- [x] T005 构建测试包/生产包；真实可改名占用时验证原路径释放（人工，待用户实机确认）
- [x] T006 `.specify/feature.json` / `CLAUDE.md` 指向 018；记录结果

## 验证记录

- 2026-11-16：`installer.nsi` 增加 `un.DuiTombstoneInit` / `un.DuiLogTombstone`；
  `DuiRemoveLogged` 在 `Delete` 失败且文件仍存在时 `MoveFileW` 到唯一墓碑目录，只对墓碑文件/
  目录 `/REBOOTOK`；墓碑失败保留原文件并写 holder 日志。
- `tests/smoke/Uninstall.Tests.ps1`：锁文件用例（共享模式不允许改名）通过；墓碑用例通过
  （测试构建 `GGR_TOMBSTONE_TEST` 模拟不可删，断言 `tombstoned:` 日志、原路径与安装目录消失、
  无安装目录待删项、无墓碑目录残留）。
- 测试包 `dist/setup-hooks-slow.exe` 由 `-TestHooks -Slow` 构建；生产包
  `packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，118,964,437 字节（113.45 MB），
  SHA256 `E3953BFF474C5C701F776029A75BBA96F7D83E1AD965016986BE0A558E9C33BB`。
- 未在实机上制造“可改名但不可删”的进程占用；该分支由测试钩子覆盖，真实 app.asar 场景需用户重装/
  卸载一次观察。共享模式占用（不可改名）已用真实文件句柄验证。
