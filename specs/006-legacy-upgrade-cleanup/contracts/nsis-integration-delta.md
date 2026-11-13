# Contract delta: NSIS 脚本集成（安装范围、路径锁定、旧版本清理）

基线：[001 contracts/nsis-integration.md](../../001-modern-installer-ui/contracts/nsis-integration.md)、
[002 nsis-integration-delta.md](../../002-modern-uninstaller-ui/contracts/nsis-integration-delta.md)。
本文件只列**变化**。

## 1. 构建期定义的变化

| 定义 | 之前 | 之后 |
|------|------|------|
| `INSTALL_MODE` | `machine` \| `user`，编译期决定范围 | **删除**。范围改为运行期变量 `$InstallScope` |
| `LEGACY_UNINST_KEYS` | — | 新增。分号分隔的卸载注册项 ID，默认 `6e77d8c4-a51d-50a2-8d0d-bc2b82019990`（早期安装包） |
| `LEGACY_PRODUCT_KEYS` | — | 新增。同上，对应的产品键 ID |
| `LEGACY_EXES` | — | 新增。同上，对应的主程序文件名，默认 `geekgeekrun.exe` |
| `LEGACY_EXIT_CODE` | — | 新增，默认 `5`（提权被拒绝），见 §5 |

`OUTFILE` 仍然是 `dist\setup.exe`（不再有 `setup-user.exe`）。

## 2. 新增的节与函数

```nsis
; installer/include/InstallScope.nsh
Var InstallScope        ; "machine" | "user"，全流程唯一事实来源
Var InstallScopeUi      ; "1" = 显示范围选择界面
Var InstallScopeParam   ; "/allusers" | "/currentuser" | ""
Function DuiScopeInit              ; .onInit 最前面：解析参数、探测旧版本、决定范围、自举提权
Function DuiScopeApply             ; 按 $InstallScope 设置 SetShellVarContext / regRoot / 默认 $INSTDIR
Function DuiScopeWriteRecord       ; 写 InstallScope 注册表值
Function un.DuiScopeRead           ; 卸载程序读回自己的范围
Function DuiScopeElevate           ; ExecShell "runas" + Quit（安装与卸载共用，卸载侧为 un. 前缀）
Function DuiValidateLockedPath     ; 锁定路径的只读校验 + 父目录写探针（FR-032，见 §3a）

; installer/include/Legacy.nsh
Function DuiLegacyDetect           ; HKLM 优先、HKCU 其次，填充 $Legacy* 变量
Function DuiLegacyCleanup          ; 清理一条旧版本；结果追加到 $LegacyLog
```

## 3. `Section "Install"` 的插入点

```nsis
Section "Install" SEC_INSTALL
  ${If} ${Silent}
    ${DuiHook} before_progress
  ${EndIf}
  ${DuiHook} before_extract          ; 钩子点 2：旧版本仍然完整（打包者可读取做迁移）

  ${DuiStage} stage.prepare
  ; ...（原有的 CreatedInstDir / 写在 $INSTDIR 之前的部分保持不变）...

  ${If} $LegacyFound == "1"          ; 无旧版本时不新增阶段（FR-044 / SC-004：阶段序列不变）
    ${DuiStage} stage.legacy         ; 新增阶段：清理旧版本；双旧版时追加 (n/2)
    StrCpy $LegacyLog ""
    Call DuiLegacyCleanup            ; 失败只累积到 $LegacyLog，不中断
  ${EndIf}

  StrCpy $CreatedInstDir "0"         ; 必须在清理之后重算（旧版本可能就在 $INSTDIR）
  ${IfNot} ${FileExists} "$INSTDIR\*.*"
    StrCpy $CreatedInstDir "1"
  ${EndIf}
  SetOutPath "$INSTDIR"
  FileOpen $DuiLog "$INSTDIR\dui-install.log" w
  FileWrite $DuiLog "; ${PRODUCT_NAME} ${PRODUCT_VERSION} install log ..."
  FileWrite $DuiLog "$LegacyLog"     ; 注释行，卸载程序忽略
  ; ...（原有流程不变）...
SectionEnd
```

**顺序约束**：清理必须晚于钩子点 2、早于 `FileOpen $DuiLog`（日志文件本身位于 `$INSTDIR`，见 research R7）。

**清理的范围维度**（与「来源」正交，见 data-model §3）：本次安装为机器级时，除了决定范围的那条记录，
MUST 再去 HKCU 找一次用户级记录并清理（FR-007）；用户级安装不碰 HKLM。

