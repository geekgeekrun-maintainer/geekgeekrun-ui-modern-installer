# Feature Specification: 产品协议页由外部构建注入

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-15

**Status**: Draft

**Input**: User description: "把用户协议单独抽成一个包，使用 Vite + Vue2 构建，供 NSIS Modern UI 安装包以及本程序首次运行使用；NSIS Modern 在安装前需要解压出来，并在安装界面中加载；你需要能让这个打包出来的网页传入 NSIS，而不是在NSIS里面维护；用户在安装程序界面点击同意后，需要创建 ~/.geekgeekrun/storage/ui-first-launch-notice-flag 文件；静默安装情况下不创建。"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 用外部构建的协议页打包（Priority: P1）

打包者从产品仓库（geekgeekrun）构建出 `page.html` 及其资源目录，通过 `build.ps1 -AgreementPage`
把该页面传入安装器构建。安装器皮肤里的 `agreement/` 整个由这份外部产物决定，仓库内不再维护
产品条款正文。

**Why priority**: 这是「一份条款、两处消费」的前提；没有它，安装器与首次运行界面会再次分叉。

**Independent Test**: 构建时传入一个带可识别标记的 `page.html`，解包/冒烟测试确认安装器显示的是
传入页面的内容，而不是仓库自带的示例协议。

**Acceptance Scenarios**:

1. **Given** 传入 `-AgreementPage <dir>/page.html`，**When** 构建安装器，**Then** 皮肤 zip 中的
   `agreement/` 只包含该目录下的文件，仓库自带的 `agreement/*.html` 不参与打包。
2. **Given** 未传入 `-AgreementPage`，**When** 构建安装器，**Then** 仍使用仓库自带的示例协议页
   （demo 构建不被破坏）。
3. **Given** 传入的页面包含额外资源文件（JS/CSS），**When** 构建，**Then** 这些文件一并进入皮肤。

---

### User Story 2 - 安装前解压并在安装界面加载（Priority: P1）

点击「开始安装」并通过路径检查后，安装器把皮肤里的 `agreement/` 解压到 `$PLUGINSDIR\agreement\`，
在协议窗口中加载 `page.html#/term-of-use`。WebView2 优先，IE11 兜底；两种后端都支持页面里的
多文件资源。

**Why priority**: 页面不能从 zip 里直接加载，必须在显示前落到磁盘。

**Independent Test**: 分别在默认与 `DUI_AGREEMENT_ENGINE=ie` 下打开协议窗口，确认页面渲染、
条款可勾选、点击同意按 `window.checkAgreement()` 返回值放行。

**Acceptance Scenarios**:

1. **Given** 协议窗口打开，**When** 页面加载完成，**Then** 地址指向
   `$PLUGINSDIR\agreement\page.html`，且页面资源（JS/CSS）可加载。
