# Implementation Plan: 安装、重装、卸载前的运行中产品检查

**Branch**: `007-running-app-check`（回填：功能已在 `master` 上实现，commit `45d90f7`） | **Date**: 2026-11-14 | **Spec**: [spec.md](spec.md)

## Summary

产品运行中安装、重装或卸载时，安装程序不能开始替换 / 删除 `abcd.exe`，否则会写到一半失败。做法：

1. **检测**：新增 `DuiInstaller::IsProductRunning`（按映像名 + 当前 Windows 会话判断），安装脚本与对话框轮询共用
   同一个探测（[installer/include/RunningApp.nsh](../../installer/include/RunningApp.nsh)）。
2. **交互**：插件新增 `ShowRunningApp`，在安装器自己的窗口里弹出模态对话框（取消、终止进程、关闭程序、重试；
   重试为默认按钮），每秒轮询，产品退出即自动关闭。按钮动作通过 `running_quit` / `running_kill` 回调交给
   NSIS 执行——插件仍然不直接操作安装逻辑（原则 I）。
3. **静默**：`.onInit` / `un.onInit` 里先请产品优雅退出，再 `taskkill`、再 `/F`；仍不能停止则以退出码 6 结束，
   此时尚未写入任何文件。

插件契约 2.2.0 → 2.3.0（只新增）。演示产品补上 `--installer-request-quit` 作为优雅退出的参考实现。

## Technical Context

**Language/Version**: NSIS 3.13（Unicode，`LogicLib`）；C++17（插件增量）；PowerShell 7 + Pester 6（测试）

**Primary Dependencies**: 无新增。探测用 `kernel32!CreateToolhelp32Snapshot` / `Process32*W` / `ProcessIdToSessionId`；
停止产品用 `Exec`（CreateProcess，未经 shell，见 [docs/engineering-rules.md](../../docs/engineering-rules.md)）调用
`taskkill.exe`。对话框轮询用窗口 `WM_TIMER`，不引入线程或定时器库。

**Storage**: 无。运行中检查不读写注册表；退出码 6 由 `SetErrorLevel` + `Quit` 传给调用方。

**Testing**: 契约测试 `tests/contract/running.nsi`（`IsProductRunning` / `ShowRunningApp` / 版本号 2.3.0）；
冒烟测试 `tests/smoke/RunningApp.Tests.ps1`（安装三条、静默三条、卸载一条，UIA 驱动真实窗口）。
测试构建用 `--ignore-installer-request-quit` 让演示产品拒绝优雅退出，覆盖 `/F` 兜底。

**Target Platform**: Windows 10 1507+ / Windows 11（005 的既有门槛）；x64 / ARM64（x64 模拟）。

**Project Type**: 桌面安装器（NSIS 脚本 + C++ 插件）。

**Constraints**:
- 产品退出后对话框 MUST 在 1 次轮询（约 1 s）内自动关闭（FR-005 / SC-002）。
- 静默运行 MUST NOT 显示任何界面；无法停止时退出码 6，且不写入任何文件（FR-009 / FR-010）。
- 停止产品 MUST 先优雅退出，再关窗口，最后才强制结束（FR-006 / FR-009）。
- 启动进程 MUST 走 `CreateProcess`（`Exec`），MUST NOT 用 `ExecShell` / `ShellExecuteEx`。
- 插件增量后体积预算仍 ≤ 3 MB（原则 III）；本 feature 只加 2 个导出、1 个对话框与约 150 行脚本。

**Scale/Scope**: 1 个安装包；2 个新导出函数；2 个新回调；1 个 4 按钮对话框；安装 / 卸载两条流程各 2 个检查点。

## Constitution Check

