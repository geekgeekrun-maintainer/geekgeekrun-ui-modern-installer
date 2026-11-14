# Specification Quality Checklist: 单包多范围安装与升级前旧版本清理

**Purpose**: Validate specification completeness and quality before proceeding to planning
**Created**: 2026-11-13
**Feature**: [spec.md](../spec.md)

## Content Quality

- [x] No implementation details (languages, frameworks, APIs)
- [x] Focused on user value and business needs
- [x] Written for non-technical stakeholders
- [x] All mandatory sections completed

## Requirement Completeness

- [x] No [NEEDS CLARIFICATION] markers remain
- [x] Requirements are testable and unambiguous
- [x] Success criteria are measurable
- [x] Success criteria are technology-agnostic (no implementation details)
- [x] All acceptance scenarios are defined
- [x] Edge cases are identified
- [x] Scope is clearly bounded
- [x] Dependencies and assumptions identified

## Feature Readiness

- [x] All functional requirements have clear acceptance criteria
- [x] User scenarios cover primary flows
- [x] Feature meets measurable outcomes defined in Success Criteria
- [x] No implementation details leak into specification

## Notes

- 三轮澄清都在正文用 Session 小节留痕，没有遗留 [NEEDS CLARIFICATION] 标记。第一轮定的
  「旧版本范围（旧安装包版本 + 本安装包上一版）、升级不显示协议页、清理失败不阻断安装」，第二轮定的
  「全程静默卸载 + 自动终止主程序 + 失败完全静默」，第三轮定的是**方案级转向**：从「两个包 + 范围不匹配矩阵」
  改为「单包 + 默认当前用户 + 范围选择 UI 默认隐藏 + 升级跟随旧版范围」。
- 第三轮转向顺手删掉了原设计里最有风险的一条（用户级包卸载机器级旧版）：那需要提权、等于代全机用户删程序，
  且提权进程的 HKCU 并非目标用户蜂巢，业界（electron-builder / MSI）都不这么做。新方案里这种情况不再存在。
- 本 feature 对既有 feature 有两处显式契约修订，已在 Assumptions 写明，plan MUST 记录：
  ① 默认安装范围由「所有用户」改为「当前用户」（001 Assumptions 被推翻）；
  ② 构建产物由「两个包（-InstallMode machine|user）」收敛为「一个包」（001/构建脚本被修订）。
- `/allusers`、`/currentuser`、`/choose-install-scope`、`ABCD_SHOW_INSTALL_SCOPE_UI`、`%LOCALAPPDATA%\Programs\<产品目录>`
  是部署方与测试方需要断言的对外契约名称（前四者与主流安装器一致），不是内部实现细节；FR-003 已注明名称由 plan 定稿。
- `before_progress`、`/S`、`ABCD_INSTALLED_FLAG.txt` 等术语来自既有文档（003 钩子契约、002 静默卸载、004 已安装标记），
  属既有对外行为名称。
- 校验结论（2026-11-13，第三轮改写后重跑）：4 项内容质量、8 项需求完整性、4 项就绪度全部通过。
  改写后规模：6 个用户故事、29 条功能需求、9 条成功标准、15 条边界情况；逐条核对未发现失去对应验收场景的条款。