**检测规则**（`DuiLegacyDetect`）

| 规则 | 依据 |
|------|------|
| 先 HKLM 全部来源，再 HKCU 全部来源；HKLM 命中即本次范围 = machine | FR-006 |
| 卸载项存在但 `DisplayName` 为空 → 视为不存在（残留空键，不是安装） | — |
| `UninstallString` 缺失或解析不出可执行文件 → 仍判定为旧版本，走 `dead-key` 分支 | FR-042 |
| 读取注册表出错（权限被拒、项被同时删除）→ 按「没有旧版本」继续，不中止 | FR-013 |
| 两台来源同时命中时，机器级的先清理，用户级的后清理 | research R11 |

## 3a. 锁定路径的校验（FR-032）

检测到旧版本时路径不可编辑，因此**在欢迎页之前**就把这条路径验掉：

```nsis
; .onInit，DuiScopeInit 之后、DuiPreflight 之前
${If} $LegacyFound == "1"
  Call DuiValidateLockedPath        ; 只读检查 + 父目录写探针（见下）
  ${If} $R9 != "ok"
    MessageBox MB_OK|MB_ICONSTOP "$(err.pathlocked)$\r$\n$INSTDIR" /SD IDOK
    SetErrorLevel 5
    Quit
  ${EndIf}
${EndIf}
```

- **不复用 `DuiValidate`**。它对 `$INSTDIR` 的写探针会在目录里创建 `.dui-write-probe`，而升级时 `$INSTDIR` 正是旧版本的安装目录——
  那等于在用户点「开始安装」之前就往旧版本目录里写东西，违反 FR-011。它还会把「目录非空」判成 `nonempty`，
  而升级目标天然非空，照搬会让所有同目录升级直接退出。
- `DuiValidateLockedPath`（定义在 `InstallScope.nsh`）只做四件事：盘符存在、`$INSTDIR` 存在（不存在视为 ok，说明旧记录已残留）、
  剩余空间 ≥ 所需 + 10 %、**在 `$INSTDIR` 的父目录**创建并删除一个零字节探针。返回 `ok | space | readonly | invalid`。
- 父目录探针的残余盲区：旧目录本身只读而父目录可写时这里查不出来，会在第一次 `DuiFile` 失败时由既有的重试/中止路径兜住。
  这是有意的取舍——宁可漏报，也不能提前写进旧版本目录。
- 不改插件契约（`validate` 回调仍然只在欢迎页被插件调用）。
- 静默模式同样执行，只设退出码 5，不弹框。
- 旧版本此时**一个字节都没动**（清理尚未开始），满足 FR-032 的「旧版本保持原样」。

## 4. 回调的变化

| 回调 | 变化 |
|------|------|
| `.onInit` | 最前面调用 `DuiScopeInit`；随后按结果可能 `Quit`（已提权自举 / 拒绝提权）。`SetShellVarContext`、`SetRegView` 改由 `DuiScopeApply` 设置 |
| `DuiAgreementCheck` | 命中旧版本时直接返回 `skip`（与已安装标记文件 OR 关系，FR-023） |
| `WelcomeCreate` | `ShowWelcome` 之前调用 `SetInstallPathLocked` 与 `SetScopeSelector`；返回 `next` 后调用 `GetInstallScope` 覆盖 `$InstallScope`（仅当未命中旧版本） |
| `.onInstFailed` | 清理发生过时改用 `$(err.legacy)` 文案（FR-043）；静默时只设退出码 |
| `un.onInit` | `Call un.DuiScopeRead` 决定范围；需要提权且未提权时 `un.DuiScopeElevate` 后 `Quit` |
| `Section "Uninstall"` | 不改动；`$KeepConfig` 语义保持 |

## 5. 退出码

| 码 | 含义 | 来源 |
|----|------|------|
| 0 | 成功（包括清理失败的升级） | 现有 |
| 2 | 用户取消 | 现有 |
| 3 | 不满足系统要求 | 005 |
| 4 | **新增**：需要管理员权限但提权被拒绝 / 无法提权 | 本 feature |
| 5 | **新增**：路径被锁定（升级）且校验失败，安装中止 | 本 feature |

`4` 与 `5` 在静默模式下同样生效，且都不修改系统上的任何内容。

## 6. 静默（`/S`）

- 清理照常执行，与交互模式**完全相同**（spec FR-021）。
- 不存在任何用户可见输出：不弹框、不显示阶段文字（`DuiStage` 已经 `IfNot Silent` 保护）。
- 退出码规则见 §5。