2. **Given** 页面未全部勾选，**When** 点击同意，**Then** 窗口不关闭，未勾选条款高亮并出现提示。
3. **Given** 页面全部勾选，**When** 点击同意，**Then** 窗口关闭并继续安装。
4. **Given** 协议窗口关闭或安装结束，**When** 检查 `$PLUGINSDIR`，**Then** `agreement\` 目录已清理。

---

### User Story 3 - 同意后写入首次运行标志（Priority: P1）

用户在安装界面点击同意后，安装器创建 `~/.geekgeekrun/storage/ui-first-launch-notice-flag`，
内容为产品版本。首次运行界面据此跳过协议弹窗。

**Why priority**: 用户在安装时已经逐条确认过同一份条款，首次运行不应重复要求确认。

**Independent Test**: 走完非静默安装并同意协议，检查标志文件存在且内容为版本号；删除它后重新
启动应用，首次运行界面重新出现。

**Acceptance Scenarios**:

1. **Given** 非静默安装且用户同意协议，**When** 安装成功结束，**Then**
   `$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag` 存在，内容为 `${PRODUCT_VERSION}`。
2. **Given** 安装目录/注册表写入失败导致安装回滚，**When** 安装结束，**Then** 不应留下表示
   「已同意」的标志文件（与安装成功绑定，而不是与点击同意绑定）。
3. **Given** 升级安装（`$LegacyFound == 1`）跳过协议，**When** 安装成功，**Then** 不新增该标志
   （是否弹窗仍由应用侧既有逻辑决定）。

---

### User Story 4 - 静默安装不写标志（Priority: P1）

`/S` 静默安装不显示协议窗口，也不创建首次运行标志；应用首次运行仍按既有行为弹出协议。

**Why priority**: 静默安装没有取得用户的逐条确认，不能代替用户同意。

**Independent Test**: 运行 `setup.exe /S`，检查目标目录安装成功、标志文件不存在。

**Acceptance Scenarios**:

1. **Given** 静默安装，**When** 安装成功结束，**Then** 标志文件不存在。
2. **Given** 静默安装后再启动应用，**When** 首次进入设置界面，**Then** 应用仍弹出协议窗口。

### Edge Cases

- `-AgreementPage` 指向的文件不存在或不是 `page.html`：构建必须失败，不能静默回落到示例协议。
- 外部页面目录里没有语言片段（`2052.html`/`1033.html`）：安装器 MUST 把 `page.html` 当作成品页，
  不要求正文片段。
- 页面资源文件较多时：解压后显示；关闭窗口后整个 `agreement\` 目录删除。
- Windows 10 1507 / IE11：页面仍能运行（由页面自身的 ES5 构建保证）。
- 机器级安装（提权）：标志文件写入当前安装进程的 `$PROFILE`；与应用启动用户不同的情况沿用
  现有 `$PROFILE` 语义。

## Requirements *(mandatory)*

- **FR-001**: `build.ps1` MUST 新增 `-AgreementPage <path>`；路径可以是 `page.html` 或其所在目录。
  传入后 MUST 以该目录整体替换皮肤中的 `agreement/`，包括所有资源文件。
- **FR-002**: 未传 `-AgreementPage` 时 MUST 保持现有行为（使用 `ui/skin/agreement/` 下的文件）。
- **FR-003**: 传入路径无效（不存在、目录中没有 `page.html`）时构建 MUST 失败并给出明确错误。
- **FR-004**: 插件 MUST 在显示协议前把皮肤中 `agreement/` 下的所有文件写到
  `$PLUGINSDIR\agreement\`，保留相对路径。
- **FR-005**: `page.html` MUST 经过现有占位符替换（语言、动画、标题、提示、条款标签、产品名）；
  没有语言正文片段时 MUST 不要求 `{{body}}`。
- **FR-006**: 协议窗口 MUST 加载 `$PLUGINSDIR\agreement\page.html#/term-of-use`；窗口关闭后
  MUST 删除 `$PLUGINSDIR\agreement\`。
- **FR-007**: 插件契约 MUST NOT 变化（`window.checkAgreement()` 仍为同步布尔返回；`ShowWelcome`
  的 `next` 仍隐含已同意）。
- **FR-008**: 非静默安装中用户同意协议、且安装最终成功时，NSIS MUST 创建
  `$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag`，内容为 `${PRODUCT_VERSION}`。
- **FR-009**: 静默安装 MUST NOT 创建该标志文件。
- **FR-010**: 安装回滚时 MUST NOT 留下该标志文件。
- **FR-011**: 卸载时该标志文件沿用 `~/.geekgeekrun` 的保留/删除语义（随「删除所有配置」删除）。

## Success Criteria *(mandatory)*

- **SC-001**: 用 geekgeekrun 构建的 `page.html` 打包后，安装器显示的就是该页面的 10 条条款
  （以 `data-geekgeekrun-landing-page` 标记识别）。
- **SC-002**: 非静默安装同意后标志文件存在；`/S` 安装后不存在。
- **SC-003**: 未传 `-AgreementPage` 的 demo 构建与现有测试保持通过。
