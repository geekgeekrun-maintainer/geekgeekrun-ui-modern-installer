# Quickstart: 现代化安装向导界面

## 1. 环境准备

| 工具 | 版本 | 说明 |
|------|------|------|
| Windows | 10 1809+ / 11 | 开发与测试 |
| Visual Studio 2022 | **17.14**，含“使用 C++ 的桌面开发”、MSVC 工具集 **14.44**、Windows SDK **10.0.22621.0** | 提供 MSVC 与 `mt.exe` |
| CMake | **3.31.x** | 使用 VS 17.14 自带的即可 |
| NSIS | **3.13** | 安装到默认目录，或设置环境变量 `NSIS_DIR` |

版本均为精确要求（Constitution 原则 V），`scripts/build.ps1` 会逐项校验，不符即失败。
| PowerShell | 7.x | 构建与测试脚本 |
| Pester | 5.x | `Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser` |

```powershell
git clone <repo> nsis-modern-ui-demo
cd nsis-modern-ui-demo
git submodule update --init --recursive      # third_party/duilib, third_party/doctest
```

## 2. 一键构建

```powershell
./scripts/build.ps1                  # Release，输出 dist/setup.exe
./scripts/build.ps1 -Config Debug    # Debug 插件（带 DUI_LOG 输出）
```

`build.ps1` 依次执行：校验工具版本 → 应用 `patches/duilib/*.patch` → CMake 构建 `ui/`、`demo-app/`、单元测试
→ 打包 `ui/skin` 为 `skin.zip` 并嵌入 DLL → `check-assets.ps1` → `makensis` 生成 `dist/setup.exe`
→ 生成 MUI2 基线包并输出 `dist/size-report.txt`。任何一步失败即中止。

## 3. 运行与手动验证

```powershell
./dist/setup.exe                     # 正常 UI 安装（需要管理员确认 UAC）
./dist/setup.exe /S                  # 静默安装，不显示界面
"C:\Program Files\abcd\uninstall.exe" /S
```

对照设计稿 [assets/](assets/) 检查：

1. 首页（图1）：头图、路径默认 `C:\Program Files\abcd`；不勾选协议点击“开始安装”应出现提示。
2. 右上角按钮悬停（图2）：最小化为蓝色渐隐，关闭为红色渐隐并贴合圆角。
3. 进度页（图3）：轮播在进度 25% / 50% / 75% 时淡出淡入切换到下一张，停在第 4 张；没有箭头和圆点；
   扫光在已完成部分内循环，接近右端时变淡（即使关闭了系统“动画效果”）；关闭按钮半透明禁用。
4. 扫光（图4）：高光只在已完成部分内从左扫到右。
5. 完成页（图5）：“立刻启动”启动 `abcd.exe` 并关闭安装器；取消勾选快捷方式后桌面不应出现图标。

## 4. 自动化测试

```powershell
ctest --preset win32-release                  # doctest 单元测试（ui/src/core）
Invoke-Pester tests/contract                  # 插件契约
Invoke-Pester tests/smoke                     # 静默 + UI 路径冒烟（需要管理员）
./scripts/dpi-screens.ps1                     # 输出 dist/screens/{100,150,200,250}/{welcome,progress,finish}.png
```

在干净环境中运行冒烟测试（可选）：双击 `tests/smoke/sandbox.wsb`，Windows Sandbox 会映射 `dist/` 并自动运行。

## 5. HiDPI 人工核对（合并门禁）

- 在“设置 → 显示 → 缩放”中切换 100% / 150% / 200% / 250%，分别运行并截图三页。
- 两块显示器缩放不同（如 100% 与 200%）时，把窗口从一块拖到另一块，应在 1 秒内清晰重排；
  只有一块显示器时，在安装器运行中修改缩放来替代。
- 验证 DPI 感知模式：`mt -inputresource:dist\setup.exe;#1 -out:dist\setup.manifest`，确认包含
  `<dpiAwareness>PerMonitorV2, PerMonitor</dpiAwareness>`。

## 6. 换品牌

参见 [contracts/skin-resources.md](contracts/skin-resources.md) 的“换肤 / 换品牌”：替换 `ui/skin/images`
（保持 6 倍率，可用 `scripts/gen-placeholders.ps1` 先生成占位）、协议文本与语言包，修改 `build.ps1` 中的
`PRODUCT_*` 参数后重新构建。
