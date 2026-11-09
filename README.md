# NSIS Modern UI Demo

基于 **NSIS** + **Duilib** 的现代化界面 Windows 安装包示例。

- NSIS 负责全部安装逻辑（释放文件、注册表、快捷方式、卸载）。
- 基于 Duilib（DuiLib_Ultimate）编写的 NSIS 插件 DLL 只负责现代化界面（无边框窗口、动画、多语言）。
- HiDPI 为硬性要求：Per-Monitor DPI 感知，100%–250% 缩放清晰显示，跨显示器拖动时即时重排。
- 产物为单个、无需额外运行库的 `setup.exe`，并支持 `/S` 静默安装。

项目原则见 [.specify/memory/constitution.md](.specify/memory/constitution.md)。

## 开发流程（Spec Kit）

本项目使用 [GitHub Spec Kit](https://github.com/github/spec-kit) 做规格驱动开发，在 Claude Code 中依次运行：

1. `/speckit-constitution` — 项目原则（已完成）
2. `/speckit-specify <需求描述>` — 编写 feature 规格，生成 `specs/NNN-xxx/spec.md`
3. `/speckit-clarify` — （可选）澄清模糊需求
4. `/speckit-plan <技术方案>` — 技术方案、契约、数据模型
5. `/speckit-tasks` — 拆解任务
6. `/speckit-analyze` — （可选）一致性检查
7. `/speckit-implement` — 实现

## 环境要求（规划）

- Windows 10 1809+ / Windows 11
- NSIS 3.x（Unicode）
- Visual Studio 2022（MSVC, C++17）、CMake 3.25+
- Duilib（DuiLib_Ultimate，作为 git submodule 静态链接）
