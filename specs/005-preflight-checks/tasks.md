# Tasks: 安装前检查（系统要求与安装包完整性）

**Input**: [spec.md](spec.md)、[plan.md](plan.md)

## Phase 1: User Story 1 — 系统要求 (P1)

- [X] T001 [US1] `installer/include/Preflight.nsh`：`DuiPreflight`（系统版本 / 处理器原生架构 / 已安装内存，测试构建可伪造），
  `DuiPreflightRamMB`（`GetPhysicallyInstalledSystemMemory`，回退 `GlobalMemoryStatusEx`）
- [X] T002 [US1] `installer/lang/SimpChinese.nsh` / `English.nsh`：`preflight.title` / `os` / `cpu` / `ram`
- [X] T003 [US1] `installer/installer.nsi`：`.onGUIInit` 开头调用（界面）；`.onInit` 调用（静默、BASELINE）；退出码 3
- [X] T004 [US1] `tests/smoke/Preflight.Tests.ps1`：放行（本机、恰好下限）、六种拒绝（含组合）、英文、静默

## Phase 2: User Story 2 — 安装包完整性 (P1)

- [X] T005 [US2] `installer/installer.nsi`：`CRCCheck force`
- [X] T006 [US2] `Preflight.Tests.ps1`：修改 1 字节的安装包——界面与 `/NCRC` 均弹出原生完整性错误、不加载界面；静默非零退出码、不安装

## Phase 2b: 澄清（2026-11-13）

- [X] T009 [US1] ARM64 且支持 x64 模拟时放行：`IsWow64GuestMachineSupported(IMAGE_FILE_MACHINE_AMD64)`；文案、测试开关 `arm64-x64emu`、测试（放行 / ARM64 无模拟拒绝）

## Phase 3: Polish

- [X] T007 文档：本目录 spec / plan / tasks；`README.md`；`.specify/feature.json`、`CLAUDE.md` 指向本 feature
- [X] T008 回归：`Preflight`、`Silent`、`Language` 冒烟测试（23 项）通过
