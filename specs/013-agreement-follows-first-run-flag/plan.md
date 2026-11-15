# Implementation Plan: 重装/升级按首次运行标志决定协议

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

## Summary

把 `DuiAgreementCheck` 的唯一跳过条件改成 `FileExists "$FirstRunFlag"`（应用首次运行标志）。
移除 `$LegacyFound` 判断；旧的 `GeekGeekRun_INSTALLED_FLAG.txt` 只保留生命周期。标志存在时
`$AgreementSkipped=1`，安装成功收尾不重写；标志不存在时展示协议，同意成功后写标志（现逻辑）。

## Technical Context

**Language/Version**: NSIS 3.13

**Primary Dependencies**: `$FirstRunFlag`（`.onInit` 的 `DuiInitFirstRunFlagPath`，测试 `GGR_FLAG_DIR`）

**Testing**: `Agreement.Tests.ps1` 的 `Installed flag and agreement skip` 改写为 013 语义；
`ProductAgreement.Tests.ps1` 的 fresh/link 用例每个新场景清理标志

**Constraints**: 不改插件契约；静默/回滚/卸载清理不变

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 判断仍在 NSIS 回调 | ✅ |
| II. 稳定的插件契约 | 无变化 | ✅ |
| III. 零运行时依赖 | 只读一个文件 | ✅ |
| IV. 可访问性 | 不涉及 | ✅ |
| V. 可重复构建与验证 | 三种标志/安装组合的用例 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 一个 `FileExists` 条件 | ✅ |

## Decisions

### D1：标志是唯一条件，不再叠加 `$LegacyFound`
用户已同意条款的记录在应用标志里；安装状态只决定“重装/升级”的语境，不应覆盖用户的同意记录。
标志存在就跳过（包括保留配置后的重装），不存在就展示（包括检测到旧安装的升级）。

### D2：只判断存在性
标志内容是应用/安装器写入的版本号，不参与判断；存在即视为已同意。不可读按不存在处理（`FileExists`）。

### D3：不删除旧标记
`GeekGeekRun_INSTALLED_FLAG.txt` 仍按 004 FR-020 的生命周期处理，但不再决定协议。

## Project Structure

```text
installer/installer.nsi            # DuiAgreementCheck
tests/smoke/Agreement.Tests.ps1    # 013 语义
tests/smoke/ProductAgreement.Tests.ps1  # 每个需要协议的场景清理首次运行标志
docs/plugin-contract.md            # agreement 项目用法
specs/009-agreement-skip-when-installed/spec.md  # 标注被 013 取代
```

## Risks / Trade-offs

- 机器级安装写/读的是当前进程的 `$PROFILE`；与应用用户不同时标志可能看不到 → 展示协议（安全侧）。
- 用户保留配置后重装会跳过协议（标志还在）；删除配置/标志后会重新展示。

## Migration Plan

1. 新版安装包生效；无需迁移数据。
2. 回滚：恢复 `$LegacyFound` 条件即可，标志文件仍在。
