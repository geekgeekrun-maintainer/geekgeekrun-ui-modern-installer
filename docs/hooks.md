# 生命周期钩子：打包说明

在安装 / 卸载流程的 12 个固定时刻执行你配置的命令（产品主程序的命令行功能、系统自带程序、批处理），把安装信息交给命令，
并根据命令留下的返回值、标准输出和结构化结果决定后续：继续、只记录、提示用户、中止（安装中止会回滚）。

设计与验收：[specs/003-lifecycle-hooks](../specs/003-lifecycle-hooks/spec.md)。运行器契约：[hookrunner-contract.md](hookrunner-contract.md)。

## 1. 快速开始

1. 新建一个 `.nsh`（可以从 [installer/hooks.nsh](../installer/hooks.nsh) 复制），为需要的钩子点写 `HOOK_<名称>_CMD`：

   ```nsis
   !define HOOK_after_extract_CMD    '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
   !define HOOK_un_before_delete_CMD '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
   ```

2. 构建：`./scripts/build.ps1 -Hooks path\to\my-hooks.nsh`。路径可以是相对路径，也可以是仓库外的绝对路径；
   输出文件名追加 `-withhooks`，例如 `-Hooks C:\pkg\my-hooks.nsh`
   得到 `dist\setup-withhooks.exe`（`dist\` 已被 git 忽略）。
3. 安装、卸载各一次，查看 `%TEMP%\<产品名>-setup-hooks.log` 与 `%TEMP%\<产品名>-uninstall-hooks.log`
   （产品名即 `PRODUCT_NAME`，演示产品为 `ABCD`）。静默卸载：`uninstall.exe /S` 会把自己复制到临时目录以 `Un.exe` 运行，
   检查结果前请等 `Un.exe` 结束。

一个钩子都不配置时，安装包与以前完全相同（不含 `HookRunner.dll`，不生成任何钩子代码）。

## 2. 钩子点

| # | 名称 | 时刻 | 此时的状态 | 位置 | 静默（`/S`）时 |
|---|------|------|------------|------|----------------|
| 1 | `before_progress` | 点击“开始安装”并通过路径校验后，进入进度页前 | 未写入任何内容 | 首页 | 安装区段开头 |
| 2 | `before_extract` | 进度页上，开始释放文件前 | 未写入任何内容；**已安装的旧版本仍然完整**（清理发生在本点之后，打包者可以在这里读取旧版本的数据做迁移） | 进度页 | 同左 |
| 3 | `after_extract` | 文件释放完毕 | 文件已在，注册表未写 | 进度页 | 同左 |
| 4 | `after_registry` | 卸载注册表项写完 | 文件、注册表都在 | 进度页 | 同左 |
| 5 | `finish_shown` | 完成页已显示 | 安装成功 | 完成页 | 安装成功后 |
| 6 | `finish_closed` | 点击“立刻启动 / 完成安装”后，打开 Readme / 网页与启动产品之前（完成页右上角关闭按钮已禁用，不会触发） | 安装成功，用户选择已知 | 完成页 | 5 之后 |
| 7 | `un_before_progress` | 点击“开始卸载”后，进入卸载进度页前 | 未删除任何内容 | 确认页 | 卸载区段开头 |
| 8 | `un_before_delete` | 卸载进度页上，开始删除前 | 产品完整 | 进度页 | 同左 |
| 9 | `un_after_delete` | 产品文件删除完毕 | **主程序已不存在**，注册表在 | 进度页 | 同左 |
| 10 | `un_after_registry` | 卸载注册表项删除完毕 | 文件、注册表都已删除 | 进度页 | 同左 |
| 11 | `un_done_shown` | 卸载完成页已显示 | 卸载完成 | 完成页 | 卸载成功后 |
| 12 | `un_done_closed` | 点击卸载完成页按钮后，打开网页前 | 卸载完成 | 完成页 | 11 之后 |

- 每个点一次运行最多执行一次、严格按顺序；同一时刻只有一个钩子在运行。钩子点 1 / 7 因中止回到页面后，用户再次点击会再执行一次。
- 卸载时，specs/008 的预卸载命令（产品配置的 `--uninstall`、5 秒等待与 taskkill 兜底）在钩子点 7 之后、钩子点 8 之前执行；
  钩子点 8 看到的仍是完整的产品文件，但产品进程应已被停止。
- **静默模式**也会按顺序执行全部 12 个点，上下文中 `silent=1`，用户选择取静默安装的默认值。
- 页面上的钩子点（1、5、6、7、11、12）运行时用户在等待：页面暂不可用、显示“后台工作中”光标、窗口仍可拖动。请保持在几秒内；
  耗时的工作放到区段内的钩子点（2–4、8–10），进度页显示阶段文字，动画照常。

## 3. 配置项

```nsis
!define HOOK_<name>_CMD      '<命令行>'          ; 必填
!define HOOK_<name>_TIMEOUT  60000               ; 毫秒；默认 区段内 120000 / 页面 15000
!define HOOK_<name>_OK       "0,3"               ; 成功返回值；默认 "0"
!define HOOK_<name>_ONFAIL   abort               ; abort | ignore | ask；默认 区段内 abort / 页面 ignore
!define HOOK_<name>_STAGE    hook.stage.foo      ; 进度页阶段文字（LangString 名）；默认 hook.stage.default
!define HOOK_<name>_KEEP     "license_id"        ; 要保留给后续钩子与卸载程序的结果键
!define HOOK_<name>_HANDLER  OnFoo               ; 你自己的处理函数（卸载钩子点用 un. 前缀）
!define HOOK_FILES_DIR       "${__FILEDIR__}\bin" ; 随安装包和卸载程序携带的辅助文件目录
```

命令行中可用的变量：

| 变量 | 内容 |
|------|------|
| `$DuiHookCtx` | 上下文文件路径 |
| `$DuiHookResult` | 结果文件路径（执行前已删除） |
| `$DuiHookDir` | `HOOK_FILES_DIR` 释放到的目录（`setup.exe` 与 `uninstall.exe` 都会释放） |
| `$INSTDIR`、`$SYSDIR`、`$WINDIR`、`$TEMP` 等 | NSIS 内置变量 |
| `${PRODUCT_NAME}`、`${PRODUCT_DIR}`、`${PRODUCT_EXE}`、`${PRODUCT_VERSION}` | 构建期定义（`scripts/build.ps1`；演示产品为 `ABCD`、`abcd`、`abcd.exe`、`1.0.0`），钩子文件中可直接使用 |

安装程序是 32 位进程：`"$SYSDIR\reg.exe"` 实际运行的是 `SysWOW64` 中的 32 位版本，写 `HKLM\Software` 会落到 32 位视图
（`WOW6432Node`）。要写 64 位视图请给 `reg.exe` 加 `/reg:64`，或改用 `"$WINDIR\Sysnative\…"`。`HKCU\Software` 不受影响。

**不要把用户输入的信息拼进命令行**：从上下文文件或环境变量读取。`$INSTDIR` 可以放在命令行中（加引号；Windows 路径不可能含双引号）。

**LangString 与处理函数**写在 `!macro DuiHookHandlers … !macroend` 里（installer.nsi 会在语言与钩子变量就绪后展开它）。
卸载钩子点用的阶段文字 LangString 名必须以 `un.` 开头。

## 4. 命令拿到的信息

**上下文文件**（`$DuiHookCtx`，UTF-16LE INI）的 `[context]` 段：

| 键 | 说明 |
|----|------|
| `hook`、`hook_index` | 钩子点名称、序号 |
| `flow` | `install` / `uninstall` |
| `silent` | `1` / `0` |
| `program`、`cmdline` | 安装 / 卸载程序自身的路径、启动命令行 |
| `install_dir`、`install_mode` | 安装路径、`user` / `machine`（运行期决定：默认 `user`，`/allusers` 或升级时跟随旧版本则为 `machine`，见 specs/006-legacy-upgrade-cleanup） |
| `language`、`product_name`、`product_version` | LANGID（2052 / 1033）、产品名、版本 |
| `agreed` | 是否已接受协议（安装钩子点均为 `1`） |
| `desktop_shortcut` | 首页“创建桌面快捷方式”的选择（钩子点 1 起已知；静默为 `1`）；卸载时来自安装记录 |
| `finish_action` | 完成页的选择 `launch` / `finish`；钩子点 6 之前为 `unknown`；卸载时来自安装记录 |
| `open_readme`、`open_website` | 安装：完成页选项（`1` / `0`）；本产品分支不再提供 Readme 选项，`open_readme` 恒为 `0`；钩子点 6 之前为 `unknown`；静默为 `0` |
| `keep_config` | 卸载：是否保留配置（钩子点 7 起） |
| `uninstaller_original` | 卸载：`uninstall.exe` 原位置（卸载程序运行在临时副本中） |
| `work_dir`、`hook_dir`、`result_file`、`log` | 工作目录、辅助文件目录、结果文件、钩子日志 |

另有 `[results]` 段（本次运行中前面各钩子的 `<hook>.status`、`<hook>.exit_code` 与其结果键 `<hook>.<key>`）和 `[kept]` 段
（保留下来的值，卸载时包含安装时保留的值）。

**环境变量**：`[context]` 的每个键也以 `DUI_HOOK_<键名大写>` 提供，例如 `DUI_HOOK_INSTALL_DIR`；另有 `DUI_HOOK_CONTEXT`、
`DUI_HOOK_RESULT`。批处理中请用延迟展开读取（`setlocal EnableDelayedExpansion` 后写 `!DUI_HOOK_INSTALL_DIR!`），
这样路径中的 `&`、`%`、`^` 不会被当作命令解析。

**工作目录**：安装目录存在时为安装目录，否则为临时目录。

## 5. 命令留下的信息

1. **返回值**：默认只有 `0` 算成功（`HOOK_<name>_OK` 可增加）。
2. **结果文件**（可选，`$DuiHookResult`）。可写 UTF-8（有无 BOM 均可）、UTF-16 或 ANSI：

   ```ini
   [result]
   message=检测到 ABCD 正在运行，请先关闭它。
   action=abort
   keep.license_id=XYZ-123
   any_key=any value
   ```

   | 键 | 作用 |
   |----|------|
   | `message` | 失败 / 中止时显示给用户的文字（静默时写入日志） |
   | `action=abort` | 要求中止：**不论失败策略**都会中止 |
   | `keep.<key>` | 保留该值：后续钩子的 `[kept]` 段与卸载程序都能读到 |
   | 其它键 | 交给处理函数；后续钩子在 `[results]` 中以 `<hook>.<key>` 看到 |

3. **标准输出 / 标准错误**：写入钩子日志（各 64 KB）；stdout 的前 1000 个字符交给处理函数（`$DuiHookOutput`）。
   不要依赖 stdout 传递结构化数据（长度有限、编码不确定）。

## 6. 失败与后续处理

失败 = 无法启动、超时（会结束命令启动的整棵进程树）、返回值不在成功列表、或结果文件 `action=abort`。

| 策略 | 效果 |
|------|------|
| `abort` | 中止（效果见下表） |
| `ignore` | 只记录，继续 |
| `ask` | 显示原因与“重试 / 跳过 / 退出”；静默时按 `abort` |

“中止”的效果：

| 钩子点 | 效果 | 退出码 |
|--------|------|--------|
| 1 / 7 | 显示提示，留在首页 / 确认页，什么都没写 / 没删；静默时直接结束 | 静默 2 |
| 2–4 | 显示提示，回滚安装器已写入的文件、注册表、快捷方式 | 2 |
| 5、6 | 显示提示；安装已完成，不回滚 | 3 |
| 8 | 显示提示，停止卸载，什么都没删 | 2 |
| 9、10 | 显示提示，停止卸载；已删除的不会恢复 | 2 |
| 11、12 | 显示提示；卸载已完成 | 3 |

回滚只撤销安装器自己写入的内容。**命令自己在系统中创建的东西需要你在失败处理中或对应的卸载钩子中清理。**

### 处理函数

```nsis
!define HOOK_after_extract_HANDLER OnAfterExtract
!macro DuiHookHandlers
Function OnAfterExtract
  ; 可读：$DuiHookStatus (ok|timeout|error:N)  $DuiHookExit  $DuiHookOutput  $DuiHookOutcome (ok|failed)
  ;       ReadINIStr $0 "$DuiHookResult" "result" "<key>"
  ; 可改：$DuiHookDecision = continue | abort | ask （进入时为默认决定）；$DuiHookMessage（提示文字）
  ${If} $DuiHookExit == 3
    StrCpy $DuiHookDecision continue
    SetRebootFlag true
  ${EndIf}
