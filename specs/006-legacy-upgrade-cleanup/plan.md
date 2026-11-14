# Implementation Plan: 单包多范围安装与升级前旧版本清理

**Branch**: `006-legacy-upgrade-cleanup` | **Date**: 2026-11-13 | **Spec**: [spec.md](spec.md)

## Summary

三件事，按依赖顺序：

1. **单包多范围**：`RequestExecutionLevel` 固定为 `user`；范围改为运行期变量 `$InstallScope`，默认 `user`；
   需要机器级时用 `ExecShell "runas"` **自举提权**后 `Quit`，提权后的子进程带 `/ABCDELEVATED` 标记重跑。
   删掉 `INSTALL_MODE` 这个编译期 `!define` 及其 5 处编译期分支（[installer.nsi](../../installer/installer.nsi)）。
2. **旧版本检测与清理**：新增 `installer/include/Legacy.nsh`，探测「早期安装包（electron-builder）」与
   「本安装包上一版」两类卸载记录；命中即锁定范围与安装路径，并在钩子点 2 之后、
   `dui-install.log` 打开之前静默清理（`CreateProcessW` + `WaitForSingleObject 60s` + `GetExitCodeProcess`）。
   失败**只落日志**，不弹框、不改退出码。
3. **界面增量**：插件契约 2.1.0 → 2.2.0，新增 `SetInstallPathLocked`、`SetScopeSelector`、`GetInstallScope`；
   皮肤新增锁定说明文字与范围单选行，默认不可见。

全部逻辑在 NSIS 中（原则 I）；插件只多出「显示／禁用控件」与「回传选择」。不引入任何第三方插件或运行库。

## Technical Context

**Language/Version**: NSIS 3.13（Unicode，`System` / `nsExec` 插件、`LogicLib`、`FileFunc`、`x64`、`WinVer` 头文件）；
C++17（插件增量）；PowerShell 7（测试）

