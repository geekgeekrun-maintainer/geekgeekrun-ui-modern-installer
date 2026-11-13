# Research: 单包多范围安装与升级前旧版本清理

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-13

每个决策按「决定 / 理由 / 放弃的替代方案」记录。CONSTITUTION 原则编号见 [.specify/memory/constitution.md](../../.specify/memory/constitution.md)。

---

## R1. 单包如何同时支持两种安装范围

**决定**：一个安装包，编译期 `RequestExecutionLevel user`（asInvoker）；范围在运行时决定，需要机器级时**自举提权**。
不引入 `UAC.dll`（本机 NSIS 3.13 的 `Plugins` 目录里没有它，只有 15 个经典插件），也不使用 `MultiUser.nsh`。

**理由**：

- `MultiUser.nsh` 的能力边界是「把 `MULTIUSER_EXECUTIONLEVEL` 映射成 manifest 的一个 `RequestExecutionLevel`」，
  它不做运行时提权，也处理不了「默认用户级、按需机器级」。它自带的 `MULTIUSER_INSTALLMODE_*` 页需要 `MUI2` 或 `nsDialogs`，
  与本项目的自绘界面冲突。
- 自举提权只需要 `ExecShell "runas"`（NSIS 内建），符合原则 VII「优先使用 NSIS 自带能力」。
- 单一 `RequestExecutionLevel user` 让默认路径**零 UAC**，这正是 spec 用户故事 1 的核心。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 继续产两个包（`-InstallMode machine\|user`） | 范围不匹配时无解（user 包装不了 machine 旧版），spec 第三轮澄清已否决 |
| `RequestExecutionLevel highest` | 管理员账户即使只想装用户级也会吃一次 UAC；违背「默认零提权」 |
| 引入 `UAC.dll` 插件 | 第三方依赖，违反原则 III / VII；且需要额外分发 `.dll` |

---

## R2. 提权自举的具体机制

**决定**：

1. `RequestExecutionLevel user`。
2. `.onInit` 最前面判断「是否已经提权」：`System::Call 'shell32::IsUserAnAdmin() i .r0'`。该 API 在 UAC 下对
   未提权的管理员进程返回 0（Administrators SID 处于 deny-only），正是需要的行为。
3. 需要提权且尚未提权时：`ExecShell "runas" "$EXEPATH" "<原参数> /ABCDELEVATED"` 后 `Quit`。
4. 提权后的子进程看到 `/ABCDELEVATED` 标记，直接继续，不会二次自举。
5. 子进程拒绝提权（`ExecShell` 失败，用户点了「否」）时：交互模式 `Quit`（`SetErrorLevel 4`），静默模式同样退出码 4；
   两种模式都不修改系统上的任何内容。

**参数重建规则**（`$CMDLINE` 不能直接原样转发，因为它的第一段是程序路径，且 `/D=` 必须位于最后并不加引号）：

```
${GetParameters} $0          ; 去掉程序名之后的部分
; 若含 /D=<path>：取出 <path>，从 $0 中移除
; 新命令行 = "<原参数去掉 /D=> /ABCDELEVATED /D=<path>"
```

**理由**：`/S`、`/LANG=`、`/allusers` 等都必须传给提权后的实例，否则静默安装会变成有界面、语言会回退。
`/D=` 是 NSIS 的特殊参数，必须保持在末尾且不加引号，否则 `$INSTDIR` 不会被设置。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 原样转发 `$CMDLINE` | `$CMDLINE` 含程序名（带引号时形式不一），且 `/D=` 位置会被破坏 |
| 用临时文件传参 | 多一个可写的中间产物，还要清理 |
| `SetErrorLevel` + 让用户手动重跑 | 用户不知道要加什么参数 |

---

## R3. 安装范围如何持久化（卸载程序如何知道自己属于哪个范围）

**决定**：安装时在**本次范围对应的卸载注册项**里写 `InstallScope`（`all` / `current`）。
`un.onInit` 先读 HKLM 的同名项、再读 HKCU 的同名项，并要求 `InstallLocation` 与 `$INSTDIR` 一致才采信该值；
两者都读不到时回退为「按 `$INSTDIR` 是否位于 `$PROGRAMFILES*` 之下」推断。

**理由**：

