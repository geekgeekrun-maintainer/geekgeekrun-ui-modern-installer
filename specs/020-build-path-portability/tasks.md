# Tasks: 构建目录随访问路径自适应与配置读取编码

**Input**: Design documents from `specs/020-build-path-portability/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 构建脚本

- [x] T001 新增 `scripts/lib/BuildEnv.ps1`：`Get-NormalizedRepoPath`、`Get-PathFingerprint`、
      `Get-CMakeCacheRoot`、`Resolve-BuildDirForPath`、`Read-Utf8Text`（不依赖 CMake、可在任意目录调用）
- [x] T002 `scripts/build.ps1`：`$buildDir` 计算后调用 `Resolve-BuildDirForPath`；`-ProductConfig`
      读取改走 `Read-Utf8Text`；打印停放/换回记录
- [x] T003 `scripts/check-assets.ps1`、`scripts/verify-manifest.ps1`：`Get-Content -Raw` 补 `-Encoding utf8`

## Phase 2: 测试

- [x] T004 `tests/contract/BuildEnv.Tests.ps1`：无缓存 / 记录一致 / 记录不一致（停放） / 换回热缓存 /
      `@hash8` 重名加时间戳 / `CMakeCache.txt` 损坏按无缓存处理（每个用例用独立临时目录）
- [x] T005 编码用例：`powershell.exe -NoProfile` 子进程读取含中文、无 BOM 的 JSON 与 XML；系统缺少 5.1 时
      `Set-ItResult -Skipped` 并打印原因（MUST NOT 静默通过）
- [x] T006 反向验证：先在未修复脚本上跑 T004/T005 确认变红，再落实现；记录两侧输出

## Phase 3: 文档与验证

- [x] T007 `docs/engineering-rules.md` 增一条：构建缓存随访问路径停放/换回，`@<hash8>` 目录的清理方式
- [x] T008 `.specify/feature.json`、`CLAUDE.md` 指向 020；README 环境要求补一句 5.1 可用性
- [x] T009 验证：`Invoke-Pester tests/contract/BuildEnv.Tests.ps1` 全绿；`scripts/build.ps1 -InstallerOnly`
      冒烟；在两个访问路径各跑一次 configure 观察停放/复用；记录产物 SHA-256

## 验证记录

- 2026-11-28，宿主机 `D:\repos\nsis-modern-ui-demo`。

  **反向验证（先红）**
  - 未修复时三处读取无编码：`scripts/build.ps1:174`、`scripts/check-assets.ps1:14`、
    `scripts/verify-manifest.ps1:13`；Windows PowerShell 5.1 以默认 ANSI 读含「！？」的 BOM-less JSON，
    在 `ConvertFrom-Json` 抛 `ArgumentException`。
  - 把 `Resolve-BuildDirForPath` 的停放分支临时改成 `$false`：`parks a cache …` 与
    `parks and restores in one call …` 两例失败。
  - 把 `build.ps1` 的配置读取临时退回 `Get-Content … -Raw`：`reads every file with an explicit
    encoding …` 失败并指到 `scripts/build.ps1:181`。

  **修复后（后绿）**
  - `Invoke-Pester tests/contract/BuildEnv.Tests.ps1`：11/11 通过（含两条在 `powershell.exe` 5.1
    子进程里执行的编码用例）。
  - 双路径 configure，用 `subst P: D:\repos` 模拟 devbox 的 `Y:`：
    - 从 `P:\nsis-modern-ui-demo` 构建 → `parked build dir configured for 'D:/repos/…' at
      '…\build\win32-release@764e65cd'`，按 `P:` 配置新缓存，产出 `dist\smoke-020-alias.exe`（2.01 MB）；
    - 回到 `D:\…` 跑 `-InstallerOnly` → `parked … 'P:/nsis-modern-ui-demo' at '…@e280490e'` 与
      `restored … '…@764e65cd' -> '…\build\win32-release'`，产出 `dist\smoke-020-back.exe`（3.44 MB）。
  - devbox 实机验证（`Y:\nsis-modern-ui-demo`，HEAD `7f54411`）：`parked … 'D:/repos/…' at
    '…@764e65cd'` + `restored … '…@4cf7ac71' -> '…\build\win32-release'`；configure 0.5s 直接复用
    缓存（未重新探测编译器），增量构建产出 `dist\smoke-020-devbox.exe`（2.01 MB）。随后在宿主机跑
    一次 `-InstallerOnly`，把 `@4cf7ac71` 停放、`@764e65cd` 换回，两边状态复原。
  - 清理：两个 smoke 产物与 `P:` 缓存已删除；devbox 的手工备份
    `win32-release.devbox-bak-20261128-1745` 改名为 `build\win32-release@4cf7ac71`
    （`Get-PathFingerprint 'Y:\nsis-modern-ui-demo'`），devbox 下次构建可直接换回热缓存。
  - 偏离说明：plan 写的是给 `check-assets.ps1` / `verify-manifest.ps1` 补 `-Encoding utf8`，实现改为
    dot-source `scripts/lib/BuildEnv.ps1` 并调用 `Read-Utf8Text`，与 `build.ps1` 同一条路径，便于用例覆盖。

  **未验证**
  - `InstallPreclean` 等既有冒烟套件未重跑（本次未改安装器 NSIS/插件代码）；
  - 5.1 缺失时的 skip 分支未实跑（本机 5.1 存在）。
