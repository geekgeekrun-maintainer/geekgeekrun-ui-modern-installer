# Tasks: 协议跳过依据改为安装状态

**Input**: Design documents from `specs/009-agreement-skip-when-installed/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 实现

- [x] T001 `installer/installer.nsi`：`DuiAgreementCheck` 删除 `~/ABCD_INSTALLED_FLAG.txt`
  读取分支，仅保留 `$LegacyFound == "1"` → skip；同步更新顶部标记文件与回调注释
- [x] T002 `tests/smoke/helpers/Smoke.psm1`：标记文件注释改为“不再决定协议”

## Phase 2: 测试

- [x] T003 `tests/smoke/Agreement.Tests.ps1`：把“标记包含 1234 → 跳过”改为
  “已安装且无标记 → 跳过”（直接 `Start-ProcessDirect` 启动，避免 `Start-Installer` 清空卸载记录）
- [x] T003b 新增“全新安装但标记为 1234 → 仍显示协议”
- [x] T004 运行受影响的 Pester 用例（标记写入/保留、升级跳过、两条新用例）

## Phase 3: 文档

- [x] T005 `docs/plugin-contract.md` 的 `agreement` 项目用法改为安装状态
- [x] T006 `README.md` 的安装标记说明同步
- [x] T007 `specs/004-agreement-dialog/spec.md` 的 FR-021 标注被 009 取代；
  `.specify/feature.json` 与 `CLAUDE.md` 指向 009


## 验证记录

- 2026-11-15：`setup-hooks.exe`（demo 页）上 `Installed flag and agreement skip` 4/4 通过：
  标记写入、已安装且无标记→跳过、全新且标记为 1234→显示、静默卸载保留标记。
- `Upgrade (specs/006 SC-006)` 1/1 通过。
- `ProductAgreement.Tests.ps1`（`-AgreementPage` 构建的 `setup-agreement-test.exe`）3/3 通过。