**Primary Dependencies**: 无新增。提权用内建 `ExecShell "runas"`；子进程等待用 `System::Call` 调
`kernel32::CreateProcessW` / `kernel32::WaitForSingleObject` / `GetExitCodeProcess`（research R4）；
终止旧主程序用 `Exec taskkill`（R5）。启动进程一律走 `CreateProcess`，不经 shell——原因见
[`docs/engineering-rules.md`](../../docs/engineering-rules.md）。本机 NSIS 3.13 **没有** `UAC.dll`，也不使用 `MultiUser.nsh`。

**Storage**: 注册表。新增一个值 `InstallScope`（`all` / `current`），写进本次范围对应的卸载注册项（data-model §5）。

**Testing**: Pester 冒烟 `tests/smoke/LegacyUpgrade.Tests.ps1`（清理四条结局）、`tests/smoke/InstallScope.Tests.ps1`
（范围决策矩阵 + 路径锁定）；契约测试 `tests/contract`（新导出函数与版本号）。旧版本夹具用
`tests/fixtures/legacy/*.nsi` 编出的四个假卸载器（正常 / 返回 1 / 挂起 90 秒 / 文件缺失）。
`TEST_HOOKS` 构建可用 `ABCD_LEGACY_UNINST_KEY` 等环境变量把探测点指向测试蜂巢，绝不触碰真实注册项。

**Target Platform**: Windows 10 1507+（005 的既有门槛）；Windows 11。x64 / ARM64（x64 模拟）。

**Project Type**: 桌面安装器（NSIS 脚本 + C++ 插件）。

**Constraints**:
- 全新安装路径上 UAC 次数必须为 0（spec SC-001）。
- 单次旧版本清理 ≤ 60 秒（FR-027）。
- 清理失败不改变退出码、不弹框（FR-040/041）。
- 插件增量后体积预算仍 ≤ 3 MB（原则 III）；本 feature 只加 4 个控件与 3 个导出函数，预计增量 < 20 KB。

**Scale/Scope**: 1 个安装包；2 类旧版本来源；3 个新导出函数；1 个新阶段文字。

## Constitution Check

*GATE: 通过后进入 Phase 1；Phase 1 结束后复核。*

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 范围决策、提权、旧版本探测与清理全部在 NSIS；插件只增加「禁用控件 / 显示单选 / 回传选择」三个纯呈现能力 | ✅ |
| II. 稳定的插件契约 | 只新增 3 个导出函数（MINOR，2.1.0 → 2.2.0）；已有函数签名、返回值与压栈顺序不变；`docs/plugin-contract.md` 同步 | ✅ |
| III. 零运行时依赖与体积预算 | 不提权插件、不引第三方 DLL；`System`/`nsExec` 均为 NSIS 自带；体积增量预计 < 20 KB | ✅ |
| IV. 现代化且可访问 | 路径锁定与升级说明走同一套自绘控件；`accdesc` 与 `STATE_UNAVAILABLE` 补齐；文案中英双语 | ✅ |
| V. 可重复构建与自动化验证 | `build.ps1` 去掉 `-InstallMode` 后仍一键构建；新增两组冒烟 + 契约测试，覆盖 SC-001/002/005/008/009 | ✅ |
| VI. HiDPI | 新增控件用既有 `ScaledImage` / 字体档位；100%–250% 复用现有布局机制 | ✅（需补 100/150/200/250 截图） |
| VII. 简单优先 | 提权用内建 `ExecShell`，不引 `UAC.dll` / `MultiUser.nsh`；旧版本来源用两张可配置表而不是通用扫描器 | ✅ |

**Phase 1 设计后复核**：`research.md`（R1–R11）、`data-model.md`、三份契约与 `quickstart.md` 完成后重跑一次，
七条原则结论不变。唯一的实现层新增依赖是 `CreateProcessW` / `WaitForSingleObject` / `GetExitCodeProcess`
（全部经 `System::Call` 调用 **系统 API**，不引入 DLL），原则 III 仍满足。

**对既有 feature 的契约修订（必须记录，不算违规）**

| 项目 | 原约定 | 修订后 | 依据 |
|------|--------|--------|------|
| 默认安装范围 | 001 Assumptions：「产品安装为所有用户模式，启动时即请求管理员权限」 | 默认**当前用户**，零提权；机器级按需自举 | spec FR-002，澄清第三轮 |
| 构建产物 | `build.ps1 -InstallMode machine\|user` → `setup.exe` / `setup-user.exe` | 单包 `setup.exe` | spec FR-001 |
| 钩子上下文 `install_mode` | 编译期常量 | 运行期取值，语义不变（`user` / `machine`） | docs/hooks.md 已按此描述 |

## Project Structure

### Documentation (this feature)

```text
specs/006-legacy-upgrade-cleanup/
├── plan.md                        # 本文件
├── spec.md
├── research.md                    # Phase 0：R1–R11
├── data-model.md                  # Phase 1
├── quickstart.md                  # Phase 1
├── contracts/
│   ├── nsis-integration-delta.md  # 构建定义 / 节内插入点 / 回调 / 退出码
│   ├── install-scope.md           # 对部署方与测试方可见的范围契约
│   └── plugin-contract-delta.md   # 插件 2.2.0
├── checklists/requirements.md
└── tasks.md                       # /speckit-tasks 产出
```

### Source Code (repository root)

```text
installer/
├── installer.nsi                  # 改：去掉 INSTALL_MODE 分支；.onInit 调 DuiScopeInit；Section 插入清理阶段；
│                                  #     .onInstFailed 的旧版本提示；un.onInit 读范围
├── include/
│   ├── InstallScope.nsh           # 新：范围解析、自举提权、范围持久化、卸载侧读回、锁定路径校验
│   ├── Legacy.nsh                 # 新：探测、终止主程序、执行旧卸载器（超时 + 退出码）、结果落日志
│   ├── DuiInstaller.nsh           # 不改（阶段/文件宏已够用）
│   └── Preflight.nsh              # 不改
├── lang/
│   ├── English.nsh                # 改：stage.legacy / legacy.note / path.locked / scope.* / err.*
│   └── SimpChinese.nsh            # 改：同上
└── hooks/                         # 不改（钩子点位与语义不变）

ui/
├── src/plugin/exports.cpp         # 改：3 个新导出
├── src/plugin/App.{h,cpp}         # 改：保存锁定状态、范围选择
├── src/app/WelcomePage.{h,cpp}    # 改：锁定 edit/browse；范围单选；GetInstallScope
├── src/app/InstallerWindow.{h,cpp}# 改：转发控件查找
└── skin/
    ├── welcome.xml                # 改：lbl_path_locked / scope_row / radio_scope_*
    └── lang/{1033,2052}.xml       # 改：scope.all / scope.current

scripts/
├── build.ps1                      # 改：移除 -InstallMode，输出名去掉 -user
└── smoke 相关脚本                 # 不改

tests/
├── fixtures/legacy/               # 三个夹具 .nsi + 一个「指向不存在路径」的记录（无法编造，靠注册项构造）
│   ├── uninstall-ok.nsi           # 假旧卸载器：删自己的键 + 写标记文件，exit 0
│   ├── uninstall-fail.nsi         # exit 1
│   └── uninstall-hang.nsi         # Sleep 90000
├── contract/scope.nsi             # 新：三个导出函数的契约驱动
├── smoke/LegacyUpgrade.Tests.ps1  # 新
├── smoke/InstallScope.Tests.ps1   # 新
└── smoke/helpers/Smoke.psm1       # 改：Get-TestInstaller 文件名、范围相关辅助函数

docs/
├── plugin-contract.md             # 改：2.2.0 增量
└── hooks.md                       # 改：install_mode 说明改为运行期；钩子点 2 的状态补一句「旧版本仍在」
```

**Structure Decision**: 沿用单一 NSIS 项目结构。两个新头文件按职责切分：`InstallScope.nsh` 管「我是谁、要不要提权、
范围写在哪」，`Legacy.nsh` 管「旧版本在哪、怎么清、清得怎么样」。二者互不引用，`installer.nsi` 负责编排。

## 关键顺序与不变量

```text
.onInit
  → DuiScopeInit：
      1. 提权状态检测（IsUserAnAdmin / /ABCDELEVATED）
      2. 若 showUi 或需 machine 且未提权 → ExecShell runas + Quit
      3. DuiLegacyDetect（HKLM 优先）
      4. 决定 $InstallScope（旧版本 > 参数 > 默认 user）
      5. DuiScopeApply（SetShellVarContext / SetRegView / 默认 $INSTDIR）
  → DuiPreflight（005 的检查，顺序不变）

WelcomeCreate
  → SetInstallPathLocked（命中旧版本时）
  → SetScopeSelector（未命中旧版本且 showUi 时）
  → ShowWelcome
  → GetInstallScope（未命中旧版本时覆盖 $InstallScope）

Section "Install"
  → hook 1（静默）/ 钩子点 2        ← 旧版本此时仍完整
  → stage.prepare
  → ${If} $LegacyFound == "1"        ← 无旧版本时不新增阶段（FR-044 / SC-004）
      stage.legacy → DuiLegacyCleanup ← 失败只进 $LegacyLog
    ${EndIf}
  → 重算 $CreatedInstDir
  → FileOpen dui-install.log → 写入 $LegacyLog
  → stage.extract → …（其余不变）
```

**不变量**

- 用户点击「开始安装」之前，磁盘与注册表对旧版本**零写入**（FR-011，spec SC-007）。
- 清理失败绝不 `Abort`、绝不 `SetErrorLevel`（FR-040/041）；**提权被拒**是另一条路径，走 `Abort` + 退出码 4（FR-004），两者不得混用。
- `$InstallScope` 一旦在 `.onInit` 定下，除「用户在选择界面改范围」外不再改变。
- 路径被锁定且校验不通过时**无退路**：`.onInit` 里调用**新增的** `DuiValidateLockedPath`（只读检查 + 父目录写探针），
  结果非 `ok` 就用原生提示框 `$(err.pathlocked)` + 具体原因，`SetErrorLevel 5` + `Quit`；旧版本保持原样（FR-032）。
  **不能复用 `DuiValidate`**：它会往 `$INSTDIR`（升级时即旧安装目录）写 `.dui-write-probe`，违反 FR-011；
  且它把非空目录判成 `nonempty`，升级目标天然非空，照搬会让所有同目录升级直接退出。
  放在 `.onInit` 而不是欢迎页之后，是因为路径不可改，让用户白填一遍协议毫无意义，也避免给插件契约再加一个返回值。

## Complexity Tracking

无违反原则的项。以下两条是**范围外延的成本**，记录以便评审：

| 项 | 为什么需要 | 更简单的替代为何不可行 |
|----|-----------|----------------------|
| 自举提权（重新以管理员启动自身） | 单包要覆盖两种范围，而 manifest 只能有一个执行级别 | 双包方案已在 spec 第三轮澄清中否决（范围不匹配无解） |
| 插件新增 3 个导出函数 | 路径锁定与范围选择必须由自绘界面呈现（原则 IV） | 用原生 `nsDialogs` 页会破坏既有视觉一致性；改 `ShowWelcome` 返回值顺序是 MAJOR |
