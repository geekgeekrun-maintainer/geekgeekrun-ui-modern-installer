# Data Model: 安装、重装、卸载前的运行中产品检查

本 feature 不持久化数据。下列「实体」是脚本变量、对话框状态与返回值。

## 1. 运行中状态（RunningState）

| 字段 | 取值 | 来源 |
|------|------|------|
| `$DuiRunningPresent` | `"1"` / `"0"` | `DuiRunningAppDetect`：`DuiInstaller::IsProductRunning "${PRODUCT_EXE}"` 返回 `running` / `gone` |
| 映像名 | `abcd.exe` 等 | 编译期 `PRODUCT_EXE`（`build.ps1` 按 payload 定义） |
| 会话 | 当前进程的 session | `ProcessIdToSessionId(GetCurrentProcessId())` |

**状态转换**: `0`（未运行）→ 直接继续；`1` → 交互：对话框 / 静默：停止序列；停止成功后回到 `0`。

## 2. 对话框规格（DialogSpec 扩展）

`ui/src/app/InstallerWindow.h` 的结构体新增两个可选回调；既有字段不变。

| 字段 | 类型 | 运行中对话框的取值 | 说明 |
|------|------|-------------------|------|
| `title` | `std::wstring` | `{product} 正在运行` | 语言文件 `product.running.title` |
| `body` | `std::wstring` | 安装 / 卸载两套措辞 | 点击动作后替换为 `product.running.waiting` |
| `buttons` | `std::vector<std::wstring>` | 取消、终止进程、关闭程序、重试 | 从左到右；卡片宽度 520（4 按钮） |
| `defaultIndex` | `int` | `3`（重试） | 回车 |
| `cancelIndex` | `int` | `0`（取消） | Esc / 标题栏关闭 / 窗口关闭按钮 |
| `poll` | `std::function<bool()>` | `!IsImageRunning(exe)` | 每 1 s 调用；`true` → `DialogClosedByPoll` |
| `onButton` | `std::function<bool(int)>` | 见下表 | `false` = 动作已发起，不关闭对话框 |

### 按钮语义

| 索引 | 文案 | `onButton` 行为 | 关闭方式 |
|------|------|-----------------|----------|
| 0 | 取消 | 返回 `true` | 立即关闭，`ShowRunningApp` 返回 `cancel` → 安装器退出 |
| 1 | 终止进程 | 调 `running_kill`，返回 `false` | 产品退出后由轮询关闭 |
| 2 | 关闭程序 | 调 `running_quit`，返回 `false` | 同上 |
| 3 | 重试 | 产品已退出返回 `true`，否则 `false` | 已退出时立即关闭并返回 `gone` |
| — | 轮询命中 | — | `DialogClosedByPoll`（-3）→ 返回 `gone` |

## 3. 回调注册（插件 ↔ NSIS）

| 名称 | 注册位置 | 脚本函数 | 动作 |
|------|----------|----------|------|
| `running_quit` | `.onGUIInit` / `un.onGUIInit` | `DuiRunningAppQuit` / `un.DuiRunningAppQuit` | 有 `PRODUCT_QUIT_ARGS` 时 `Exec` 产品退出参数；随后 `taskkill /IM` |
| `running_kill` | 同上 | `DuiRunningAppKill` / `un.DuiRunningAppKill` | `taskkill /F /IM` |

## 4. 检查点与退出码

| 场景 | 检查点 | 未通过时的行为 |
|------|--------|----------------|
| 交互安装 / 重装 | `WelcomeCreate` 校验路径之后；`Section "Install"` 开始写入之前 | 对话框；取消 → `DuiInstaller::Close` + `Quit`（0） |
| 交互卸载 | `un.ConfirmCreate` 点「开始卸载」之后；`Section "Uninstall"` 删除之前 | 同上 |
| 静默安装 | `.onInit`，`DuiPreflight` 之后 | 停止序列；失败则退出码 6 |
| 静默卸载 | `un.onInit`，范围检查之后 | 同上 |

退出码总表：`0` 正常；`1` 安装失败；`3` 系统要求不满足；`4` 提权被拒；`5` 锁定路径不可用；**`6` 产品正在运行
且无法停止（本 feature 新增）**；错误码大于 6 的既有含义不变。

## 5. 不变量

- `ShowRunningApp` 只在非静默时被调用；静默运行时它立即返回 `cancel`，不作为控制流使用。
- `poll` 与脚本探测共享 `IsImageRunning`；不得出现两套判断。
- `onButton` 返回 `false` 时，对话框一直保持到轮询命中；不得由 NSIS 回调主动关闭。
- 运行中对话框不写任何状态；所有「继续 / 退出」决策都回到脚本。
