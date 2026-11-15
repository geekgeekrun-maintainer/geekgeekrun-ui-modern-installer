# Tasks: 完成页关闭按钮直接退出

**Input**: Design documents from `specs/011-finish-close-exits/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 插件与脚本

- [x] T001 `ui/src/app/Pages.h`：`FinishPage::Result` 增加 `Closed`
- [x] T002 `ui/src/app/FinishPage.cpp`：X 处理器与 `Run()` 兜底 → `Closed`
- [x] T003 `ui/src/plugin/App.cpp`：`Closed` → 动作 `close`，readme/website 置 0
- [x] T004 `installer/installer.nsi`：`FinishCreate` 在 `close` 分支只 `DuiInstaller::Close`，
      跳过 hooks / Readme / 网站 / 启动
- [x] T005 `ui/src/plugin/App.h`、`exports.cpp`：契约版本 2.4.0

## Phase 2: 文档

- [x] T006 `docs/plugin-contract.md`：`ShowFinish` 增加 `close`，关闭按钮不再等同完成安装
- [x] T007 `docs/hooks.md`：`finish_closed` 只在 `finish`/`launch` 执行
- [x] T008 `README.md` / `.specify/feature.json` / `CLAUDE.md` 同步

## Phase 3: 测试

- [x] T009 `tests/smoke/UiFlow.Tests.ps1`：完成页两个选项默认勾选时点 X → 进程退出、
      `abcd-finish-open.txt` 不存在、产品未启动
- [x] T010 `tests/contract/Contract.Tests.ps1`：`GetVersion` = 2.4.0
- [ ] T011 回归：UiFlow 的完成安装/立刻启动、Hooks、Caption


## 验证记录

- 2026-11-15：`setup-hooks.exe` 上 UiFlow「Finish page close」1/1 通过（两个选项默认勾选、点 X、
  进程退出、`abcd-finish-open.txt` 不存在、产品未启动）。
- UiFlow「Install through the UI」2/2 通过（完成安装不打开、立刻启动打开 Readme/网站并启动产品）。
- `Contract.Tests.ps1` 的 `GetVersion` 1/1 通过（2.4.0）。
- 顺带修正 UiFlow 里过时的完成页勾选项名称（`访问项目主页 (W)`）。
- Hooks / Caption 未完整重跑：UiFlow 的完成安装/立刻启动已通过；Caption 的安装期用例需要 `-Slow` 测试包，Hooks 需要 `-Hooks` 测试包，二者未重建。`finish`/`launch` 的钩子与关闭按钮启用逻辑未改。