- `UninstallString` 里塞 `/allusers` 也可以（electron-builder 就这么做），但那样「范围」就变成了启动参数，
  与 spec FR-005「以安装时记录的范围为准，不依赖启动参数」冲突——用户在「应用和功能」里手动运行卸载程序时，
  拿到的命令行是安装时写死的，但任何人改注册表都能改变实际行为。
- 用 `InstallLocation` 交叉校验，避免「同机既有机器级又有用户级记录」时读错范围。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| `UninstallString` 带 `/allusers` | 见上：范围退化成启动参数 |
| 两个卸载程序二进制 | 违背「单包」；NSIS 也只能 `WriteUninstaller` 一份 |
| 只看 `$INSTDIR` 前缀推断 | `%LOCALAPPDATA%\Programs` 之外的路径无法可靠区分，且用户可自定义路径 |

---

## R4. 旧版本清理如何同时拿到「退出码」和「超时」

**决定**：用内建 `System` 插件调 `ShellExecuteExW`（`SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI`）
拿到 `hProcess`，再 `WaitForSingleObject(h, 60000)`，最后 `GetExitCodeProcess`。

实现分五步（结构体布局与具体 `System::Call` 字符串在实现时定稿，不在此处写死）：

1. `System::Alloc 60` 分配 `SHELLEXECUTEINFO`（x86 下 60 字节；字段依次为 `cbSize, fMask, hwnd, lpVerb, lpFile,
   lpParameters, lpDirectory, nShow, hInstApp, lpIDList, lpClass, hkeyClass, dwHotKey, hIcon(union), hProcess`）。
2. 填 `cbSize=60`、`fMask=0x540`（`NOCLOSEPROCESS|NOASYNC|FLAG_NO_UI`）、`lpFile`=旧卸载器副本、
   `lpParameters`=静默参数、`nShow=SW_HIDE`。
3. `shell32::ShellExecuteExW` → 失败即 `open-failed`。
4. 从结构体读回 `hProcess`，`kernel32::WaitForSingleObject(h, 60000)`：返回 `258`（`WAIT_TIMEOUT`）即「超时」。
5. `kernel32::GetExitCodeProcess(h)` 取退出码，`CloseHandle(h)` 收尾。

注意：`System::Alloc` 分配的内存必须 `System::Free`，且 `lpFile`/`lpParameters` 要用 `p` 类型传入 NSIS 字符串缓冲区
（Unicode 构建下 `W` 后缀函数由 `System` 插件按 `w` 自动转换，实现时按 001 已有的 `System::Call` 写法对齐）。

**理由**：

- NSIS 的 `ExecWait` 完整但**没有超时**，一个挂起的旧卸载器会把新安装永久卡住（违反 FR-027）。
- `nsExec::Exec`/`ExecToStack` 同样没有超时参数。
- `ShellExecuteEx` + `WaitForSingleObject` 是 NSIS 社区处理「子进程超时」的标准做法，且 `WAIT_TIMEOUT`(258)
  与退出码天然区分，正好对应 FR-020 的「超时」与「返回非零」两种失败原因。

**超时后的处理**：不强行 `TerminateProcess` 旧卸载器（它可能正在删文件，强杀会留下半删状态），
只记为失败并继续安装；文件被占用时的替换由 `DuiFile` 的重试对话框兜底。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| `ExecWait` | 无超时，挂起即卡死 |
| `Exec` + 轮询注册项作为哨兵 | 拿不到退出码，把「失败」与「成功但慢」混为一谈 |
| 起一个看门狗进程 | 需要额外的可执行文件，违背原则 III |

---

## R5. 旧版本主程序如何终止

**决定**：清理前执行 `nsExec::Exec 'taskkill /F /IM "<exe>" /FI "USERNAME eq <当前用户>"'`；失败不影响流程（继续清理）。

**理由**：spec FR-024 要求「直接终止，不询问用户」。旧脚本用的正是 `tasklist` / `taskkill` 组合，
但它的 `tasklist` 轮询 + `MessageBox` 重试与我们「完全静默」的结论冲突，因此只保留 `taskkill` 一次调用。

