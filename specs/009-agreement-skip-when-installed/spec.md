# Feature Specification: 协议跳过依据改为安装状态

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "NSIS Modern UI 中，判断是否应当展示协议的逻辑改一下，由判断 GeekGeekRun_INSTALLED_FLAG.txt 是否存在改为程序是否已安装。"

## Context

`installer.nsi` 的 `agreement` 回调（`DuiAgreementCheck`）目前有两条跳过依据：
`$LegacyFound == "1"`（已检测到旧安装）或 `~/ABCD_INSTALLED_FLAG.txt` 的内容包含 `1234`。
标记文件由安装器自己写入，用户删掉它后升级会再次弹协议；卸载保留配置时它又可能让全新安装
跳过协议。安装状态本身已由 `DuiLegacyDetect` 检测（扫描 HKLM/HKCU 的卸载记录，覆盖被替换的
electron-builder 包与本安装器自己的上一版），应以它作为唯一依据。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 已安装时升级不再弹协议（Priority: P1）

产品已经安装过（无论此前是 electron-builder 包还是本安装器），再次运行安装程序时，点击
“开始安装”直接进入安装，不显示用户协议。

**Why priority**: 用户在首次安装时已经逐条确认过条款；升级重复确认是多余的，且标记文件被删后
行为不可预期。

**Independent Test**: 先完成一次安装，再运行同一安装包并走“覆盖安装”，观察协议窗口不出现。

**Acceptance Scenarios**:

1. **Given** 本产品已安装（HKCU 或 HKLM 有卸载记录），**When** 点击“开始安装”并通过路径检查，
   **Then** 不显示协议窗口，直接进入安装进度页。
2. **Given** 本产品已安装但 `~/ABCD_INSTALLED_FLAG.txt` 不存在，**When** 再次安装，
   **Then** 仍然不显示协议窗口。
3. **Given** 本产品是 electron-builder 旧包安装的，**When** 用本安装器覆盖安装，
   **Then** 不显示协议窗口（沿用 006 的升级行为）。

---

### User Story 2 - 全新安装始终显示协议（Priority: P1）

机器上没有本产品的安装记录时，无论标记文件是否存在，都必须显示用户协议。

**Why priority**: 标记文件可能来自旧安装或残留；全新安装必须重新取得用户确认。

**Independent Test**: 在没有卸载记录的目标上放置一个内容为 `1234` 的标记文件，运行安装程序，
协议窗口应出现。

**Acceptance Scenarios**:

1. **Given** 没有本产品的卸载记录，**When** 点击“开始安装”，**Then** 显示协议窗口。
2. **Given** 没有卸载记录但 `~/ABCD_INSTALLED_FLAG.txt` 内容为 `1234`，**When** 点击“开始安装”，
   **Then** 仍显示协议窗口（标记文件不再参与判断）。
3. **Given** 没有卸载记录且标记文件不存在/不可读，**When** 点击“开始安装”，**Then** 显示协议窗口。

### Edge Cases

- 卸载记录存在但安装目录已被手工删除：仍视为“已安装”（记录是权威来源），跳过协议。
- 标记文件的写入/保留/删除生命周期不变（004 FR-020 仍然成立），只是不再被协议判断读取。
- 静默安装不加载 UI 插件，行为不变（视为已同意，不写首次运行标志）。
- `$LegacyFound` 同时覆盖 “self”（本安装器上一版）与 “early”（electron-builder 包），
  两者都跳过。

## Requirements *(mandatory)*

- **FR-001**: `agreement` 回调 MUST 仅在 `$LegacyFound == "1"`（检测到本产品的现有安装）时返回
  `skip`；MUST NOT 读取 `~/ABCD_INSTALLED_FLAG.txt` 或其内容。
  > 已被 `specs/013-agreement-follows-first-run-flag` 取代：跳过条件改为应用首次运行标志
  > `ui-first-launch-notice-flag`，不再使用 `$LegacyFound`。
- **FR-002**: 没有检测到安装时 MUST 返回 `show`，与标记文件是否存在无关。
- **FR-003**: 标记文件的生命周期（安装成功写入 `1234`、卸载按“保留所有配置”保留/删除）MUST 保持不变；
  它不再参与协议判断。
- **FR-004**: 插件契约 MUST NOT 变化（`agreement` 回调仍由 NSIS 返回 `skip`/`show`，插件版本不变）。
- **FR-005**: `DuiAgreementCheck` MUST NOT 改变 `$AgreementSkipped` / `$AgreementAccepted` 的语义：
  跳过时不写应用首次运行标志，显式同意且安装成功时写。

## Success Criteria *(mandatory)*

- **SC-001**: 已安装（含旧包）的机器升级时不出现协议窗口；全新机器始终出现。
- **SC-002**: 标记文件存在与否不再影响任何一次安装的协议显示。
- **SC-003**: 现有 `Agreement.Tests.ps1` 的升级、标记写入/保留、静默安装用例继续通过；
  新增“已安装且无标记 → 跳过”“全新且标记为 1234 → 显示”两例。
