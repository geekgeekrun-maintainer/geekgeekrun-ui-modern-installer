# Feature Specification: 卸载清空安装目录 / 隐藏控制台窗口

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "1. 卸载完后，安装目录应当是空的，且确认为空后，目录也应该被删除，但现在依然有文件，导致二次安装时弹出了'是否覆盖'的提示。2. 安装卸载过程中，不期望出现控制台窗口，请看如何处理？"

## Context

- 卸载只删除 `dui-install.log` 里记录的文件/子目录；安装目录根节点只在“安装前不存在”时写入 `D|.`。
  当安装目录在安装前已存在（上一次安装的残留、旧包目录、升级安装）时，`$DuiRootLogged` 为 0，
  卸载末尾根本不会尝试删除目录；应用自动更新新增的文件也不在日志里，即使尝试 `RMDir` 也会因非空失败。
  结果是目录与文件残留，下一次安装触发“是否覆盖”。
- `taskkill.exe` 是控制台程序。安装/卸载在停止运行中的产品时用 `Exec` 启动它，会闪出控制台窗口；
  遗留旧包清理也有同样的 `Exec taskkill`。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 卸载后安装目录被删除（Priority: P1）

用户卸载产品后，安装目录里的产品文件（包括应用自动更新新增、日志里没有的文件）被清理，安装目录本身被删除；
再次安装到同一路径时不会再出现“是否覆盖”的提示。

**Why priority**: 残留文件会让用户误以为没有卸载干净，并让下一次安装多一步不必要的确认。

**Independent Test**: 安装到临时目录 → 卸载 → 目录不存在；再安装到同一路径 → 不出现覆盖确认。

**Acceptance Scenarios**:

1. **Given** 已安装且目录里有日志之外的文件（例如应用更新生成的文件），**When** 卸载完成，**Then**
   目录被递归清理并删除。
2. **Given** 安装目录在安装前已存在（因此没有 `D|.` 日志），**When** 卸载完成，**Then** 目录同样被删除，
   不再依赖 `$DuiRootLogged`。
3. **Given** 卸载完成后目录已删除，**When** 再次运行安装包并选择同一路径，**Then** 不出现“是否覆盖”提示。
4. **Given** 卸载失败/产品无法停止，**When** 目录仍被占用，**Then** 尽力删除并为仍锁定的文件标记重启删除；
   不静默吞掉错误（日志/行为与现有卸载一致）。

---

### User Story 2 - 安装/卸载不出现控制台窗口（Priority: P1）

安装、卸载、遗留包清理在停止运行中的产品时，不应闪出任何控制台窗口。

**Why priority**: 控制台窗口看起来像异常/病毒行为，破坏安装器观感，也可能抢焦点。

**Independent Test**: 让产品保持运行后执行安装/卸载，观察停止产品的过程没有控制台窗口。

**Acceptance Scenarios**:

1. **Given** 产品正在运行，**When** 安装器停止它，**Then** 不出现控制台窗口。
2. **Given** 产品正在运行，**When** 卸载器停止它，**Then** 不出现控制台窗口。
3. **Given** 存在 electron-builder 旧包且其进程在运行，**When** 安装器清理旧包，**Then** 不出现控制台窗口。
4. **Given** 产品未运行，**When** 安装/卸载，**Then** 行为与现在一致（不额外等待、不误杀）。

### Edge Cases

- 安装目录是驱动器根、Windows 目录、Program Files/Common Files 根或 Windows 子目录：卸载 MUST NOT 递归删除，
  保持现有安全边界。
- 用户把程序安装到一个含个人文件的已有目录：卸载会递归删除该目录（本变更的明确取舍，和“安装目录属于产品”一致）。
- 产品仍在运行且文件被锁：`RMDir /r` 失败后标记 `/REBOOTOK`；重启后清理，不把安装器卡死。
- 静默卸载、保留配置：安装目录仍删除；`~/.geekgeekrun` 等配置目录按既有“保留配置”语义处理。
- 隐藏 `taskkill` 只影响窗口显示；退出码、等待时间、重试探测逻辑保持不变。

## Requirements *(mandatory)*

- **FR-001**: 卸载在日志删除后 MUST 递归清理并删除 `$INSTDIR`，不再以 `$DuiRootLogged` 为前置条件。
- **FR-002**: 递归删除 MUST 先做安全边界检查：不是驱动器根、`$WINDIR`、`$SYSDIR`、`$PROGRAMFILES`、
  `$PROGRAMFILES64`、`$COMMONFILES`、`$COMMONFILES64`，也不在 `$WINDIR\` 之下。
- **FR-003**: 删除失败（文件被占用）时 MUST 保留该文件并记录；MUST NOT 阻塞卸载流程。
  > 已被 `specs/015-reboot-safe-uninstall` 取代：安装目录内的文件/目录不再使用 `/REBOOTOK`，
  > 避免按路径的延迟删除误删后续重装的新文件。
- **FR-004**: 所有用 `taskkill.exe` 停止产品的调用 MUST 通过 `CreateProcessW` +
  `CREATE_NO_WINDOW`（或等价隐藏窗口方式）执行；MUST NOT 使用 `Exec` 直接启动控制台程序。
- **FR-005**: 隐藏执行 MUST 保持与现有调用相同的任务：先尝试优雅关闭（无 `/F`），等待后仍运行再 `/F`；
  切换前后仍用 `DuiInstaller::IsProductRunning` 复核。
- **FR-006**: 现有 `finish`/`close`、协议、静默安装、保留配置、问卷等行为 MUST 不变。
- **FR-007**: 安装路径非空但包含 `dui-install.log`（旧安装器/旧卸载器留下的产品目录）时，安装器 MUST
  视为升级目录并跳过“是否覆盖”确认；不含该日志的非空目录仍按现有确认处理。

## Success Criteria *(mandatory)*

- **SC-001**: 安装到临时目录 → 卸载 → `Test-Path $target` 为 false。
- **SC-002**: 上述目标再次安装时不出现覆盖确认。
- **SC-003**: 安装/卸载/旧包清理停止产品时不出现控制台窗口（人工观察；代码中不再有 `Exec taskkill`）。
- **SC-004**: 现有 UiFlow / Uninstall / RunningApp 用例继续通过。
