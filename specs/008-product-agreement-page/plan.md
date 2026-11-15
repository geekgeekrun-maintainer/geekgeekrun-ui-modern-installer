# Implementation Plan: 产品协议页由外部构建注入

**Branch**: `geekgeekrun` | **Date**: 2026-11-15 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/008-product-agreement-page/spec.md`

## Summary

把 `agreement/` 从「仓库内维护的示例条款」变成「构建时注入的产物」：`build.ps1` 新增
`-AgreementPage`，经 CMake 缓存变量传给 `pack-skin.ps1`，后者用外部目录整体替换皮肤里的
`agreement/`。插件在显示协议前把该目录全部写到 `$PLUGINSDIR\agreement\`，导航到
`page.html#/term-of-use`；`page.html` 仍走现有占位符替换，但语言正文片段改为可选。
NSIS 在非静默安装、用户同意且安装成功后写
`$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag`；静默安装不写。

技术路线沿用 004 的协议窗口（WebView2 + IE 兜底、插件契约 2.1.0 不变），只改页面来源与落盘方式。

## Technical Context

**Language/Version**: C++17（MSVC，Win32/x86，/MT）；PowerShell 7；NSIS 3.13

**Primary Dependencies**: DuiLib_Ultimate（zip 访问：`GetZipItem` / `UnzipItem`）、WebView2、mshtml

**Storage**: `$PLUGINSDIR\agreement\**`（安装器退出时随 `$PLUGINSDIR` 清理）；
`$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag`（内容 `${PRODUCT_VERSION}`）

**Testing**: doctest（占位符替换）；Pester 冒烟（Agreement.Tests.ps1 扩展：外部页面标记、
两种后端、同意后标志文件、静默不创建）；现有 `test.ps1` 全量

**Target Platform**: Windows 10 1809+ / Windows 11 x64

**Constraints**: 单 exe、离线、IE11 兼容；插件契约不变；demo 构建（无外部页面）保持通过

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 标志文件由 NSIS 在安装成功路径写入；UI 仍只负责收集同意 | ✅ |
| II. 稳定的插件契约 | `checkAgreement()` 与 `ShowWelcome` 语义不变，无版本变更 | ✅ |
| III. 零运行时依赖与体积 | 页面资源随皮肤 zip 进入 exe；不新增 DLL | ✅ |
| IV. 现代化且可访问 | 沿用 004 的窗口、键盘与高亮/toast 行为 | ✅ |
| V. 可重复构建与自动化验证 | `-AgreementPage` 显式传入；冒烟覆盖两种后端与标志文件 | ✅ |
| VI. HiDPI | 页面缩放沿用 004 的 WebPane 机制 | ✅ |
| VII. 简单优先 | 只新增一个构建参数与目录落盘；不引入打包器 | ✅ |

## Project Structure

```text
scripts/build.ps1                  # 新增 -AgreementPage，传给 CMake
scripts/pack-skin.ps1              # 新增 -AgreementPage：覆盖 agreement/
ui/CMakeLists.txt                  # 新增 AGREEMENT_PAGE 缓存变量 + 依赖
ui/src/app/SkinResources.{h,cpp}   # 新增按前缀枚举 zip 条目
ui/src/app/AgreementWindow.cpp     # 落盘 agreement/、可选正文、URL 带 hash、清理目录
installer/installer.nsi            # 同意且成功安装后写首次运行标志；静默不写
tests/smoke/Agreement.Tests.ps1    # 外部页面标记、标志文件、静默
tests/smoke/helpers/Smoke.psm1     # 需要时补断言辅助
```

**Structure Decision**: 不新增 C++ 文件；页面落盘逻辑放进现有 `AgreementWindow`，zip 枚举放进
`SkinResources`。

## Decisions

### D1：`-AgreementPage` 传「page.html 路径」，目录即资源根
`pack-skin.ps1` 取 `Split-Path -Parent`，递归加入皮肤 `agreement/`，并跳过仓库内的
`agreement/*`。CMake 用 `AGREEMENT_PAGE` 缓存变量记录，`build.ps1` 配置时传
`-DAGREEMENT_PAGE=...`；目录内所有文件加入 `DEPENDS`，页面更新会重新打包皮肤。
**拒绝**：让 NSIS 仓库继续保存一份拷贝（双份维护，回到问题原点）。

### D2：插件枚举并落盘整个 `agreement/`
`SkinResources` 新增 `ReadEntries(prefix, out)`，用 `GetZipItem(hz, -1)` 取条目数后逐条读取。
`AgreementWindow::WritePage` 建 `$PLUGINSDIR\agreement\`，`page.html` 做占位符替换后写 UTF-8，
其它文件按字节原样写。这样页面可以带任意数量的 JS/CSS，不必把 Vite 产物强行内联。
**拒绝**：单文件内联（Vite legacy 分支的 SystemJS 产物无法可靠内联）。

### D3：URL 追加 `#/term-of-use`
页面路由由产品包定义；安装器显式带 hash，避免依赖产品包的根重定向。demo 旧页面忽略 hash，
行为不变。

### D4：标志文件写在「安装成功」之后，而不是点击同意当下
在 `ShowWelcome` 返回 `next` 后记录 `$AgreementAccepted`，安装 Section 成功收尾时
`${IfNot} ${Silent}` 且标记为 1 才写文件。静默安装不经过 `ShowWelcome`，天然不写；安装失败
回滚时也走不到写入点，满足 FR-010。
**拒绝**：点击同意时立刻写（安装失败会留下「已同意」状态）。

## Risks / Trade-offs

- **页面体积**：Vue 2 + legacy polyfill 约 190 KB（未压缩），LZMA 后远低于 004 的体积预算。
- **IE11 兜底**：本机不能直接跑 IE11；由页面构建的 ES5 断言 + 安装器 IE 后端冒烟兜住，
  Windows 实跑前不算完成。
- **$PROFILE 语义**：机器级安装提权时写的是提权账户的主目录；与现有 `InstalledFlag` 一致，
  本次不改。

## Migration Plan

1. 合并 geekgeekrun 的 landing-page 包。
2. 本仓库合并 `-AgreementPage` 与落盘/标志文件改动；`geekgeekrun` 分支的打包脚本开始传参。
3. 回滚：打包脚本去掉 `-AgreementPage`，安装器回到仓库内示例协议；应用首启仍可独立工作。
