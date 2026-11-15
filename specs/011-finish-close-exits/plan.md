# Implementation Plan: 完成页关闭按钮直接退出

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

## Summary

给完成页增加 `Result::Closed`：窗口关闭处理器和 `Run()` 的兜底都返回它。`App::ShowFinish` 把
`Closed` 映射为动作 `close`、两个选项 `0`；`FinishCreate` 在 `close` 分支只调用
`DuiInstaller::Close`，跳过 `DuiHookSetFinish` / `finish_closed` / Readme / 网站 / 启动。
插件契约新增一个动作值，版本 2.3.0 → 2.4.0，返回压栈顺序不变。

## Technical Context

**Language/Version**: C++17（MSVC，Win32/x86）；NSIS 3.13；PowerShell 7

**Primary Dependencies**: DuiLib_Ultimate（完成页、关闭按钮）；现有 `DuiHook*` 宏

**Testing**: `tests/smoke/UiFlow.Tests.ps1`（新增 X 用例）、`tests/contract/Contract.Tests.ps1`
（版本 2.4.0）、现有 Hooks / Caption 回归

**Constraints**: 不改“完成安装”/“立刻启动”/静默路径；`finish_shown` 仍执行

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 关闭决定仍由 NSIS 脚本执行 | ✅ |
| II. 稳定的插件契约 | 新增动作值，MINOR 2.4.0，压栈顺序不变 | ✅ |
| III. 零运行时依赖 | 无新增依赖 | ✅ |
| IV. 可访问性 | 关闭按钮行为不变，仅结果不同 | ✅ |
| V. 可重复构建与验证 | UiFlow 新增 X 用例 + 契约版本测试 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 只加一个枚举值和一个 NSIS 分支 | ✅ |

## Decisions

### D1：新增 `close` 动作，而不是复用 `finish` + 0/0
复用 `finish 0 0` 仍会执行 `finish_closed` 钩子与 `DuiHookSaveState`，与“直接退出、无其他操作”不符；
`close` 让 NSIS 明确跳过整段完成页动作。返回压栈顺序不变，脚本侧只需多识别一个值。

### D2：`Run()` 的兜底也映射为 `Closed`
窗口被外部关闭 / `WM_QUIT` 时没有用户动作，按“直接退出”处理，不执行完成页动作。

### D3：插件版本 MINOR
新增动作值、不改变已有 `launch`/`finish` 语义与压栈顺序；现有脚本按 `finish` 兜底也能兼容，
因此 2.4.0 而不是 3.0.0。

## Project Structure

```text
ui/src/app/Pages.h                 # FinishPage::Result 增加 Closed
ui/src/app/FinishPage.cpp          # X / Run 兜底 → Closed
ui/src/plugin/App.cpp              # ShowFinish 映射 close，readme/website = 0
ui/src/plugin/App.h                # kVersion 2.4.0
ui/src/plugin/exports.cpp          # 契约注释 2.4.0
installer/installer.nsi            # FinishCreate 的 close 分支
docs/plugin-contract.md            # 2.4.0 动作与说明
docs/hooks.md                      # finish_closed 只在 finish/launch 执行
tests/smoke/UiFlow.Tests.ps1       # X 用例
tests/contract/Contract.Tests.ps1  # 2.4.0
```

## Risks / Trade-offs

- 现有第三方脚本若把 `$0 != "launch"` 都当 `finish`，`close` 会走它们的 `finish` 分支；但本仓库的
  `FinishCreate` 已显式处理。文档标注 2.4.0。
- X 路径不执行 `finish_closed`，依赖该钩子做收尾的打包者需要改用其它钩子点；这是用户要求的“直接退出”。

## Migration Plan

1. 插件与 NSIS 脚本同版本发布；`GetVersion` 返回 2.4.0。
2. 回滚：`FinishPage` 的 X 改回 `Finish` 即可，契约文档同步回退。
