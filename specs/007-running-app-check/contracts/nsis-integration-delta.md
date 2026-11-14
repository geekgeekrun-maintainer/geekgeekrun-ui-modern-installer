# NSIS 集成增量：运行中产品检查

`installer/include/RunningApp.nsh` 新增四个宏；`installer.nsi` 在四个检查点插入。静默与交互走不同宏，不能互换。

## 宏

| 宏 | 用途 | 行为 |
|----|------|------|
| `DuiRunningAppDetect` | 探测 | `DuiInstaller::IsProductRunning "${PRODUCT_EXE}"` → `$DuiRunningPresent = "1" / "0"` |
| `DuiRunningAppStopSilent` | 静默停止 | 探测；运行中则 `PRODUCT_QUIT_ARGS`（若定义）→ `taskkill /IM` → `Sleep 2000` → 探测 → `taskkill /F /IM` → `Sleep 1000` → 探测 |
| `DuiRunningAppEnsureSilent` | 静默入口 | `StopSilent`；仍运行则 `SetErrorLevel 6` + `Quit` |
| `DuiRunningAppPrompt` | 交互提示 | 探测；运行中则 `ShowRunningApp`；`cancel` → `DuiInstaller::Close` + `Quit`；`gone` → `Sleep 500` → 再探测，仍运行则继续循环 |

`$DuiRunningPresent` 是全局变量（`Var`），宏内只写 `"1"` / `"0"`；宏会 `Push` / `Pop` 自己用到的 `$0`。

## 插入点

| 文件位置 | 场景 | 调用 |
|----------|------|------|
| `.onInit`，`DuiPreflight` 之后 | 静默安装 | `DuiRunningAppEnsureSilent` |
| `.onGUIInit` | 注册回调 | `running_quit` → `DuiRunningAppQuit`，`running_kill` → `DuiRunningAppKill` |
| `WelcomeCreate`，路径校验通过之后 | 交互安装 / 重装 | `DuiRunningAppPrompt` |
| `Section "Install"`，`${Else}`（非静默）开头 | 欢迎页停留期间产品可能被再次启动 | `DuiRunningAppPrompt` |
| `un.onInit` | 静默卸载 | `DuiRunningAppEnsureSilent` |
| `un.onGUIInit` | 注册回调 | `un.DuiRunningAppQuit` / `un.DuiRunningAppKill` |
| `un.ConfirmCreate`，收到 `start` 之后 | 交互卸载 | `DuiRunningAppPrompt` |
| `Section "Uninstall"`，`${Else}` 开头 | 确认页停留期间产品可能被再次启动 | `DuiRunningAppPrompt` |

所有插入点都在写入 / 删除任何文件之前，也在钩子点 1 / 7 之前。

## 脚本回调

```nsis
Function DuiRunningAppQuit
  !ifdef PRODUCT_QUIT_ARGS
    ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
      Exec '"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_QUIT_ARGS}'
    ${EndIf}
  !endif
  Exec '"$SYSDIR\taskkill.exe" /IM "${PRODUCT_EXE}"'
FunctionEnd

Function DuiRunningAppKill
  Exec '"$SYSDIR\taskkill.exe" /F /IM "${PRODUCT_EXE}"'
FunctionEnd
```

卸载侧 `un.` 版本完全相同。启动进程只用 `Exec`（CreateProcess），不用 `ExecShell` / `ShellExecuteEx`。

## 构建定义

- `PRODUCT_EXE`：既有定义，用于探测与 `taskkill`。
- `PRODUCT_QUIT_ARGS`：可选。`scripts/build.ps1` 只为 `demo` payload 定义 `--installer-request-quit`；未定义时
  跳过优雅退出这一步，`taskkill` 是第一步。

## 退出码

| 码 | 含义 | 是否本次新增 |
|----|------|--------------|
| 0 | 正常完成 / 用户取消（交互） | 否 |
| 1 | 安装失败 | 否 |
| 3 | 不满足系统要求（005） | 否 |
| 4 | 提权被拒（006） | 否 |
| 5 | 锁定路径不可用（006） | 否 |
| **6** | 静默运行中产品正在运行且无法停止；未写入任何内容 | **是** |

## 演示产品（只在测试 / demo 构建）

- `abcd.exe --installer-request-quit`：向已运行的实例投递 `WM_CLOSE` 后自身退出；没有实例时直接退出。
- `abcd.exe --ignore-installer-request-quit`：测试专用，窗口拒绝 `WM_CLOSE`，用于覆盖 `/F` 兜底与退出码 6。
  正式构建不传该参数。
