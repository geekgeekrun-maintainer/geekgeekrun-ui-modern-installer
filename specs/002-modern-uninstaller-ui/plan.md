# Implementation Plan: 现代化卸载向导界面

**Branch**: `claude/uninstall-page-optimization-6b6cd4` | **Date**: 2026-11-11 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/002-modern-uninstaller-ui/spec.md`

## Summary

为示例产品 “ABCD” 的 `uninstall.exe` 做三页现代化界面（确认页 → 带调查问卷的过程页 → 完成页），复用 001 的
`DuiInstaller.dll`、窗口框架与控件。NSIS 的 `Section "Uninstall"` 继续负责全部卸载动作；插件新增 5 个导出函数（契约 1.1.0）。
新增控件：矢量回收图标、标题栏渐变条、下拉框（自绘外框 + 窗口内列表）；多行输入框通过 Duilib 补丁 0003 给 `CEditUI` 增加 `multiline`。
问卷由插件通过 WinHTTP 后台线程 POST，不等待响应；卸载完成后由脚本通过 explorer 打开 `http://example.com/uninstall-survey?os=…&version=…&product=…`（`un.SurveyUrl`，2026-11-12 起）。
同时基于 001 已提交的 5 项公共修复（圆角白角、滚动条拖动 / 换行、光标、快捷键、模态循环隔离）引入本分支，
新代码不再犯这些问题（见 [research.md](research.md) R7）。

## Technical Context

**Language/Version**: 同 001：C++17（MSVC 14.44，Win32/x86 Unicode，`/MT`）、CMake 3.31、NSIS 3.13、PowerShell 7

**Primary Dependencies**: DuiLib_Ultimate @ `6c06c41`（补丁 `0001`、新增 `0002`）、GDI+、WinHTTP（系统自带，仅新增 `winhttp.lib` 链接）、doctest（测试）

**Storage**: 无；用户配置目录 `%LOCALAPPDATA%\ABCD`（演示用）；卸载日志沿用 `dui-install.log`

**Testing**: doctest（新增 `SurveyEncoder`、`ReasonIds` 纯逻辑单测）；Pester 冒烟（新增 `Uninstall.Tests.ps1`：UIA 走完三页、光标、快捷键、
POST 内容、不可达服务、配置保留 / 删除、静默卸载）；`scripts/dpi-screens.ps1` 截图

**Target Platform**: Windows 10 1809+ / Windows 11 x64（卸载器为 x86 进程）

**Project Type**: 桌面卸载器（NSIS 脚本 + 原生 C++ UI 插件）

**Performance Goals**: 双击到确认页可交互 ≤ 1.5 s；“暂不卸载”到窗口消失 ≤ 1 s；点击“下一步”到完成页 ≤ 1 s（不等网络）

**Constraints**: 单个 exe 无运行库依赖；体积增量仍在 ≤ 3 MB 预算内（本 feature 不新增位图，仅增加少量代码与皮肤 XML）；100%–250% 缩放；zh-CN / en-US