*GATE: 通过后进入 Phase 1；Phase 1 结束后复核。*

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 探测、停止产品、退出码全部在 NSIS；插件只负责「显示对话框 / 轮询 / 把按钮点击回调给 NSIS」，不调用 `taskkill`、不改安装状态 | ✅ |
| II. 稳定的插件契约 | 只新增 2 个导出与 2 个回调（MINOR，2.2.0 → 2.3.0）；已有函数签名与返回值不变；`docs/plugin-contract.md` 同步 | ✅ |
| III. 零运行时依赖与体积预算 | 不引第三方库；toolhelp / taskkill 均为系统自带；预计增量 < 10 KB | ✅ |
| IV. 现代化且可访问 | 运行中对话框复用安装器同一套 DuiLib 覆盖层，焦点、读屏名称、回车 / Esc 行为与其他对话框一致；文案中英双语，`{product}` 替换为产品名 | ✅ |
| V. 可重复构建与自动化验证 | `build.ps1` 一键构建；新增契约测试与 7 条冒烟用例，覆盖 SC-001–SC-003 | ✅ |
| VI. HiDPI | 沿用既有 `DialogSpec` 布局：皮肤尺寸按 96 DPI 书写，卡片宽度按按钮数调整；无新增位图 | ✅（需补 DPI 截图，见 Complexity Tracking） |
| VII. 简单优先 | 复用现有模态对话框机制（`DialogSpec` + `WM_TIMER`），不引入线程、WinEventHook 或轮询库；探测只认映像名 | ✅ |

**Phase 1 设计后复核**：`research.md`（R1–R7）、`data-model.md`、两份契约与 `quickstart.md` 完成后重跑一次，
七条原则结论不变。唯一新增的系统调用是 toolhelp 快照（只读），不引入 DLL。

**对既有 feature 的契约修订（必须记录，不算违规）**

| 项目 | 原约定 | 修订后 | 依据 |
|------|--------|--------|------|
| 安装开始时机 | 001：`开始安装` 后即进入钩子点 1 与 `stage.prepare` | 交互与静默运行都先过运行中检查；失败时不进入钩子点 1 | spec FR-001 / FR-010 |
| 退出码 | 0 / 1 / 3 / 4 / 5 | 新增 6 = 产品正在运行且无法停止（静默） | spec FR-010 |
| 演示产品关闭行为 | `WM_CLOSE` 被忽略（窗口一直开着） | `WM_CLOSE` 走默认处理，窗口销毁、进程退出 | 优雅退出需要 |

## Project Structure

### Documentation (this feature)

```text
specs/007-running-app-check/
├── plan.md                        # 本文件
├── spec.md
├── research.md                    # Phase 0：R1–R7
├── data-model.md                  # Phase 1
├── quickstart.md                  # Phase 1
├── contracts/
│   ├── plugin-contract-delta.md   # 插件 2.3.0
│   └── nsis-integration-delta.md  # 宏、插入点、回调、退出码
├── checklists/requirements.md
└── tasks.md                       # /speckit-tasks 产出
```

### Source Code (repository root)

```text
installer/
├── installer.nsi                  # 改：.onInit / un.onInit 静默检查；.onGUIInit / un.onGUIInit 注册回调；
│                                  #     WelcomeCreate、Section "Install"、un.ConfirmCreate、Section "Uninstall" 插入提示
├── include/
│   └── RunningApp.nsh             # 新：探测、静默停止、确保停止、交互提示四个宏
├── lang/                          # 不改（对话框文案在 skin/lang）
└── hooks/                         # 不改

ui/
├── src/plugin/
│   ├── exports.cpp                # 改：IsProductRunning / ShowRunningApp，版本号 2.3.0
│   ├── App.{h,cpp}                # 改：IsImageRunning 探测；ShowRunningApp 组对话框；两个回调地址
│   └── DuiInstaller.def           # 改：导出两个新函数
├── src/app/
│   ├── InstallerWindow.{h,cpp}    # 改：DialogSpec 增加 poll / onButton；WM_TIMER 轮询；第 4 个按钮；SetDialogBody
│   └── ...                        # 不改
└── skin/
    ├── dialogs.xml                # 改：dlg_btn_3
    ├── welcome.xml                # 不改
    └── lang/{1033,2052}.xml       # 改：product.running.* / running.btn.*

demo-app/main.cpp                  # 改：--installer-request-quit 投递 WM_CLOSE；WM_CLOSE 走默认处理

scripts/build.ps1                  # 改：演示 payload 定义 PRODUCT_QUIT_ARGS

tests/
├── contract/running.nsi           # 新：2 个导出 + 版本号
├── contract/Contract.Tests.ps1    # 改：2.3.0 断言与 running 用例
└── smoke/RunningApp.Tests.ps1     # 新：安装 3 条、静默 3 条、卸载 1 条

docs/plugin-contract.md            # 改：v2.3.0 小节、回调表、退出码 6
```

