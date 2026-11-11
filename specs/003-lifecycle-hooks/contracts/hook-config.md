# Contract: 钩子配置（面向打包者）

钩子在构建安装包时配置。新建一个 `.nsh` 文件，用 `!define` 声明需要的钩子点，构建时传入：

```powershell
./scripts/build.ps1 -Hooks installer/hooks.nsh
```

未声明 `HOOK_<name>_CMD` 的钩子点在编译期被排除：不执行、不增加体积；一个钩子都没有时，安装包里也不会有 `HookRunner.dll`。

## 钩子点名称

`before_progress`、`before_extract`、`after_extract`、`after_registry`、`finish_shown`、`finish_closed`（安装 1–6）；
`un_before_progress`、`un_before_delete`、`un_after_delete`、`un_after_registry`、`un_done_shown`、`un_done_closed`（卸载 7–12）。
时刻与静默时的位置见 [research.md R1](../research.md#r1-钩子在-12-个点的落点)。

## 配置项

```nsis
; 必填：命令行。可用 NSIS 变量；值来自用户输入的信息请从上下文 / 环境变量读取，不要拼进命令行。
!define HOOK_after_extract_CMD     '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
!define HOOK_after_extract_TIMEOUT 60000          ; 毫秒；默认 区段内 120000 / 页面 15000
!define HOOK_after_extract_OK      "0,3"          ; 成功返回值；默认 "0"
!define HOOK_after_extract_ONFAIL  abort          ; abort | ignore | ask；默认 区段内 abort / 页面 ignore（结果文件 action=abort 时总是中止）
!define HOOK_after_extract_STAGE   hook.stage.register   ; 进度页阶段文字（LangString 名）；默认 hook.stage.default
!define HOOK_after_extract_KEEP    "license_id"   ; 要保留给后续钩子与卸载的结果键
!define HOOK_after_extract_HANDLER OnAfterExtract ; 可选：自己的处理函数（卸载钩子用 un. 前缀）

!define HOOK_FILES_DIR "hooks\bin"                 ; 可选：随安装包与卸载程序携带的辅助文件目录 → $DuiHookDir
```

可用变量：

| 变量 | 内容 |
|------|------|
| `$DuiHookCtx` | 上下文文件路径（[hook-io.md](hook-io.md)） |
| `$DuiHookResult` | 结果文件路径（执行前已删除） |
| `$DuiHookDir` | 辅助文件目录（`HOOK_FILES_DIR` 释放到这里） |
| `$INSTDIR`、`$SYSDIR`、`$WINDIR`、`$PLUGINSDIR` 等 | NSIS 内置变量 |

## 处理函数

处理函数（以及阶段文字的 LangString）写在 `!macro DuiHookHandlers` 中：配置文件在钩子变量与语言加载之前被包含，
`installer.nsi` 在两者就绪后展开该宏（实现时确定）。

```nsis
!macro DuiHookHandlers
Function OnAfterExtract
  ; 可读：$DuiHookStatus (ok|timeout|error:N)  $DuiHookExit  $DuiHookOutput (stdout 前 1000 字符)  $DuiHookOutcome (ok|failed)
  ;       ReadINIStr $0 "$DuiHookResult" "result" "<key>"
  ; 可改：$DuiHookDecision = continue | abort | ask   （进入时为默认决定）；$DuiHookMessage
  ${If} $DuiHookExit == 3
    StrCpy $DuiHookDecision continue
    SetRebootFlag true
  ${EndIf}
FunctionEnd
!macroend
```

## 规则与限制

- 钩子点 1、2 时产品文件尚未写入；9–12 时产品文件已删除：这些点只能运行系统程序或 `$DuiHookDir` 中的辅助文件。
- 页面钩子点（1、5、6、7、11、12）运行期间用户在等待，超时请保持在几秒内；耗时操作放到区段内的钩子点。
- 命令在隐藏窗口中运行，不能等待用户输入。
- 按“所有用户”安装时命令以管理员身份运行。
- 静默安装 / 卸载时 12 个钩子点全部按顺序执行；`ask` 按 `abort` 处理；界面相关的提示改为写入钩子日志。
- 退出码：`2` = 被钩子中止（安装已回滚 / 卸载已停止）；`3` = 安装 / 卸载已完成但其后的钩子失败。
