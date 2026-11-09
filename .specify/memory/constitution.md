<!--
Sync Impact Report
- Version change: 1.0.0 → 1.0.1 (PATCH: resolves deferred UI framework TODO; no principle added
  or removed)
- Modified principles:
  I. 安装逻辑与界面分离 — UI 层明确为 Duilib
  II. 稳定的插件契约 — rationale no longer references dual Qt/Duilib implementations
  III. 零运行时依赖与体积预算 — Qt budget removed; Duilib must be statically linked
- Modified sections: 技术约束 — UI 框架 fixed to DuiLib_Ultimate (static lib, pinned submodule)
- Removed sections: none
- Templates requiring updates: ✅ none (plan/spec/tasks templates are framework-agnostic)
- Follow-up TODOs: none

Previous report (1.0.0):
- Version change: (template) → 1.0.0
- Modified principles: n/a (initial adoption)
- Added principles:
  I. 安装逻辑与界面分离
  II. 稳定的插件契约
  III. 零运行时依赖与体积预算
  IV. 现代化且可访问的体验
  V. 可重复构建与自动化验证
  VI. 简单优先
- Added sections: 技术约束, 开发流程与质量门禁, Governance
- Removed sections: none
- Templates requiring updates:
  ✅ .specify/templates/plan-template.md — "Constitution Check" gates are filled per feature from
     this file; no structural change needed
  ✅ .specify/templates/spec-template.md — no mandatory section added/removed
  ✅ .specify/templates/tasks-template.md — task categories (setup/tests/core/polish) cover the
     principle-driven work (build, smoke tests, size checks)
- Follow-up TODOs (resolved in 1.0.1):
  - UI 框架最终选型 → Duilib
-->

# NSIS Modern UI Demo Constitution

## Core Principles

### I. 安装逻辑与界面分离

- NSIS 脚本 (`.nsi`/`.nsh`) 是安装行为的唯一事实来源：文件释放、注册表、快捷方式、卸载、
  权限提升、回滚 MUST 全部在 NSIS 中实现。
- UI 层（Duilib）MUST 只负责呈现与收集用户输入（安装路径、组件勾选、协议同意等），
  并通过插件契约把结果交还给 NSIS；UI 层 MUST NOT 直接写文件系统或注册表来完成安装步骤。
- 静默安装 (`/S`) MUST 在完全不加载 UI 插件的情况下得到与默认选项一致的安装结果。

**Rationale**: 安装器最怕“界面好看但装坏了”。逻辑集中在 NSIS 中，UI 可以随时重写或替换，
而安装/卸载的正确性不受影响。

### II. 稳定的插件契约

- UI 以 NSIS 插件 DLL 形式提供，导出函数、页面事件、进度/日志回调、共享变量（`$INSTDIR`、
  组件选择等）的约定 MUST 在 `docs/plugin-contract.md` 中书面定义。
- 契约变更 MUST 遵循语义化版本：删除或改变已有函数语义为 MAJOR；新增函数/事件为 MINOR。
- 长耗时安装步骤 MUST 在后台线程执行，UI 线程 MUST NOT 被 NSIS 的同步操作阻塞
  （窗口不得出现“未响应”）。

**Rationale**: 明确的边界让 NSIS 脚本作者不需要了解 C++/Duilib 细节，也让 UI 皮肤与页面可以
独立迭代而不影响安装逻辑。

### III. 零运行时依赖与体积预算

- 最终产物 MUST 是单个 `setup.exe`，在干净的目标系统上无需预装任何运行库
  （VC++ Redist、.NET 等）即可运行；C++ 运行库（`/MT`）与 Duilib MUST 静态链接进插件 DLL。
- UI 引入的额外体积（相对同样 payload 的经典 NSIS MUI2 安装包）MUST 在每次构建时输出，
  预算为 ≤ 3 MB（压缩后，含皮肤与图片资源）。超出预算 MUST 在 plan 的
  Complexity Tracking 中说明理由。
- 启动到首屏可交互 SHOULD ≤ 1.5 秒（普通 SSD 机器）。

**Rationale**: 安装包是用户接触产品的第一步，下载体积和启动速度直接影响转化率。

### IV. 现代化且可访问的体验