FunctionEnd
!macroend
```

处理函数里用到的寄存器请自己 `Push` / `Pop`（钩子点 5、6 运行在 `FinishCreate` 中间）。

## 7. 注意事项

- **卸载钩子点 9–12 不能使用产品主程序**：它已被删除。需要主程序配合的卸载工作放在 7、8；或者把辅助程序放进 `HOOK_FILES_DIR`。
- 钩子点 1、2 时产品还没有安装，只能使用系统程序或 `HOOK_FILES_DIR` 中的辅助文件。
- **权限**：钩子命令以安装 / 卸载程序自身的权限与完整性级别运行；按“所有用户”安装时是管理员。需要以普通用户身份做的事
  （例如打开产品）不要放在钩子里（“立刻启动”沿用现有方式），或者交给产品首次启动时完成。
- **配置在构建时确定**：最终用户无法通过命令行参数、外部文件或注册表修改要执行的命令。
- 命令在隐藏窗口中运行，不能等待用户输入；需要交互的命令会因超时失败。
- 重复安装 / 覆盖安装时每个钩子点都会再执行一次，命令要能处理“已经做过”的情况。
- **反注册类命令放在 7、8 时要特别小心**：这两个点默认 `abort`，命令失败会让卸载停下、什么都不删。如果要删除的东西
  可能已经不在（用户手动删过、上次卸载中途失败），命令返回非 0 就会导致产品**无法卸载**。请让命令在“已经不存在”时也返回 0，
  或者为该点设 `ONFAIL ignore` / `ask`。例如 `reg.exe delete` 在值不存在时返回 1：
  `!define HOOK_un_before_delete_ONFAIL ignore`。删除整个键（不带 `/v`）可以不留下空键。
- 安装时记录（`$INSTDIR\dui-hooks-state.ini`）供卸载钩子读取安装时的信息，卸载结束时删除。

## 8. 示例

| 文件 | 内容 |
|------|------|
| [installer/hooks/examples/main-exe.nsh](../installer/hooks/examples/main-exe.nsh) | 产品主程序 `abcd.exe --hook <上下文> <结果>`（[demo-app/main.cpp](../demo-app/main.cpp)） |
| [installer/hooks/examples/system-exe.nsh](../installer/hooks/examples/system-exe.nsh) | 系统程序 `reg.exe` 写入 / 删除一个值 |
| [installer/hooks/examples/batch.nsh](../installer/hooks/examples/batch.nsh) + [bin/cleanup.bat](../installer/hooks/examples/bin/cleanup.bat) | 随卸载程序携带的批处理、`ask` 策略、自定义阶段文字 |
| [installer/hooks/test-hooks.nsh](../installer/hooks/test-hooks.nsh) | 自动化测试用：12 个点全部配置 |

## 9. 排查

钩子日志（UTF-16LE，每次运行追加，有分隔头）中每次执行一条记录：

```text
#3 after_extract  21:10:25
  command: "C:\...\abcd.exe" --hook "C:\...\hooks\context.ini" "C:\...\hooks\result.ini"
  work_dir: C:\Users\me\AppData\Local\Programs\abcd
  status: ok  exit code: 0  time: 120 ms
  [stdout] 0 bytes
  [stderr] 0 bytes
  [result file]
  ...
  outcome: ok  decision: continue -> continue
  message:
```

`status: error:<n>` 时下一行是系统给出的原因（例如找不到文件）。
