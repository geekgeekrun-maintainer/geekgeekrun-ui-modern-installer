# NSIS Integration Delta

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

## 构建期定义

| 定义 | 来源 | 默认（演示） | 说明 |
|------|------|--------------|------|
| `UNINSTALL_DONE_URL` | 产品配置 `uninstallDoneUrl` | `http://example.com/uninstall-survey` | 卸载完成页要打开的反馈网址 |
| `UNINSTALL_DONE_SEP` | `build.ps1`：网址含 `?` 时为 `&`，否则 `?` | `?` | 追加查询参数时使用 |
| `UNINSTALL_FEEDBACK` | `build.ps1`：网址非空为 `1`，否则 `0` | `1` | 是否显示完成页复选框 |
| `PRODUCT_BUILD` | 产品配置 `buildVersion` ← `build-info.json` | 未定义 | footer 的 `(<构建号>)` |
| `PRODUCT_COMMIT` | 产品配置 `buildHash` ← `build-info.json` | 未定义 | footer 的提交，显示前 6 位 |
| `PRODUCT_PRE_UNINSTALL_ARGS` | 产品配置 `preUninstallArgs` | 未定义 | 例如 `--uninstall`；未定义时跳过预卸载 |
| `PRODUCT_PRE_UNINSTALL_TIMEOUT_MS` | 产品配置 `preUninstallTimeoutMs` | `60000` | 等待命令退出的上限 |

`build.ps1` 只在 `-ProductConfig` / `-ProductVersion` 触发产品定义生成时输出上述定义；演示构建使用 `installer.nsi` 的默认值（无预卸载、无构建号/提交）。

## 卸载流程顺序（重要）

```text
un.ConfirmCreate
  ShowUninstallConfirm -> start | cancel
  if cancel: Quit（不执行预卸载）
  un_before_progress (hook 7)
  （不再调用 DuiRunningAppPrompt）

Section "Uninstall"
  if silent: un_before_progress (hook 7)
  un.stage.stop
  Call un.DuiStopProduct          ; 预卸载：--uninstall（命令内部 5s + taskkill）-> 限时等待 -> 兜底 taskkill
  if silent: DuiRunningAppEnsureSilent（兜底，失败退出码 6）
  else:      DuiRunningAppPrompt（兜底对话框，取消则退出且不删除）
  un_before_delete (hook 8)
  un.stage.delete / un.stage.shortcut / un.stage.registry / un.stage.config
  （删除与保留选择逻辑保持不变）
```

- `un.onInit` 不再执行静默的 `DuiRunningAppEnsureSilent`；它移到区段里的预卸载之后。
- 交互式运行中对话框从确认页移到过程页；它的“取消”仍然直接退出，什么都不删除。
- 预卸载命令只停止产品，不删除文件；所有删除仍在 `DuiRemoveLogged` 与后续阶段。

## 预卸载（`installer/include/PreUninstall.nsh`）

`Function un.DuiStopProduct`，仅在 `!ifdef PRODUCT_PRE_UNINSTALL_ARGS` 时执行：

1. 若 `$INSTDIR\${PRODUCT_EXE}` 存在，用 `CreateProcessW`（`CREATE_NO_WINDOW`）启动
   `"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_PRE_UNINSTALL_ARGS}`。
2. 命令自己完成“优雅停止 → 等待 5 秒 → `taskkill /F /IM`”，然后退出。
3. 安装器用 `GetExitCodeProcess` + `WaitMs 100`（静默/BASELINE `Sleep 100`）轮询，直到退出或
   `PRODUCT_PRE_UNINSTALL_TIMEOUT_MS` 到达。
4. 启动失败、非 0 退出码或超时：安装器用 `CreateProcessW` 运行
   `taskkill.exe /F /IM "${PRODUCT_EXE}"` 兜底，再等待约 1s；退出码 0 视为命令已完成自己的停止流程。
5. 所有失败只写 `DetailPrint`，不中止。

演示构建没有 `PRODUCT_PRE_UNINSTALL_ARGS`，所以行为与 2.3.0 一致。

## 确认页

- `un.ConfirmCreate` 不变地取得 `start|cancel` 与 `1|0`。
- 确认对话框完全在插件内部处理；NSIS 看不到“用户是否在对话框里按了取消”。
- 运行中对话框移出此函数。

