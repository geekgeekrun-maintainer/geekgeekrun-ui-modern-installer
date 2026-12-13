# Data Model: 卸载程序的保留配置确认与卸载后反馈

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

## 1. 保留选择（KeepConfigChoice）

| 状态 | 含义 | 进入方式 |
|------|------|----------|
| `Keep`（默认） | 卸载后保留数据目录与安装标记 | 确认页每次进入时重置 |
| `ClearConfirm` | 用户试图取消勾选，对话框正在等待选择 | 在 `Keep` 下点击 / 键盘 / UIA 取消勾选 |
| `Clear` | 用户已确认清除 | 在 `ClearConfirm` 中选择“确认” |

状态转换：

```text
Keep --(取消勾选的意图)--> ClearConfirm
ClearConfirm --(确认)--> Clear
ClearConfirm --(取消 / Esc / 对话框关闭 / 窗口关闭)--> Keep
Clear --(再次点击复选框)--> Keep          (无对话框)
Clear --(开始卸载)--> 卸载器读取到 $KeepConfig = "0"
Keep  --(开始卸载)--> 卸载器读取到 $KeepConfig = "1"
```

不变量：

- `ClearConfirm` 期间复选框在视觉上仍为勾选，直到用户按“确认”。
- 任何取消路径都不得改变 `Keep` 状态，也不得触发任何文件删除。
- 对话框的默认按钮与 Esc 结果都是“取消”。

## 2. 确认对话框（ClearConfirmDialog）

| 字段 | 值 |
|------|----|
| 标题 | 语言键 `un.clear.title`（默认“清除配置和记录”） |
| 第一段 | `un.clear.body1`：“你确认要清除所有由本程序产生的配置和用户记录吗？”（产品分支替换为“求职记录”） |
| 第二段 | `un.clear.body2`：“这可以确保你在下次安装时可以进行干净安装，但会丢失本次产生的所有历史记录” |
| 按钮（左 → 右） | `un.clear.confirm`（确认）、`un.clear.cancel`（取消） |
| 默认 / 主按钮 | 取消（`defaultIndex = 1`） |
| Esc / 关闭 | 取消（`cancelIndex = 1`） |
| 返回值 | `0` = 确认；`1` = 取消 |

## 3. 产品数据目录（ProductDataDirs）

| 字段 | 说明 |
|------|------|
| 来源 | 产品配置 `dataDirs`，构建时生成 `DuiDeleteProductData` 宏 |
| geekgeekrun 值 | `$PROFILE\.geekgeekrun` |
| 演示默认 | 未配置时卸载器删除 `$LOCALAPPDATA\ABCD`（现有行为） |
| 删除时机 | `un.stage.config`，仅当 `$KeepConfig == "0"` |
| 删除语义 | 递归删除目录本身及全部内容；尽力而为，被占用的文件可能残留，卸载不中断 |
| 静默卸载 | `$KeepConfig` 固定为 `1`，不删除 |

随数据目录一起处理的安装标记：

| 文件 | 勾选保留 | 取消勾选 |
|------|----------|----------|
| `$PROFILE\<产品名>_INSTALLED_FLAG.txt` | 保留 | 删除 |

## 4. 卸载反馈选项（FeedbackChoice）

| 字段 | 说明 |
|------|------|
| 控件 | 完成页 `chk_feedback`，默认勾选，快捷键 F |
| 取值 | `1` = 反馈；`0` = 不反馈 |
| 读取时机 | 用户点击“关闭” / Esc / 标题栏关闭时 |
| 未配置反馈网址 | 控件隐藏，`GetUninstallFeedback` 返回 `1` 但脚本不打开网址 |
| 静默卸载 | 不显示完成页，不读取 |

## 5. 反馈预填内容（FeedbackPrefill）

| 字段 | 来源 | 是否必需 |
|------|------|----------|
| 产品名称 | `${PRODUCT_NAME}` | 标题 |
| 版本号 | `${PRODUCT_VERSION}` ← 产品 `build-info.json` 的 `version` | 是 |
| 构建号 | `${PRODUCT_BUILD}` ← `build-info.json` 的 `buildVersion` | 有则显示 `(<构建号>)` |
| 提交 | `${PRODUCT_COMMIT}` ← `build-info.json` 的 `buildHash`，取前 6 位 | 有则显示 |
| 操作系统类型 | 固定 `Windows_NT`（Node `os.type()` 在现代 Windows 上的值） | 是 |
| 操作系统版本 | `WinVerGetMajor.Minor.Build`（Node `os.release()`） | 是 |
| 架构 | `IsNativeARM64` → `arm64`；`RunningX64` → `x64`；否则 `ia32`（Node `os.arch()`） | 是 |
| 调查答案（原因 / 建议） | 不再收集；卸载过程页没有调查表单 | **永不包含** |
| 联系方式（QQ / 邮箱 / 微信） | 不再收集 | **永不包含** |

正文 footer（与 issue #137 一致；`··` 表示行末两个空格）：

```text
> 版本号：0.17.4(41)··
> 提交：9d3408··
> 操作系统信息: `Windows_NT` / `10.0.19045` / `x64`
```

缺少 `buildVersion` 时省略括号；缺少 `buildHash` 时省略“提交”行。

### 5.1 `build-info.json` 映射

产品打包脚本读取 `packages/ui/src/common/build-info.json`，把字段写入安装器的产品配置；安装器不在运行期读取该文件。

| `build-info.json` | 产品配置键 | 生成的 NSIS 定义 |
|-------------------|------------|------------------|
| `version: "0.17.4"` | `version` | `PRODUCT_VERSION "0.17.4"` |
| `buildVersion: 41` | `buildVersion` | `PRODUCT_BUILD "41"` |
| `buildHash: "9d3408d1…"` | `buildHash` | `PRODUCT_COMMIT "9d3408d1…"` |

