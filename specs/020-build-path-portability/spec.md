# Feature Specification: 构建目录随访问路径自适应与配置读取编码

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-28

**Status**: Draft

**Input**: User description: "在 nsis-modern-ui-demo 修复打包时暴露的构建脚本问题：CMake 缓存随访问路径漂移、配置读取未指定编码"

## Context

同一份 checkout 会被两种绝对路径访问：宿主机是 `D:\repos\nsis-modern-ui-demo`，devbox 通过 SMB
映射是 `Y:\nsis-modern-ui-demo`。两者共用 `build\win32-release`，而 CMake 在 configure 时把源码目录
写进 `CMakeCache.txt`（`CMAKE_HOME_DIRECTORY`）；换一条路径再构建就会以
"CMakeCache.txt directory ... is different" 中止，目前只能手工把缓存目录改名再切回来（2026-11-28 打产品包
时就做过一次手工换位，见 `build\win32-release.devbox-bak-20261128-1745`）。

另一处是 `Get-Content -Raw | ConvertFrom-Json` 没有指定编码：Windows PowerShell 5.1 按 ANSI 解码无 BOM
的 UTF-8 文件，产品配置里一旦出现中文（`"BOSS 炸弹…"`）就在 `ConvertFrom-Json` 处抛 `ArgumentException`，
报错只是一段乱码 JSON，看不出是编码问题。

## Requirements

- **FR-001**: 规范构建目录 MUST 保持 `build\<preset>`。`scripts/test.ps1` 的陈旧判定、契约测试与
  `docs/engineering-rules.md` 都直接引用 `build\win32-release\ui\Release\DuiInstaller.dll`，该路径不得漂移。
- **FR-002**: `scripts/build.ps1` 在 CMake configure 之前 MUST 读取 `build\<preset>\CMakeCache.txt` 的
  `CMAKE_HOME_DIRECTORY`，与当前仓库根做规范化比较（大小写不敏感、正反斜杠等价）；不一致时 MUST 先把该
  目录整体改名为 `build\<preset>@<hash8>`，再在规范位置配置新缓存。
- **FR-003**: `hash8` MUST 是被停放缓存所记录的那个根路径规范化后的 SHA-256 前 8 位十六进制。该停放目录
  已存在时 MUST 追加 `-<yyyyMMdd-HHmmss>` 后缀，MUST NOT 覆盖或删除既有缓存。
- **FR-004**: 当前仓库根对应的停放目录存在时，MUST 把它换回 `build\<preset>` 以复用热缓存；停放与换回
  都 MUST 打印一行记录（记录根路径 → 目标目录）。
- **FR-005**: 缓存缺失、为空或无法解析时 MUST 按"无缓存"处理并继续配置，MUST NOT 让构建因换位逻辑失败；
  但改名本身失败（目录被占用）MUST 视为硬错误中止，避免两份构建互相踩。
- **FR-006**: 读取产品配置 JSON 与 XML 时 MUST 显式 UTF-8（`-Encoding utf8`），覆盖 `scripts/build.ps1`
  （`-ProductConfig`）、`scripts/check-assets.ps1`、`scripts/verify-manifest.ps1`；同一份无 BOM 的 UTF-8
  文件在 Windows PowerShell 5.1 与 PowerShell 7 下 MUST 解析出相同结果。
- **FR-007**: 换位与编码读取逻辑 MUST 能被单独调用测试（抽成辅助脚本、由 `build.ps1` dot-source），
  测试 MUST NOT 需要跑 CMake 或真实构建。
- **FR-008**: 编码回归用例 MUST 在 Windows PowerShell 5.1 进程中执行（PowerShell 7 即使未修复也会通过，
  不能作为回归证据）；系统缺少 5.1 时用例 MUST 显式 skip 并打印原因，MUST NOT 静默通过。
- **FR-009**: 现有行为 MUST 不变：`-InstallerOnly`、`-AgreementPage` 的 CMake 缓存语义（工程约定 6）、
  测试包命名、产物路径与体积预算。

## Out of Scope

- 产品仓库（geekgeekrun）侧 `build-nsis-installer.ps1` 对 `package.json` 的读取（已单独补 `-Encoding utf8`）。
- landing-page 的 terser worker 并发放大导致的内存问题（属产品仓库构建配置）。
- `AGREEMENT_PAGE` 被 CMake 缓存记住的既有行为（工程约定 6，另案处理）。

## Success Criteria

- **SC-001**: 先用 `E:\...` 构建、再用 `Y:\...` 构建：第二次不报 CMakeCache 路径错误，规范目录由第二条
  路径接管，第一条路径的缓存停放为 `build\win32-release@<hash8>`；切回后无需人工操作即复用原缓存。
- **SC-002**: 含中文的产品配置在 Windows PowerShell 5.1 下完成解析，生成的 `product-defines.nsh`
  与配置内容逐字一致。
- **SC-003**: 新增契约用例覆盖 FR-002～FR-006；临时回退修复时这些用例确实变红。
- **SC-004**: `scripts/build.ps1 -InstallerOnly` 与既有 `InstallPreclean` 冒烟用例不受影响。