**Structure Decision**: 沿用单一 NSIS 项目结构。运行中逻辑集中在一个头文件 `RunningApp.nsh` 中，由 `installer.nsi`
在四个检查点插入；插件侧只加「探测 / 显示 / 回调」三件事，不新增页面或窗口。

## 关键顺序与不变量

```text
交互安装
  .onGUIInit → RegisterCallback running_quit / running_kill
  WelcomeCreate → 校验路径（既有）→ DuiRunningAppPrompt
        ShowRunningApp(exe)
          → 对话框打开，SetTimer(1 s)
          → 关闭程序 / 终止进程：onButton 调 NSIS 回调，返回 false（对话框不关）
          → 轮询看到产品退出 → DialogClosedByPoll → 返回 gone
          → 取消 / Esc / 关闭按钮 → 返回 cancel → DuiInstaller::Close + Quit
        gone → Sleep 500 → 再探测（防重启 / 等映像释放）→ 仍运行则再弹
  Section "Install" → 开始写入前再 DuiRunningAppPrompt（欢迎页停留期间可能被重新启动）

静默安装
  .onInit → DuiRunningAppEnsureSilent
        探测 → 优雅退出 → taskkill → Sleep 2000 → 探测 → /F → Sleep 1000 → 探测
        仍运行 → SetErrorLevel 6 + Quit（尚未写任何文件）

卸载
  un.onInit（静默）/ un.ConfirmCreate + Section "Uninstall"（交互）走同一组宏与回调
```

**不变量**

- 检查点之前 `$INSTDIR`、注册表、快捷方式零写入；「取消」路径 MUST NOT 改动任何已安装内容。
- 对话框的按钮点击只负责「发起动作」；关闭时机只由轮询（或重试时已退出）决定，避免 NSIS 执行期间界面提前关闭。
- `IsProductRunning` 与对话框轮询使用同一函数（`IsImageRunning`），两者对「正在运行」的定义不会分叉。
- 静默路径不能显示 UI：`ShowRunningApp` 在静默运行时立即返回 `cancel`，脚本根本不会调用它。
- 停止产品顺序固定：优雅退出 → `taskkill`（无 `/F`）→ `taskkill /F`；不得反过来。

## Complexity Tracking

| 项 | 为什么需要 | 更简单的替代为何不可行 |
|----|-----------|----------------------|
| 在 `master` 上回填规格（未建 `007-running-app-check` 分支） | 功能先实现并已提交（`45d90f7`），回填发生在实现之后 | 现在另建分支只会把规格文档与实现分开，历史更难读；Constitution 的「独立分支」要求在此次回填中作为已知偏离记录 |
| 插件新增 2 个导出 + 2 个回调 | 自绘对话框必须由插件显示；停止产品必须由 NSIS 执行（原则 I） | 用原生 MessageBox/nsDialogs 会破坏视觉一致性与可访问性；让插件直接 `taskkill` 违反原则 I |
| 轮询用 `WM_TIMER` 而不是后台线程 | 模态 `ShowDialog` 阻塞在 `modal::Run` 的消息循环里，需要在同一循环中定时检查 | 新建线程回调 UI 需跨线程封送，复杂度远高于一个 1 s 定时器 |
| `Sleep 500`（交互）/ 2000 + 1000（静默） | Windows 释放进程映像需要时间，立即替换 `abcd.exe` 会触发 NSIS 写文件错误 | 不做等待会在冒烟测试中偶发失败；用「再探测」而非固定长等待，产品已退出时最多多等 0.5 s |
| DPI 截图未在回填时补齐 | 功能实现时未按门禁截图（100/150/200/250 + 跨显示器拖动） | 记为后续手工验证项（quickstart 中列出），不阻塞规格回填 |