**Scale/Scope**: 3 个页面、0 个对话框；新增控件 4 个（+ 1 个 Duilib 补丁）；新增导出函数 5 个；新增 NSIS 回调 4 个

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 删除文件 / 注册表 / 快捷方式 / 配置全部在 `Section "Uninstall"`；UI 只返回“开始 / 取消、保留配置”并收集问卷。`/S` 静默不加载插件 | ✅ |
| I. （发送问卷） | 问卷是用户输入的去向，不是安装步骤；插件不写文件 / 注册表。记录在 Complexity Tracking | ✅（有说明） |
| II. 稳定的插件契约 | 只新增函数 → MINOR（1.0.0 → 1.1.0），同步 `docs/plugin-contract.md`；卸载长耗时步骤在 NSIS 工作线程，UI 线程不阻塞；`SetProgress` 任意线程 | ✅ |
| III. 零运行时依赖 / 体积 | WinHTTP 是系统 DLL；不增位图（回收图标、渐变条均矢量）；`size-report.ps1` 继续输出 | ✅ |
| IV. 现代化与可访问 | 窗口继承 001（圆角 / 阴影 / 降级）；Tab / Enter / Esc / Alt+字母；读屏名称；zh-CN + en-US；尊重“显示动画” | ✅ |
| V. 可重复构建与测试 | 仍由 `scripts/build.ps1` 一条命令构建；新增冒烟 + 单元测试；视觉变更附 DPI 截图 | ✅ |
| VI. HiDPI | 皮肤按 96 DPI 书写；新控件所有像素经 `gfx::S`；多行 EDIT 沿用 `CEditUI` 的 DPI 字体；下拉列表在窗口内绘制，与页面同一缩放；卸载器 manifest 已实测（R9） | ✅（R9 已实测通过） |
| VII. 简单优先 | 不引入 InetC 等第三方插件；不做对话框、重试 / 跳过等 spec 之外的能力 | ✅ |

**Gate 结论**: 通过。

## Project Structure

### Documentation (this feature)

```text
specs/002-modern-uninstaller-ui/
├── plan.md  research.md  data-model.md  quickstart.md  tasks.md
├── contracts/
│   ├── plugin-contract-delta.md      # 契约 1.0.0 → 1.1.0
│   ├── nsis-integration-delta.md
│   └── skin-resources-delta.md
├── assets/                            # 设计稿图1–图3
└── checklists/requirements.md
```

### Source Code (在 001 结构上的增量)

```text
installer/
├── installer.nsi                      # 增加 UninstPage、un.* 回调、重写 Section "Uninstall"（安装部分不动）
├── include/DuiUninstaller.nsh         # ${DuiUnStage} ${DuiUnProgress} 宏（静默保护）
└── lang/{English,SimpChinese}.nsh     # un.stage.* LangString

ui/
├── src/
│   ├── plugin/exports.cpp, App.{h,cpp}        # 5 个新导出；Mode；ConfirmPage / UnProgressPage / DonePage
│   ├── app/UninstallPages.cpp, Pages.h        # ConfirmPage、UninstallProgressPage、DonePage
│   ├── app/SurveyClient.{h,cpp}               # WinHTTP POST（后台线程）
│   ├── controls/UninstallControls.{h,cpp}     # RecycleIconUI、GradientBarUI、DropDownUI、MenuItemUI
│   ├── core/Survey.{h,cpp}                    # 纯逻辑：原因 id、表单编码（可单测）
│   └── app/InstallerWindow.*                  # Mode、GetSkinFile、WM_SETCURSOR、阴影圆角（公共修复）
├── skin/window_un.xml, un_confirm.xml, un_progress.xml, un_done.xml, dialogs.xml（公共修复）
└── skin/lang/{1033,2052}.xml                   # 新增键
patches/duilib/0003-edit-multiline.patch      # CEditUI multiline="true"
tests/unit/test_survey.cpp
tests/smoke/Uninstall.Tests.ps1
scripts/survey-listener.ps1
docs/plugin-contract.md                         # 同步到 1.1.0
```

**Structure Decision**: 沿用 001 的“NSIS 脚本 + 单插件 DLL”结构，不新增工程。

## Complexity Tracking

| 偏离 | 理由 | 更简单方案为何不可行 |
|------|------|----------------------|
| 插件内发起 HTTP POST（原则 I 强调 UI 只收集输入） | NSIS 无内置 POST；这是用户输入的去向而非安装步骤，且不写文件 / 注册表 | InetC 为新第三方依赖；curl 在 Win10 1809 不存在 |
| 本分支基于 001 的 `4e4f8f0`（含公共修复） | 新控件与新页面直接依赖（光标、快捷键、圆角阴影、滚动条拖动） | 重新实现同样的修复只会与 001 冲突；不动安装页逻辑 |
