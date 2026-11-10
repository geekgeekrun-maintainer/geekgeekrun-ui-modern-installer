# Contract: NSIS 脚本集成

**Scope**: `installer/installer.nsi` 与 `installer/include/*.nsh` 必须遵守的结构与宏约定。

## 全局设置

```nsis
Unicode true
Target x86-unicode
RequestExecutionLevel admin
SetCompressor /SOLID lzma
ManifestDPIAware true                 ; 基线，随后被 !packhdr 合并的 PMv2 manifest 覆盖（research R2）
ManifestSupportedOS Win10             ; Win10/11
!packhdr "$%TEMP%\abcd-exehead.tmp" '"${MT_EXE}" -nologo -manifest "${__FILEDIR__}\manifest\dpi.manifest" -inputresource:"$%TEMP%\abcd-exehead.tmp";#1 -outputresource:"$%TEMP%\abcd-exehead.tmp";#1'
AutoCloseWindow true                  ; instfiles 完成后自动进入完成页
ShowInstDetails nevershow
!addplugindir "${PLUGIN_DIR}"         ; build.ps1 传入 DuiInstaller.dll 所在目录

LoadLanguageFile "${NSISDIR}\Contrib\Language files\English.nlf"      ; 必须第一个：其他语言回退英文
LoadLanguageFile "${NSISDIR}\Contrib\Language files\SimpChinese.nlf"
!include "lang\English.nsh"
!include "lang\SimpChinese.nsh"
```

`MT_EXE`、`PLUGIN_DIR`、`PRODUCT_NAME`、`PRODUCT_DIR`、`PRODUCT_EXE`、`PRODUCT_VERSION`、`PAYLOAD_NSH`、
`INSTALL_MODE`、`OUTFILE` 由 `build.ps1` 以 `/D` 传入。

**安装模式**（Constitution 技术约束：同时支持 per-user 与 per-machine）：`INSTALL_MODE=machine`（默认，
`RequestExecutionLevel admin`、`$PROGRAMFILES64`、HKLM、`SetShellVarContext all`）或 `INSTALL_MODE=user`
（`RequestExecutionLevel user`、`$LOCALAPPDATA\Programs`、HKCU、`SetShellVarContext current`，无需管理员，
自动化测试使用此模式）。

**Payload**：`PAYLOAD_NSH` 由 `scripts/gen-payload.ps1` 生成（每个子目录一行 `${DuiLogDir}`、每个文件一行
`${DuiFile}`），`build.ps1 -Payload demo|firefox|<dir>` 选择内容。

**manifest**：`!packhdr` 调用 `installer/tools/merge-manifest.ps1`（research R2 的实测结论），makensis 必须以
绝对路径指定 .nsi（`${__FILEDIR__}` 在相对路径下会拼错）。`/DBASELINE` 时不使用插件，改为经典 MUI2 界面作为体积对照（Constitution 原则 III 的口径）：
`!include MUI2.nsh`，页面 `MUI_PAGE_DIRECTORY` → `MUI_PAGE_INSTFILES` → `MUI_PAGE_FINISH`，
`MUI_LANGUAGE "English"` / `"SimpChinese"`，payload 与正式包相同。

## 页面编排

```nsis
Page custom WelcomeCreate
Page instfiles "" InstShow
Page custom FinishCreate
UninstPage instfiles                  ; 卸载界面不在本 feature 范围，使用原生
```

| 回调 | 行为 |
|------|------|
| `.onInit` | `InstallDir` 设为 `$PROGRAMFILES64\${PRODUCT_DIR}`；`SetRegView 64`；静默时不做 UI 相关事项 |
| `.onGUIInit` | `DuiInstaller::Init $LANGUAGE "${PRODUCT_NAME}" "${PRODUCT_DIR}"`；`GetFunctionAddress` + `RegisterCallback validate` |
| `WelcomeCreate` | `DuiInstaller::ShowWelcome`；`Pop $0`；`${If} $0 == cancel` → `Quit` |
| `InstShow` | `DuiInstaller::AttachProgress` |
| `FinishCreate` | `ShowFinish` → `Pop $0`（动作）`Pop $1`（快捷方式）→ `$1==1` 创建桌面快捷方式 → `$0==launch` 启动 → `DuiInstaller::Close` |
| `.onInstFailed` | 回滚（见下）→ `DuiInstaller::Close` |
| `.onInstSuccess` | 静默时创建桌面快捷方式（`${If} ${Silent}`） |
| `DuiValidate` | 见 `include/Validate.nsh`，写 `$R9` / `$R8` |

## 宏（`include/DuiInstaller.nsh`）

| 宏 | 展开后行为 |
|----|------------|
| `${DuiStage} <LangStringName>` | `${IfNot} ${Silent}` → `DuiInstaller::SetStage "$(<name>)"` |
| `${DuiFile} <src> <destName>` | 循环：`ClearErrors` → `SetOverwrite try` → `File` → 无错误则把 `$OUTDIR\<destName>` 追加到 `dui-install.log` 并跳出；有错误：静默时直接 `Abort`，否则 `DuiInstaller::AskRetry "$(err.write) $OUTDIR\<destName>"`，`retry` 继续循环，`abort` → `Abort` |
| `${DuiLogDir} <dir>` | 记录本次创建的目录到 `dui-install.log`（卸载时逆序 `RMDir`，非递归） |

**规则**：Section 中 MUST NOT 直接调用 `DuiInstaller::*`，只能经上述宏，保证静默安装时插件不被释放和加载
（Constitution 原则 I）。契约测试检查静默安装后 `$PLUGINSDIR` 中没有 `DuiInstaller.dll`。

## Section 顺序

```text
Section "Install"
  ${DuiStage} stage.prepare     ; 建目录、写卸载程序（WriteUninstaller）、写 dui-install.log 头
  ${DuiStage} stage.extract     ; 多个 ${DuiFile}
  ${DuiStage} stage.config      ; 卸载注册表项（DisplayName/Version/UninstallString/InstallLocation/EstimatedSize）
  ${DuiStage} stage.shortcut    ; 开始菜单快捷方式
SectionEnd
```

桌面快捷方式不在 Section 中创建，而是在完成页按用户选择创建（FR-043/044），静默时于 `.onInstSuccess` 创建。

## 回滚与卸载

- `uninstall.exe` 读取 `$INSTDIR\dui-install.log`：逆序删除文件、逆序 `RMDir`（非递归，非空则保留），
  删除注册表项与快捷方式，最后删除自身与日志。
- `.onInstFailed`：若 `uninstall.exe` 已写出 → `ExecWait '"$INSTDIR\uninstall.exe" /S _?=$INSTDIR'`，
  再删除 `uninstall.exe`；否则无需回滚。最后 `DuiInstaller::Close` + `Quit`。
- 界面模式下 NSIS 要等用户按 instfiles 页的 “取消” 才会调用 `.onInstFailed`；该页已隐藏，所以插件在
  `AskRetry` 返回 `abort`（或拦截到原生写入错误框）后自动按下它（见 plugin-contract）。
  `tests/smoke/Rollback.Tests.ps1` 覆盖界面与静默两条路径。

## 启动产品（FR-043）

```nsis
${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
  Exec '"$WINDIR\explorer.exe" "$INSTDIR\${PRODUCT_EXE}"'   ; 以非提升的当前用户身份启动（research R10）
${Else}
  DuiInstaller::ShowError "$(err.launch)"
${EndIf}
```