`/FI "USERNAME eq ..."` 保留旧脚本的意图：机器级安装（提权进程）不应把**其他已登录用户**正在运行的产品杀掉。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| `FindWindow` + `WM_CLOSE` | 优雅但对无响应的进程无效，还要先枚举窗口 |
| 直接 `TerminateProcess` 已知 PID | 需要先枚举进程（`CreateToolhelp32Snapshot` 一大段 `System::Call`），成本远高于 `taskkill` |

---

## R6. 「旧版本」如何识别

**决定**：两张来源表，均为**构建期可配置**、`TEST_HOOKS` 构建可被环境变量覆盖：

| 来源 | 卸载注册项 | 配套产品键 |
|------|-----------|-----------|
| 早期安装包（electron-builder，per-user） | `Software\Microsoft\Windows\CurrentVersion\Uninstall\6e77d8c4-a51d-50a2-8d0d-bc2b82019990` | `Software\6e77d8c4-a51d-50a2-8d0d-bc2b82019990`（`InstallLocation`、`ShortcutName`、`MenuDirectory`） |
| 本安装包上一版 | `Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}` | 无需（`InstallLocation` 就在卸载项里） |

- 两者都先查 HKLM、再查 HKCU；HKLM 命中即「本次范围 = machine」。
- 每个来源的静默卸载参数：早期 → `/S /KEEP_APP_DATA /currentuser --updated`；本安装包上一版 → `/S`。
- `TEST_HOOKS` 覆盖：`ABCD_LEGACY_UNINST_KEY`、`ABCD_LEGACY_PRODUCT_KEY`、`ABCD_LEGACY_EXE`。

**理由**：spec FR-012 要求「依据旧版本自己登记的卸载信息」，不能靠固定目录名推断。早期安装包的 GUID 与静默参数
来自反编译脚本的实际取值（`func_427` 的 `ExecWait '"$_34_" /S /KEEP_APP_DATA $0 _?=$_35_'`）。

**`_?=` 的取舍**：旧脚本用 `_?=<安装目录>` 让旧卸载器**原地**运行，不复制到 `%TEMP%`。
我们**不用** `_?=`：原地运行意味着旧卸载器无法删除自身，而我们要的是「彻底清理」。
改为先 `CopyFiles` 到 `$PLUGINSDIR\old-uninstaller.exe` 再运行（旧脚本也做了这一步），让它按自己的默认行为自删。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 按已知目录名（`%LOCALAPPDATA%\Programs\geekgeekrun-ui`）探测 | 用户可能改过安装路径 |
| 扫描所有卸载项匹配 DisplayName | 会误伤别的产品，且不可预测 |
| 写死单一样本 | 无法同时覆盖「早期版本」与「本安装包上一版」两类 |

---

## R7. 清理在安装流程中的位置

**决定**：`Section "Install"` 内，`${DuiHook} before_extract`（钩子点 2）**之后**、创建/打开 `dui-install.log` **之前**。

**理由**：

- 放在钩子点 2 之后，打包者的钩子仍能读到**完整**的旧版本（迁移配置等），这是有用的能力；
  且钩子点 2 失败中止时旧版本毫发无损（对应 spec 用户故事 4 的第 3 条）。
- 放在 `FileOpen $DuiLog` 之前，是因为日志文件写在 `$INSTDIR` 下，而旧版本可能就装在同一个目录里——
  先建日志再让旧卸载器去清空该目录，日志文件会被一起删掉或导致旧卸载器失败。
  清理过程中的失败原因先累积到 `$LegacyLog` 变量，`FileOpen` 之后一次写入。

**连带修正**：`$CreatedInstDir` 必须在清理**之后**再计算。当前代码在清理前判断 `FileExists "$INSTDIR\*.*"`，
若旧版本在同一目录，会得到「目录已存在」→ 回滚时不会删除目录。清理后目录可能已空/消失，必须重算。

---

## R8. 清理失败如何「静默失败」

**决定**：失败原因累加到 `$LegacyLog`（形如 `; legacy: <key> <reason>`），`dui-install.log` 打开后写入；
`DetailPrint` 同时输出一份（仅对 `/?` 详情视图可见）。不设置 `SetErrorLevel`、不改变 `Abort` 状态。

