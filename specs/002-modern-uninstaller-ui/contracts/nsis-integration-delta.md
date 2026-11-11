# Contract delta: NSIS 脚本集成（卸载部分）

```nsis
!define UNINSTALL_DONE_URL "http://example.com/uninstall-survey"  ; 可由 /DUNINSTALL_DONE_URL= 覆盖；打开时追加
                                                           ; ?os=..&version=..&product=..（URL 编码，un.SurveyUrl）
UninstPage custom un.ConfirmCreate
UninstPage instfiles "" un.InstShow
UninstPage custom un.DoneCreate
```

| 回调 | 行为 |
|------|------|
| `un.onInit` | 已有；`SetShellVarContext`、`SetRegView 64` |
| `un.onGUIInit` | `DuiInstaller::InitUninstaller $LANGUAGE "${PRODUCT_NAME}" "${PRODUCT_DIR}"`；失败 `Abort` |
| `un.ConfirmCreate` | `ShowUninstallConfirm` → `Pop $0`（动作）`Pop $KeepConfig`；`cancel` → `DuiInstaller::Close` + `Quit`（不打开 URL） |
| `un.InstShow` | `DuiInstaller::AttachUninstallProgress` |
| `Section "Uninstall"` | `${DuiUnStage}` 上报阶段；`${DuiUnProgress}` 上报百分比；`$KeepConfig == 0` 时删除 `$LOCALAPPDATA\${PRODUCT_NAME}`；被占用文件用 `Delete /REBOOTOK` |
| `un.DoneCreate` | `DuiInstaller::ShowUninstallDone`（阻塞）→ 通过 explorer 打开 `${UNINSTALL_DONE_URL}` → `DuiInstaller::Close` |
| `un.onUninstFailed` | `DuiInstaller::Close` |

静默（`/S`）：`un.onGUIInit` 与各页面回调不执行；Section 内所有插件调用都经 `${IfNot} ${Silent}` 宏保护；静默时 `$KeepConfig` 默认 `1`，
不发送问卷、不打开网址（FR-052）。