正文结构：

```text
$(un.fb.intro)

> 版本号：0.17.4(41)··
> 提交：9d3408··
> 操作系统信息: `Windows_NT` / `10.0.19045` / `x64`
```

长度预算：

- footer 约 120 字符（含 `> `、反引号与行末空格）。
- NSIS 最终 `body` 目标 ≤ 1000 字符（`NSIS_MAX_STRLEN` 为 1024，预留标题与参数空间）。
- 标题目标 ≤ 80 字符。

### 5.2 预卸载配置（PreUninstall）

| 字段 | 产品配置键 | 默认 | 说明 |
|------|------------|------|------|
| 启动参数 | `preUninstallArgs` | 空（跳过整个步骤） | geekgeekrun：`--uninstall` |
| 命令等待超时 | `preUninstallTimeoutMs` | `60000` | 命令不退出时的上限；超时后兜底 taskkill |

产品 `--uninstall` 命令自己负责：优雅停止所有 geekgeekrun 进程 → 等待 5 秒 → `taskkill /F /IM`（包括它自己）。安装器只等待命令退出；启动失败、非 0 或超时时执行兜底 taskkill（退出码 0 不重复）。

生成的 NSIS 定义：`PRODUCT_PRE_UNINSTALL_ARGS`、`PRODUCT_PRE_UNINSTALL_TIMEOUT_MS`；args 为空时都不生成。

执行结果不写入持久化状态，只写详情日志；失败/超时不会中止卸载。

### 5.3 占位过程页（PlaceholderProgress）

| 字段 | 说明 |
|------|------|
| 布局 | 402px hero（`hero.jpg` + “期待再见!” + 回收图标）+ 14px 进度条 + 74px 状态文字，总高 490（状态栏高度与设计参考一致） |
| 文案键 | `un.progress.bye`（期待再见! / See you again!） |
| 控件 | `progress`（ShimmerProgress）、`lbl_status`；无调查控件、无 `btn_next` |
| 自动完成 | 区段结束后 `AdvanceTimer` 按 NSIS Next → `un.DoneCreate`；`ShowUninstallDone` 把进度推到 100% 后直接显示完成页 |
| 关闭按钮 | 卸载期间禁用；完成页接管后正常关闭 |
| 问卷 | 不显示、不收集、不发送 |

## 6. 反馈网址参数

| 参数 | 值 | 编码 |
|------|----|------|
| 基础网址 | 产品配置 `uninstallDoneUrl`（geekgeekrun：`https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey`） | 不编码 |
| `os` | `Windows 11 (10.0.<build>, x64)` | UTF-8 URL 编码 |
| `version` | `${PRODUCT_VERSION}` | UTF-8 URL 编码 |
| `product` | `${PRODUCT_NAME}` | UTF-8 URL 编码 |
| `title` | 本地化前缀 + 产品名 + 版本(构建号) | UTF-8 URL 编码 |
| `body` | 反馈预填内容 | UTF-8 URL 编码 |

连接符：

| `uninstallDoneUrl` 形态 | 连接符 |
|--------------------------|--------|
| 不含 `?` | `?` |
| 已含 `?`（如带 `category`） | `&` |

## 7. 卸载阶段职责

| 阶段 | 现状 | 本 feature |
|------|------|------------|
| `un.ConfirmCreate` | 显示确认页，返回 start/cancel 与 keep；运行中对话框在此 | 对话框在插件内部完成，返回值不变；运行中对话框移到预卸载之后 |
| `un.onInit`（静默） | 停止产品、失败退出码 6 | 改为在 `Section "Uninstall"` 的预卸载步骤之后执行 |
| `Section "Uninstall"` 开头 | 静默钩子 7；交互运行中对话框 | 静默钩子 7 → `un.stage.stop` → 预卸载命令 → 运行中检查兜底 → 钩子 8 |
| `un.stage.delete` | 删除程序文件 | 不变 |
| `un.stage.config` | 按 `$KeepConfig` 删除数据目录与标记 | 不变（产品配置提供 `~/.geekgeekrun`） |
| `un.DoneCreate` | 等“下一步”、发问卷、显示完成页 | 进度自动到 100% → 完成页；读取反馈复选框 → 仅在勾选时打开带 footer 的网址 |
| `un.onUninstSuccess`（静默） | 不显示 UI | 不变 |

## 8. 卸载流程顺序

交互：

```text
启动 uninstall.exe
  -> 确认页（保留复选框；取消勾选需确认对话框）
  -> 点击“开始卸载”
  -> 钩子点 7（un_before_progress）
  -> 占位过程页（“期待再见!” + 进度条 + 状态）
  -> 预卸载：product.exe --uninstall（命令内部：停止 -> 5s -> taskkill；安装器限时等待，超时兜底 taskkill）
  -> 运行中对话框（兜底，若仍运行）
  -> 钩子点 8（un_before_delete）
  -> 删除文件 / 快捷方式 / 注册表 / 数据（按保留选择）
  -> 进度 100% -> 自动进入完成页
  -> 完成页（反馈复选框） -> 关闭 -> 可选打开讨论页 -> 退出
```

静默：

```text
启动 uninstall.exe /S
  -> 钩子点 7（un_before_progress）
  -> 预卸载：product.exe --uninstall（命令内部：停止 -> 5s -> taskkill；安装器限时等待，超时兜底 taskkill）
  -> 运行中检查（兜底；仍运行则退出码 6，不删除）
  -> 钩子点 8
  -> 删除文件 / 快捷方式 / 注册表 / 数据（保留数据）
  -> 退出（无 UI、无问卷、无网页）
```
