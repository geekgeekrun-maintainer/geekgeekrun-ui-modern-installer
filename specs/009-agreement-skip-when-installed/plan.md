# Implementation Plan: 协议跳过依据改为安装状态

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/009-agreement-skip-when-installed/spec.md`

## Summary

只改 `installer/installer.nsi` 的 `DuiAgreementCheck`：删除读取 `~/ABCD_INSTALLED_FLAG.txt`
的分支，保留 `$LegacyFound == "1"` 作为唯一的跳过条件。`$LegacyFound` 由 `.onInit` 阶段的
`DuiLegacyDetect` 设置，扫描 HKLM/HKCU 的卸载记录，既覆盖 electron-builder 旧包（`early`），
也覆盖本安装器的上一版（`self`）。标记文件的生命周期不动。

同步更新测试与文档：现有“标记内容为 1234 时跳过”改为“已安装且无标记时跳过”；新增
“全新安装但标记为 1234 时仍显示”；插件契约与 README 的说明改为安装状态。

## Technical Context

**Language/Version**: NSIS 3.13；PowerShell 7（Pester 6）

**Primary Dependencies**: 现有 `DuiLegacyDetect` / `$LegacyFound`；无新增插件

**Storage**: 只读卸载记录（HKLM/HKCU）；标记文件不参与判断

**Testing**: `tests/smoke/Agreement.Tests.ps1`（修改 + 新增用例）；`tests/smoke/ProductAgreement.Tests.ps1`
不受影响

**Constraints**: 不改变插件契约；不改变静默安装；不改变首次运行标志的写入条件

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 判断仍由 NSIS（`agreement` 回调）完成 | ✅ |
| II. 稳定的插件契约 | 回调返回值语义不变，无版本变更 | ✅ |
| III. 零运行时依赖 | 无新增依赖 | ✅ |
| IV. 可访问性 | 不涉及界面 | ✅ |
| V. 可重复构建与验证 | 冒烟用例覆盖新判断 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 只删一个分支，复用已有检测 | ✅ |

## Project Structure

```text
installer/installer.nsi               # DuiAgreementCheck：去掉标记文件读取
tests/smoke/Agreement.Tests.ps1       # 改为安装状态驱动，新增两例
tests/smoke/helpers/Smoke.psm1        # 注释更新（标记不再决定协议）
docs/plugin-contract.md               # agreement 回调的项目用法说明
README.md                             # 安装标记与协议显示说明
specs/004-agreement-dialog/spec.md    # FR-021 标注被 009 取代
specs/009-agreement-skip-when-installed/{spec,plan,tasks}.md
.specify/feature.json, CLAUDE.md      # 指向 009
```

**Structure Decision**: 无新增源文件；`DuiLegacyDetect` 已经是唯一事实来源。

## Decisions

### D1：用 `$LegacyFound`，不新增检测
`DuiLegacyDetect` 在 `.onInit` 扫描两个 hive 的卸载记录，并区分 `early`/`self`；两者都设置
`$LegacyFound=1`。新增一套“已安装”检测会与它重复，且容易在机器级/用户级范围上分叉。
**拒绝**：检查 `$INSTDIR` 下是否存在 `uninstall.exe`/产品 exe（目录可被手工删除或残留；
卸载记录才是安装的权威标记）。

### D2：保留标记文件的生命周期
004 FR-020 规定安装成功写、卸载按保留配置删除；该文件可能被外部工具使用。本变更只把它从
协议判断中移除，不做大范围清理。
**拒绝**：删除标记文件与相关测试（超出本次范围，且会改变 004 的卸载语义）。

## Risks / Trade-offs

- 若卸载记录损坏/被清理，而安装目录仍在，安装器会认为“未安装”并显示协议——这是安全的降级
  （多确认一次，而不是跳过确认）。
- 机器级安装的卸载记录在 HKLM；`DuiLegacyDetect` 已 `SetRegView 64` 并扫描两个 hive。

## Migration Plan

1. 合并本变更；下一次安装包起生效。
2. 回滚：恢复 `DuiAgreementCheck` 的标记文件分支即可；标记文件仍在写入，回滚不丢数据。
