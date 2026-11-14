# Contract delta: DuiInstaller 插件（2.1.0 → 2.2.0，MINOR）

基线：[docs/plugin-contract.md](../../../docs/plugin-contract.md)。只新增函数，不改已有函数签名、返回值与压栈顺序。

`GetVersion` 返回 `2.2.0`。变更类型：**MINOR**（原则 II：新增函数）。

## 1. 新增导出函数

**参数读取顺序**：NSIS 的插件栈是后进先出，导出实现里的 `nsis::Pop*` 成对调用必须和脚本里的书写顺序一致——
`SetInstallPathLocked <locked> <reason>` 先读 `locked` 再读 `reason`，`SetScopeSelector <visible> <current>`
同理。这一条不是废话：实现期两个函数曾经把顺序写反，症状是路径没有被锁定、选择行不出现，且**没有任何报错**。
改动这两处时，导出实现与 `.nsi` 调用必须一起改。

### `SetInstallPathLocked <locked> <reason>`

- **时机**：UI 线程，`ShowWelcome` **之前**。未调用时路径可编辑（现有行为）。
- **输入**：`locked` = `1` | `0`；`reason` = 已本地化的说明文本（可为空，空时只禁用不显示说明）。
- **行为**：`1` 时 `edit_path` 设为只读（不可编辑、不可获得焦点写入）、`btn_browse` 禁用且不响应点击
  （**注意**：渐变按钮没有视觉禁用样式，外观与可用时相同，属已知体验问题，见
  [../dpi-result.md](../dpi-result.md) 的「未通过项」）；`reason` 显示在路径框下方（新增控件
  `lbl_path_locked`），并向读屏软件暴露为路径输入框的 `Description`。
- **无返回值**。静默模式不应调用；若调用则无效果。

### `SetScopeSelector <visible> <current>`

- **时机**：UI 线程，`ShowWelcome` **之前**。
- **输入**：`visible` = `1` | `0`；`current` = `all` | `current`（默认选中项）。
- **行为**：`1` 时在首页路径区上方显示一行两个单选按钮（「为所有用户安装」/「仅为当前用户安装」），
  文本来自语言包 `scope.all` / `scope.current`；`0` 时该行**隐藏且高度为 0**（控件仍存在，只是不可见、
  不占布局），视觉与布局和现在逐像素一致。
- **无返回值**。静默模式不应调用。

**默认路径与范围联动（FR-031）**：范围单选行可见时，切换选项会把路径框**仅在用户尚未手动编辑过**的情况下
更新为新范围对应的默认目录（`%ProgramFiles64%\<产品目录>` 或 `%LOCALAPPDATA%\Programs\<产品目录>`）；
用户手动改过路径后，范围切换不再覆盖。插件内部用「路径框当前值 == 上一次写入的默认值」判定是否被编辑过。

**取值对照**：插件契约里的范围取值是 `all` / `current`；NSIS 内部的 `$InstallScope` 用
`machine` / `user`，卸载项里的 `InstallScope` 记为 `all`。两套名字指同一件事，转换只发生在调用边界。

### `GetInstallScope` — UI 线程

- **时机**：`ShowWelcome` 返回 `next` 之后。
- **返回**：`all` | `current`。未调用 `SetScopeSelector`（或 `visible=0`）时返回 `SetScopeSelector` 的 `current`
  参数，或在两者都没调用时返回 `current`。
- **用途**：脚本据此决定 `SetShellVarContext`、注册表根与默认路径。

## 2. 皮肤资源增量（`ui/skin/welcome.xml`）

| 控件名 | 类型 | 默认状态 | 说明 |
|--------|------|----------|------|
| `welcome_panel` | `HorizontalLayout` | — | 路径区容器（原有控件，本 feature 加名以便运行时调整高度） |
| `lbl_path_locked` | `GText` | `visible="false"` | 路径框下方的说明文字，`SetInstallPathLocked` 显示 |
| `scope_row` | `HorizontalLayout` | `visible="false"` | 范围单选行容器，`SetScopeSelector` 显示 |
| `radio_scope_all` | `VectorOption`（radio） | 未选中 | 「为所有用户安装」 |
| `radio_scope_current` | `VectorOption`（radio） | 默认选中 | 「仅为当前用户安装」 |

**标签必须已注册。** Duilib 的解析器遇到不认识的标签**不报错，直接跳过**，于是控件行有高度、内容是空的。
`OptionUI` 就是这样漏掉的（内建单选叫 `Option`）；本项目统一用 `Vector*` 命名，单选是
`VectorOption`（`ui/src/controls/ControlFactory.cpp` 注册），与 `VectorCheckBox` 同一套矢量绘制。

**隐藏行不占高度。** `SetVisible(false)` 只隐藏、布局仍保留固定高度，所以 `lbl_path_locked` 与
`scope_row` 隐藏时同时把高宽设为 0，`hero` 与 `welcome_panel` 按显示行数各让出/收回 34 px，
窗口始终是 760×490（见 001 设计契约）。否则面板内容会溢出窗口底部，最后一行画在窗口之外。

新增控件名纳入 [001 contracts/skin-resources.md](../../001-modern-installer-ui/contracts/skin-resources.md) 的控件名清单，
供契约测试断言。

## 3. 无障碍（原则 IV）

- 路径被锁定时：`edit_path` 的 `accname` 保持不变，`accdesc` 变为 `reason`；`btn_browse` 暴露 `STATE_UNAVAILABLE`。
- 范围单选行可见时：两个 `radio` 暴露 `ROLE_SYSTEM_RADIOBUTTON` 与选中状态，可被 Tab 到达，
  与 `edit_path` 之间按视觉顺序排列在 Tab 序列里。
- 两项行为都要在 `tests/smoke/A11y` 现有断言范围内补齐（见 tasks）。

## 4. 契约测试增量（`tests/contract`）

新增三个最小 `.nsi` 驱动，断言导出存在与返回值：

| 测试 | 断言 |
|------|------|
| `scope-selector.nsi` | `SetScopeSelector` + `GetInstallScope` 往返：未设置时 `GetInstallScope` = `current` |
| `path-lock.nsi` | `SetInstallPathLocked 1 "x"` 后 `ShowWelcome` 返回 `next` 时 `$INSTDIR` 仍为锁定值 |
| `version.nsi` | `GetVersion` = `2.2.0`（与 001 的既有断言合并更新） |
