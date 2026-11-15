# Tasks: 重装/升级按首次运行标志决定协议

**Input**: Design documents from `specs/013-agreement-follows-first-run-flag/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 实现

- [x] T001 `installer/installer.nsi`：`DuiAgreementCheck` 改为只判断 `${FileExists} "$FirstRunFlag"`；
      移除 `$LegacyFound` 条件
- [x] T002 `docs/plugin-contract.md`：`agreement` 项目用法改为首次运行标志
- [x] T003 `specs/009-agreement-skip-when-installed/spec.md`：标注被 013 取代

## Phase 2: 测试

- [x] T004 `Agreement.Tests.ps1`：`GGR_FLAG_DIR` + 应用标志路径；改写为
      「有安装+有标志→跳过」「有安装+无标志→展示」「无安装+无标志→展示」
- [x] T005 `ProductAgreement.Tests.ps1`：fresh/link 场景各自清理首次运行标志，避免前一个用例写入的
      标志让后一个场景跳过协议
- [x] T006 运行 Agreement 的 013 用例、ProductAgreement（WebView2/IE/静默）

## Phase 3: 验证

- [x] T007 `.specify/feature.json` / `CLAUDE.md` 指向 013
- [x] T008 重建安装包，确认升级且标志缺失时展示协议


## 验证记录

- 2026-11-15：Agreement 的 5 个 013 用例 5/5 通过（有安装+有标志→跳过；有安装+无标志→展示；无安装+无标志→展示；
  同意后写标志；静默卸载保留旧标记）。
- Upgrade 2/2：有 app 标志的旧包升级跳过协议；无标志时展示协议并完成安装。
- ProductAgreement 5/5（fresh/link 场景各自使用无标志的 GGR_FLAG_DIR）。
- 生产安装包：`packages/ui/dist/geekgeekrun-ui_0.17.5_x64_setup.exe`，113.46 MB，
  SHA256 `20D3AEFCD1D1B744AE6C5AA9B69358E28921B33875B219502D5F3B2B11A32A8C`。
