# Implementation Plan: 安装前检查（系统要求与安装包完整性）

**Branch**: `004-agreement-dialog`（同分支追加） | **Date**: 2026-11-13 | **Spec**: [spec.md](spec.md)

## Summary

全部在 NSIS 脚本中实现，安装界面插件不参与：

- **系统要求**：新增 `installer/include/Preflight.nsh`（`DuiPreflight`）。界面模式在 `.onGUIInit` 最开始调用（此时 NSIS 已切换到
  `/LANG=` 选定的语言，而 `DuiInstaller::Init` 尚未调用）；静默模式（不会执行 `.onGUIInit`）在 `.onInit` 中调用；BASELINE 构建在
  `.onInit` 中调用。不满足时 `MessageBox MB_ICONSTOP ... /SD IDOK` 列出全部问题，`SetErrorLevel 3` + `Quit`。
- **安装包完整性**：`CRCCheck on` → `CRCCheck force`。NSIS 在 `.onInit` 之前校验整个 exe：超过 1 秒显示“Verifying installer: n%”，
  损坏时弹出原生“NSIS Error”并退出；`force` 使 `/NCRC` 无法跳过。

## Technical Context

**Language/Version**: NSIS 3.13（Unicode，`System` 插件、`WinVer.nsh`、`x64.nsh`、`WordFunc.nsh`）；PowerShell 7（测试）

**检测方法**:

| 项 | 方法 | 判断 |
|----|------|------|
| 系统版本 | `${WinVerGetMajor}` / `Minor` / `Build`（manifest 声明支持所有系统，结果不被兼容层伪装） | major ≥ 10 且 build ≥ 10240 |
| 处理器 | `${IsNativeAMD64}` / `${IsNativeARM64}`（原生架构，不受 WOW64 / 仿真影响）；ARM64 时再调用 `kernel32::IsWow64GuestMachineSupported(0x8664)`（1709+，`System::Call` 运行时查找，旧系统上调用失败即视为不支持） | AMD64；或 ARM64 且支持 x64 模拟 |
| 内存 | `kernel32::GetPhysicallyInstalledSystemMemory`（KB），失败时 `GlobalMemoryStatusEx.ullTotalPhys`；`System::Int64Op` 换算 MB | ≥ 1024 MB |

**测试开关**（仅 `TEST_HOOKS` 构建）：`ABCD_FAKE_WINVER=<major.minor.build>`、`ABCD_FAKE_CPU=x86|x64|arm64|arm64-x64emu`、`ABCD_FAKE_RAM_MB=<n>`。

**Testing**: Pester 冒烟 `tests/smoke/Preflight.Tests.ps1`（11 项：放行 / 各项拒绝 / 组合 / 英文 / 静默 / 损坏包界面 + `/NCRC` + 静默）；
回归只跑同在启动阶段的 `Silent.Tests.ps1`、`Language.Tests.ps1`。

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 检查与提示全部在 NSIS；不满足时插件根本不加载 | ✅ |
| II. 稳定的插件契约 | 插件无变化 | ✅ |
| III. 零运行时依赖与体积 | 只用 NSIS 自带的插件与头文件；体积增量 < 2 KB | ✅ |
| IV. 现代化且可访问 | 原生提示框（读屏可读）；中英文 | ✅（完整性提示只有 NSIS 内置英文，见 Assumptions） |
| V. 可重复构建与自动化验证 | 冒烟测试覆盖全部拒绝路径与损坏包 | ✅ |
| VI. HiDPI | 原生提示框由系统缩放 | ✅ |
| VII. 简单优先 | 不自写校验：直接用 NSIS 的 CRC；检测用 NSIS 自带头文件 | ✅ |

注：宪章“目标平台”为 Windows 10 1809+（测试矩阵的下限）。本 feature 的拒绝门槛是 1507，比测试下限更宽；1507–1803 能运行，但不在 DPI 截图矩阵内。

## Project Structure

```text
installer/include/Preflight.nsh   # 新：DuiPreflight、DuiPreflightRamMB
installer/installer.nsi           # 改：CRCCheck force；.onInit（静默 / BASELINE）与 .onGUIInit（界面）调用 DuiPreflight
installer/lang/*.nsh              # 改：preflight.title / os / cpu / ram
tests/smoke/Preflight.Tests.ps1   # 新
```

## 研究记录

- **为何不在 `.onInit` 里统一检查**：NSIS 在 `.onInit` 返回之后才按 `$LANGUAGE` 选择语言表，`.onInit` 中的 `$(...)` 总是系统默认语言，
  `/LANG=1033` 时提示框仍是中文（已实测）。因此界面模式放到 `.onGUIInit` 开头：语言已确定、插件尚未加载、NSIS 主窗口尚未显示。
- **退出码**：`SetErrorLevel 3` + `Quit`，与“用户取消”（2）区分。
- **完整性提示的语言**：CRC 校验在加载语言表之前由安装程序壳执行，提示为内置英文，不重新编译 NSIS 无法改变。
- **单按钮消息框**：MB_OK 的按钮 ID 为 `IDCANCEL`（测试关闭提示框时投递 `WM_COMMAND 2`）。
