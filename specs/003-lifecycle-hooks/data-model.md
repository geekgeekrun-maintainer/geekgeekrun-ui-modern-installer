# Data Model: 安装 / 卸载生命周期钩子

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md)

所有文件均为 UTF-16LE（带 BOM）的 INI，NSIS 用 `WriteINIStr` / `ReadINIStr` 读写，Windows INI API 以 Unicode 处理。

## 1. HookPoint（钩子点，编译期常量）

| 字段 | 说明 |
|------|------|
| `index` | 1–12 |
| `name` | `before_progress`、`before_extract`、`after_extract`、`after_registry`、`finish_shown`、`finish_closed`、`un_before_progress`、`un_before_delete`、`un_after_delete`、`un_after_registry`、`un_done_shown`、`un_done_closed` |
| `flow` | `install`（1–6）/ `uninstall`（7–12） |
| `kind` | `page`（1、5、6、7、11、12）/ `section`（2–4、8–10）；决定默认超时与默认失败策略 |
| `abortEffect` | 见 research R6（回到页面 / 回滚 / 停止 / 仅以退出码 3 结束） |

**规则**: 同一次运行内按 `index` 递增发生；`before_progress` / `un_before_progress` 因中止而回到页面后可再次发生（FR-001）；
同一时刻只运行一个钩子（FR-003）。

## 2. HookConfig（钩子配置，构建期 `!define`）

| 字段 | `!define` | 默认 |
|------|-----------|------|
| command | `HOOK_<name>_CMD` | 未定义 = 该点不执行 |
| timeoutMs | `HOOK_<name>_TIMEOUT` | section 120000；page 15000 |
| okCodes | `HOOK_<name>_OK` | `0` |
| onFail | `HOOK_<name>_ONFAIL` | section `abort`；page `ignore` |
| stageText | `HOOK_<name>_STAGE`（LangString 名） | `hook.stage.default` |
| keepKeys | `HOOK_<name>_KEEP` | 空 |
| handler | `HOOK_<name>_HANDLER` | 未定义 |
| filesDir（全局） | `HOOK_FILES_DIR` | 未定义 |

**校验（编译期）**: `ONFAIL` 只能是 `abort` / `ignore` / `ask`；卸载钩子的 `HANDLER` 必须以 `un.` 开头；`CMD` 未定义而其它项定义时给出编译警告。

## 3. HookContext（`$PLUGINSDIR\hooks\context.ini`，`[context]` 段）

| 键 | 值 | 1 | 2–4 | 5 | 6 | 7–8 | 9–12 |
|----|----|---|-----|---|---|-----|------|
| `hook` / `hook_index` | 钩子点名 / 序号 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `flow` | `install` / `uninstall` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `silent` | `1` / `0` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `program` | 安装 / 卸载程序自身路径（卸载为临时副本，另有 `uninstaller_original`） | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `cmdline` | 启动时的完整命令行 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `install_dir` | 安装路径 | ✓ | ✓ | ✓ | ✓ | ✓（来自安装记录） | ✓（来自安装记录） |
| `install_mode` | `user` / `machine` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `language` | LANGID（2052 / 1033） | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `product_name` / `product_version` | | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `agreed` | `1` / `0`（静默为 `1`） | ✓ | ✓ | ✓ | ✓ | 安装记录 | 安装记录 |
| `desktop_shortcut` | `1` / `0`（首页的选择，静默为 `1`；插件 2.0.0 起） | ✓ | ✓ | ✓ | ✓ | 安装记录 | 安装记录 |
| `open_readme` / `open_website` | `1` / `0` / `unknown`（完成页的选择，静默为 `0`；只在安装流程） | unknown | unknown | unknown | ✓ | — | — |
| `finish_action` | `launch` / `finish` / `unknown` | unknown | unknown | unknown | ✓ | 安装记录 | 安装记录 |
| `keep_config` | `1` / `0` / `unknown` | — | — | — | — | ✓（7 起） | ✓ |
| `work_dir` | 命令的工作目录 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `hook_dir` | 辅助文件目录（未配置时为空） | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `result_file` | 结果文件路径 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `log` | 钩子日志路径 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |

`[results]` 段：本次运行中已执行钩子的 `<hook>.status`（`ok` / `failed` / `skipped`）、`<hook>.exit_code`；
`[kept]` 段：所有被保留的结果值（`<key>=<value>`，后写覆盖先写；卸载时包含安装时保留的值）。

## 4. HookResult

| 来源 | 字段 | 说明 |
|------|------|------|
| HookRunner 返回 | `status` | `ok`（进程已退出）/ `timeout` / `error:<Win32 错误码>`（无法启动） |
| | `exitCode` | 进程返回值（`status=ok` 时有效） |
| | `stdoutHead` | stdout 解码后的前 1000 个字符 |
| 结果文件 `[result]` | `message` | 给用户看的文字（可选） |
| | `action` | `continue` / `abort`（可选） |
| | `keep.<key>` | 要保留的值；同时 `HOOK_<name>_KEEP` 中列出的普通键也会被保留 |
| | 其它键 | 原样留给处理函数与后续钩子（写入下一次上下文的 `[results]` 段，键名前缀 `<hook>.`） |

**失败判定**: `status != ok` ∨ `exitCode ∉ okCodes` ∨ `action = abort` → `failed`。

**决定**: `continue` / `abort` / `ask` —— 结果文件 `action=abort` 时为 `abort`（不看 onFail）；其它失败由 onFail 得出；成功时为 `continue`。处理函数可覆盖；静默时 `ask` → `abort`。

## 5. InstallRecord（`$INSTDIR\dui-hooks-state.ini`）

`[install]`：`install_dir`、`install_mode`、`language`、`agreed`、`desktop_shortcut`、`finish_action`、`product_version`、`installed_at`；
`[kept]`：保留值。
- 写入：钩子点 4 之后首次写入并记入 `dui-install.log`（以便回滚 / 卸载删除）；钩子点 5、6 之后更新。
- 读取：卸载程序 `un.onInit` 复制到 `$PLUGINSDIR\hooks\state.ini`，之后只读副本。
- 删除：`Section "Uninstall"` 末尾。

## 6. HookRunRecord（钩子日志中的一条）

时间、`hook`、`command`（实际命令行）、`work_dir`、耗时、`status`、`exitCode`、stdout（≤ 64 KB）、stderr（≤ 64 KB）、
结果文件内容、默认决定、最终决定（含是否被处理函数覆盖）、用户在对话框中的选择（若有）。