- 无边框自绘窗口、圆角/阴影、过渡动画等现代视觉 MUST 在 Windows 10 1809+ 与 Windows 11 上
  表现一致；在不支持的特性上 MUST 优雅降级而非报错。
- MUST 支持 Per-Monitor DPI v2，在 100%–250% 缩放下无模糊、无裁切。
- MUST 支持完整键盘操作（Tab/Enter/Esc）与读屏软件可读的控件名称。
- 所有界面文案 MUST 外置为可翻译资源，至少提供 `zh-CN` 与 `en-US`；NSIS 使用 Unicode 版本。
- 动画 MUST 尊重系统“显示动画”设置。

**Rationale**: “现代化”不仅是外观，还包括高分屏、无障碍与多语言这些用户会立即察觉的细节。

### V. 可重复构建与自动化验证

- 从干净检出到产出 `setup.exe` MUST 只需一条命令（如 `scripts/build.ps1`），
  工具链版本（NSIS、CMake、MSVC、Duilib）MUST 在仓库中固定。
- 每个 feature MUST 附带可自动执行的冒烟测试：静默安装 → 校验文件/注册表/快捷方式 →
  静默卸载 → 校验无残留。
- 插件契约 MUST 有契约测试（用最小 `.nsi` 驱动插件导出函数）。
- 涉及视觉的变更 SHOULD 附截图（100% 与 200% DPI）供评审。

**Rationale**: 安装器的缺陷往往只在干净机器上暴露，自动化冒烟测试是唯一可靠的防线。

### VI. 简单优先

- 这是一个演示/模板项目：只实现 spec 中明确要求的页面与能力，YAGNI。
- 优先使用 NSIS 自带能力与成熟插件；引入新的第三方依赖 MUST 在 plan 中说明替代方案为何不可行。

**Rationale**: 控制复杂度，保证项目能被其他团队快速理解和复用。

## 技术约束

- **目标平台**: Windows 10 1809+ / Windows 11，x64（x86 与 ARM64 为可选扩展）。
- **安装引擎**: NSIS 3.x Unicode 版本。
- **UI 层语言**: C++17，MSVC 2022 工具链，CMake 构建插件 DLL。
- **UI 框架**: Duilib（DuiLib_Ultimate），以 git submodule 固定到指定 commit，编译为静态库
  链接进 NSIS 插件 DLL；界面使用 XML 皮肤描述，皮肤与图片资源打包为 zip 嵌入 DLL 资源。
  对 Duilib 源码的修改 MUST 以补丁形式记录在仓库中，便于升级上游。
- **权限**: 默认按需提权；同时支持 per-user（无需管理员）与 per-machine 安装模式。
- **签名**: 发布构建 SHOULD 支持对 `setup.exe` 与卸载程序进行 Authenticode 签名（可配置跳过）。
- **仓库结构（建议）**: `installer/`（NSIS 脚本）、`ui/`（插件源码）、`third_party/duilib/`（submodule）、`resources/`（皮肤、图标、
  语言包）、`scripts/`（构建与测试脚本）、`tests/`（冒烟/契约测试）、`docs/`。

## 开发流程与质量门禁

- 所有功能按 Spec Kit 流程推进：`/speckit-specify` → （可选 `/speckit-clarify`）→
  `/speckit-plan` → `/speckit-tasks` → （可选 `/speckit-analyze`）→ `/speckit-implement`。
- `/speckit-plan` 中的 Constitution Check MUST 逐条核对原则 I–VI；任何偏离 MUST 写入
  Complexity Tracking 并给出理由。
- 合并前门禁：一键构建通过、冒烟测试通过、体积报告在预算内、插件契约文档与实现一致。
- 每个 feature 在独立分支上开发（`NNN-short-name`），提交信息使用 Conventional Commits。

## Governance

- 本 Constitution 优先于其他开发约定；与之冲突的文档或实践以本文件为准。
- 修订流程：提出修订 PR → 说明动机与影响 → 更新 Sync Impact Report 与依赖模板 → 合并。
- 版本策略：删除或重新定义原则为 MAJOR；新增原则/章节或实质扩展为 MINOR；措辞澄清为 PATCH。
- 每次 `/speckit-plan` 与代码评审都 MUST 核对本文件的合规性。

**Version**: 1.0.1 | **Ratified**: 2026-11-09 | **Last Amended**: 2026-11-09