**理由**：spec FR-040/041 要求「不弹框、不改退出码、只落日志」。`DetailPrint` 在
`ShowInstDetails nevershow` 下用户看不到，正好符合「用户感觉不到异常」。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 复用 `DuiInstaller::AskRetry` | 会弹窗，与 spec 直接冲突 |
| 写一个独立的 `legacy-cleanup.log` | 多一个要清理的文件，且用户/运维本来就会看 `dui-install.log` |
| `SetErrorLevel` 非零 | 新版确实装好了，非零退出码会让部署脚本误判 |

---

## R9. 界面需要插件新增什么（契约 2.1.0 → 2.2.0）

**决定**：新增三个导出函数（只增不改，MINOR）：

| 函数 | 时机 | 输入 | 输出 |
|------|------|------|------|
| `SetInstallPathLocked <1\|0> <原因文本>` | UI 线程，`ShowWelcome` 之前 | 锁定标志 + 要显示在路径框下方的说明（已本地化） | 无 |
| `SetScopeSelector <1\|0> <all\|current>` | UI 线程，`ShowWelcome` 之前 | 是否显示范围选择、默认选项 | 无 |
| `GetInstallScope` | UI 线程，`ShowWelcome` 返回 `next` 之后 | — | `all` \| `current` |

**理由**：

- `ShowWelcome` 的返回值顺序不能改（改顺序 = MAJOR），所以范围选择结果用独立函数取回。
- 锁定路径与升级说明是同一件事的两面：路径框禁用 + 下方一句「将自动卸载旧版本、保留配置、安装位置不变」。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 给 `ShowWelcome` 加第 3 个返回值 | 压栈顺序变化，MAJOR，破坏所有既有调用方 |
| 改 `Init` 的签名 | 同样破坏调用方；且 `Init` 在 `.onGUIInit` 里调用，早于旧版本信息可用 |
| 用 NSIS 侧的 `ReadINIStr` / 全局变量传参 | NSIS 与插件之间没有共享变量通道，现有约定就是插件导出函数 |

---

## R10. 构建脚本与测试如何改造

**决定**：

- `scripts/build.ps1` 去掉 `-InstallMode`（不再产 `setup-user.exe`），只产 `setup.exe`；`INSTALL_MODE` 这个 `!define` 从
  `installer.nsi` 中消失，改为运行时变量 `$InstallScope`。
- `tests/smoke/helpers/Smoke.psm1` 中 `Get-TestInstaller` 的文件名从 `setup-user-hooks*.exe` 改为 `setup-hooks*.exe`。
- 新增测试：`LegacyUpgrade.Tests.ps1`（清理四条路径）、`InstallScope.Tests.ps1`（范围与路径锁定）。
- 旧版本夹具：`tests/fixtures/legacy/` 下用最小 `.nsi` 编出三个「假旧卸载器」——
  正常（删自己的键 + 写标记文件）、返回 1、挂起 90 秒；第四种「文件缺失」不需要编造，
  直接把测试注册项的 `UninstallString` 指向一个不存在的路径即可。测试构建通过
  `ABCD_LEGACY_UNINST_KEY` 把探测点指向 `HKCU\Software\ABCDTest\Legacy`，绝不触碰真实注册项。

**理由**：原则 V 要求「一键构建 + 自动化冒烟」。四个夹具正好对应 spec SC-005 的四种失败情况。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 用真实旧安装包做夹具 | 需要分发一个 100 MB 的旧包，且无法构造「返回非零」「挂起」等分支 |
| 只测成功路径 | SC-005 明确要求四种失败情况都覆盖 |

---

## R11. 提权后 `HKCU` 的语义

**决定**：机器级安装（提权进程）清理用户级旧版时，只在 **`/FI "USERNAME eq <当前登录用户>"`** 的前提下进行；
清理不到的用户级副本一律保留，且**不算失败**。

**理由**：「当前登录用户」用 `%USERNAME%` 取，但提权可能用的是另一个管理员账户——此时 `HKCU` 根本指向那个账户的蜂巢，
我们既看不到也清不掉目标用户的副本。spec 的边界情况已按此写入。

**放弃的替代方案**：

| 方案 | 为什么不选 |
|------|-----------|
| 用 `WTSQueryUserToken` 模拟登录用户 | 需要额外权限与大量 `System::Call`，收益仅是「多清一个用户副本」 |
| 枚举 `HKEY_USERS` 逐个清理 | 越权且危险：会删掉其他用户的安装 |
