# Implementation Plan: 构建目录随访问路径自适应与配置读取编码

**Branch**: `geekgeekrun` | **Date**: 2026-11-28 | **Spec**: [spec.md](spec.md)

## Summary

- 新增 `scripts/lib/BuildEnv.ps1`：`Get-NormalizedRepoPath`、`Get-PathFingerprint`、
  `Get-CMakeCacheRoot`、`Resolve-BuildDirForPath`、`Read-Utf8Text`，由 `scripts/build.ps1` dot-source。
- `scripts/build.ps1`：`$buildDir` 计算后调用 `Resolve-BuildDirForPath`；`-ProductConfig` 读取改走
  `Read-Utf8Text` + `ConvertFrom-Json`。
- `scripts/check-assets.ps1`、`scripts/verify-manifest.ps1`：`Get-Content -Raw` 补 `-Encoding utf8`。
- 新增 `tests/contract/BuildEnv.Tests.ps1`（pwsh 宿主、Pester 6）；编码用例跨进程到
  `powershell.exe -NoProfile`（5.1）执行。

## 换位算法（D1）

1. `$buildDir = build\<preset>`；若 `$buildDir\CMakeCache.txt` 存在，读出 `CMAKE_HOME_DIRECTORY`。
2. 规范化（小写、正反斜杠统一、去尾斜杠）后与当前仓库根比较：
   - 一致 → 原样使用；
   - 不一致 → `Move-Item $buildDir "build\<preset>@<hash8(记录的根)>"`，重名追加 `-<yyyyMMdd-HHmmss>`。
3. 停放后检查 `build\<preset>@<hash8(当前根)>`：存在则换回 `$buildDir`（复用热缓存）；否则配置新缓存。
4. 每次停放/换回打印一行；缓存缺失/无法解析按"无缓存"继续，改名被占用按硬错误中止。

**D2（按路径指纹常驻目录）不复用**：换机后 `build\win32-release` 会消失，破坏 `scripts/test.ps1` 的
陈旧判定、契约测试与 `docs/engineering-rules.md` 里的路径引用（违反 FR-001）。

## Technical Context

**Language/Version**: PowerShell 5.1（产品侧调用方现状：`build-nsis-installer.ps1` 在 5.1 里 `& $demoBuild`）
与 PowerShell 7.x（README 声明）。脚本 MUST 不用仅 7 可用的语法（现有 `build.ps1` 已满足）。

**Testing**: Pester 6.2（pwsh）；编码用例必须落到 `powershell.exe` 5.1 子进程，pwsh 宿主无法复现该缺陷。

**Target Platform**: Windows；目录改名在同一卷内完成，不涉及跨卷移动。

## Constitution Check

| 原则 | 检查项 | 结论 |
|------|--------|------|
| I. 安装逻辑与界面分离 | 只改构建脚本，不碰 NSIS / Duilib | ✅ |
| II. 稳定的插件契约 | 无导出、无 dll 变化 | ✅ |
| III. 零运行时依赖与体积预算 | 辅助脚本不进产物；安装包体积不变 | ✅ |
| IV. 可访问性 | 不涉及 | ✅ |
| V. 可重复构建与自动化验证 | 换机/换访问路径无需人工换位；契约用例覆盖 | ✅ |
| VI. HiDPI | 不涉及 | ✅ |
| VII. 简单优先 | 停放 + 换回两个动作，不引入常驻多目录 | ✅ |

## Risks

- 停放目录按访问路径累积：每台机器最多一个 `@<hash8>`，重名再加时间戳；清理需人工，写进工程约定。
- 规范化只处理大小写与斜杠。8.3 短路径、junction、`\\?\` 前缀不识别，按"另一台机器"处理（多一次构建）。
- 改名期间另一份构建正在写同一目录 → `Move-Item` 失败，按硬错误中止，不产生两份并写的缓存。
- 缺少 PowerShell 5.1 的机器上编码用例 skip，回归可能漏检；验证记录须写明本机 5.1 已实跑。
- `-Encoding utf8` 在 5.1 下对有无 BOM 的 UTF-8 都正确；不复用 `[IO.File]::ReadAllText` 的默认编码行为。

## Migration Plan

- 既有 `build\win32-release` 无需迁移：记录路径与当前根一致则原样复用，不一致则自动停放。
- 2026-11-28 手工建的两份缓存（`win32-release` 与 `win32-release.devbox-bak-20261128-1745`）不会被自动
  识别：首次在新路径构建时生成新的 `@<hash8>` 缓存；想复用旧缓存，可把手工目录改名为
  `build\win32-release@<hash8>`（hash8 由 `Get-PathFingerprint` 计算）。确认无用后可直接删除。