## 过程页（占位插图 + 自动完成）

- `un_progress.xml`：402px hero（`hero.jpg` + `un.progress.bye` + `RecycleIcon`）+ 14px `ShimmerProgress` + 74px `lbl_status`；没有调查控件、没有 `btn_next`、没有 `GradientBar` 标题条。
- `AttachUninstallProgress` 仍然在区段结束时由 `AdvanceTimer` 按下隐藏的 NSIS Next，进入 `un.DoneCreate`。
- `ShowUninstallDone`：把进度推到 100%、等动画结束后直接显示完成页；不等待用户、不发送问卷。
- 状态文字仍由 `${DuiUnStage}` / `${DuiUnProgress}` 驱动；关闭按钮在卸载期间禁用。

## 完成页（`un.DoneCreate`）

```nsis
Function un.DoneCreate
  DuiInstaller::SetUninstallFeedbackEnabled ${UNINSTALL_FEEDBACK}
  DuiInstaller::ShowUninstallDone
  DuiInstaller::GetUninstallFeedback
  Pop $UninstallFeedback
  ${DuiHook} un_done_closed
  DuiInstaller::Close
  ${If} "${UNINSTALL_FEEDBACK}" == "1"
  ${AndIf} $UninstallFeedback == "1"
    Call un.FeedbackUrl
    Call un.OpenFeedbackUrl   ; 生产路径调用 DuiInstaller::OpenUrl，经 Explorer 进程的 Shell COM 打开
  ${EndIf}
FunctionEnd
```

- 不再调用 `GetUninstallSurveyText`；没有问卷摘要。
- 未勾选或产品未配置反馈网址时，`$TEMP\abcd-uninstall-url.txt` 不存在。
- 浏览器启动通过插件 `DuiInstaller::OpenUrl`（`IShellWindows` → 桌面 `ShellBrowserWindow` 的 `IShellDispatch2::ShellExecute`）在 Explorer 进程内执行，不落盘临时文件、不受 Explorer 命令行约 260 字符截断限制，也不经过 shell（工程约定 §1）；Native UI 完成页也复用 `un.OpenFeedbackUrl`。

## `un.FeedbackUrl`

替代原 `un.SurveyUrl`，输出到 `$0`：

```text
<UNINSTALL_DONE_URL><UNINSTALL_DONE_SEP>body=<encoded body>
# body（LF 换行；空格编码为 +，斜杠编码为 %2F）：
# \n\n\n-----\n版本号：<version>(<build>)\n提交：<buildHash 前 6 位>\n操作系统信息: `Windows_NT` / `<release>` / `<arch>`
```

- 只追加 `body` 查询参数，不再附带 `os` / `version` / `product` / `title` 参数。
- `body` 组成（NSIS 侧使用 `installer/lang/*.nsh` 的 `un.fb.version` / `un.fb.commit` / `un.fb.os_info`）：
  ```text
  \n\n\n-----\n版本号：<version>(<build>)\n提交：<PRODUCT_COMMIT 前 6 位>\n操作系统信息: `Windows_NT` / `<major>.<minor>.<build>` / `<arch>`
  ```
  架构值映射为 `x64` / `arm64` / `ia32`；缺少 `PRODUCT_BUILD` 时省略 `(<build>)`，缺少 `PRODUCT_COMMIT` 时省略“提交”整行。
- `body` 用 `un.UrlComponent`（`UrlEscapeW` + UTF-8）编码后，将空格编码 `%20` 转为 `+`、斜杠转为 `%2F`，与可正常打开的 GitHub Discussions 链接一致。

## 静默卸载

- 不创建 custom 页，不加载插件，不显示任何界面。
- 仍在区段开头执行预卸载（`Sleep` 版本）与运行中兜底；失败退出码 6，且不删除文件。
- 不发送问卷、不打开网址；数据保留（`$KeepConfig = "1"`）。

## 移除的旧行为

- `POST http://127.0.0.1/uninstall_survey`：不再发送。
- 过程页调查表单、`btn_next`、Alt+N、“下一步”解锁逻辑：移除。
- `un.onInit` 的静默运行中检查：移到区段内预卸载之后。
