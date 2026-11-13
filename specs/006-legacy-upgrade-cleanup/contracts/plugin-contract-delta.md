# Contract delta: DuiInstaller 插件（2.1.0 → 2.2.0，MINOR）

基线：[docs/plugin-contract.md](../../../docs/plugin-contract.md)。只新增函数，不改已有函数签名、返回值与压栈顺序。

`GetVersion` 返回 `2.2.0`。变更类型：**MINOR**（原则 II：新增函数）。

## 1. 新增导出函数

### `SetInstallPathLocked <locked> <reason>`

- **时机**：UI 线程，`ShowWelcome` **之前**。未调用时路径可编辑（现有行为）。
- **输入**：`locked` = `1` | `0`；`reason` = 已本地化的说明文本（可为空，空时只禁用不显示说明）。
- **行为**：`1` 时 `edit_path` 设为只读（不可编辑、不可获得焦点写入）、`btn_browse` 置灰且不响应点击；
  `reason` 显示在路径框下方（新增控件 `lbl_path_locked`），并向读屏软件暴露为路径输入框的 `Description`。
- **无返回值**。静默模式不应调用；若调用则无效果。

### `SetScopeSelector <visible> <current>`

- **时机**：UI 线程，`ShowWelcome` **之前**。
- **输入**：`visible` = `1` | `0`；`current` = `all` | `current`（默认选中项）。
- **行为**：`1` 时在首页路径区上方显示一行两个单选按钮（「为所有用户安装」/「仅为当前用户安装」），
  文本来自语言包 `scope.all` / `scope.current`；`0` 时该行完全不创建，布局与现在逐像素一致。
- **无返回值**。静默模式不应调用。

**默认路径与范围联动（FR-031）**：范围单选行可见时，切换选项会把路径框**仅在用户尚未手动编辑过**的情况下
更新为新范围对应的默认目录（`%ProgramFiles64%\<产品目录>` 或 `%LOCALAPPDATA%\Programs\<产品目录>`）；
用户手动改过路径后，范围切换不再覆盖。插件内部用「路径框当前值 == 上一次写入的默认值」判定是否被编辑过。

### `GetInstallScope` — UI 线程

- **时机**：`ShowWelcome` 返回 `next` 之后。
- **返回**：`all` | `current`。未调用 `SetScopeSelector`（或 `visible=0`）时返回 `SetScopeSelector` 的 `current`
  参数，或在两者都没调用时返回 `current`。
- **用途**：脚本据此决定 `SetShellVarContext`、注册表根与默认路径。

## 2. 皮肤资源增量（`ui/skin/welcome.xml`）

| 控件名 | 类型 | 默认状态 | 说明 |
|--------|------|----------|------|
| `lbl_path_locked` | `GText` | `visible="false"` | 路径框下方的说明文字，`SetInstallPathLocked` 显示 |
| `scope_row` | `HorizontalLayout` | `visible="false"` | 范围单选行容器，`SetScopeSelector` 显示 |
| `radio_scope_all` | `OptionUI`（radio） | 未选中 | 「为所有用户安装」 |
| `radio_scope_current` | `OptionUI`（radio） | 默认选中 | 「仅为当前用户安装」 |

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
