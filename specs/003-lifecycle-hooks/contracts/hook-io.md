# Contract: 钩子命令的输入与输出

钩子命令通过三种方式拿到信息、通过两种方式回传结果。键的完整列表与各钩子点的可用性见 [data-model.md](../data-model.md) §3–§4。

## 输入

1. **上下文文件**：`$DuiHookCtx` 指向的 INI（UTF-16LE + BOM）。

   ```ini
   [context]
   hook=after_extract
   hook_index=3
   flow=install
   silent=0
   program=C:\Users\me\Downloads\setup.exe
   cmdline="C:\Users\me\Downloads\setup.exe"
   install_dir=D:\测试 目录\A&B %PATH%\abcd
   install_mode=user
   language=2052
   product_name=ABCD
   product_version=1.0.0
   agreed=1
   desktop_shortcut=1
   finish_action=unknown
   open_readme=unknown
   open_website=unknown
   work_dir=D:\测试 目录\A&B %PATH%\abcd
   hook_dir=
   result_file=C:\Users\me\AppData\Local\Temp\nsXXXX.tmp\hooks\result.ini
   log=C:\Users\me\AppData\Local\Temp\ABCD-setup-hooks.log
   [results]
   before_progress.status=skipped
   before_extract.status=ok
   before_extract.exit_code=0
   [kept]
   ```

2. **环境变量**：`[context]` 的每个键以 `DUI_HOOK_<键名大写>` 提供，例如 `%DUI_HOOK_INSTALL_DIR%`、`%DUI_HOOK_SILENT%`；
   另有 `DUI_HOOK_CONTEXT`、`DUI_HOOK_RESULT` 为两个文件的路径。批处理使用时请加引号：`"%DUI_HOOK_INSTALL_DIR%\x.dat"`。
3. **命令行**：打包者在 `HOOK_<name>_CMD` 中写的参数（通常只传两个文件路径）。

工作目录：`$INSTDIR` 存在时为 `$INSTDIR`，否则为上下文文件所在目录。

## 输出

1. **返回值**：默认 `0` 为成功，可用 `HOOK_<name>_OK` 增加其它成功值。
2. **结果文件**（可选）：写到 `$DuiHookResult`。编码可以是 UTF-8（有无 BOM 均可）、UTF-16 或 ANSI，安装器会统一转换。

   ```ini
   [result]
   message=检测到 ABCD 正在运行，请先关闭它。
   action=abort
   keep.license_id=XYZ-123
   any_other_key=任意值
   ```

   | 键 | 作用 |
   |----|------|
   | `message` | 失败或需要提示时显示给用户的文字（静默时写入日志） |
   | `action` | `abort` 表示要求中止（即使返回值为成功）；`continue` 或缺省不改变判定 |
   | `keep.<key>` | 保留该值：之后所有钩子的上下文 `[kept]` 段与卸载钩子都能读到 |
   | 其它键 | 提供给本钩子点的处理函数，并以 `<hook>.<key>` 出现在后续钩子上下文的 `[results]` 段 |

3. **stdout / stderr**：记录到钩子日志（各 64 KB）；stdout 的前 1000 个字符提供给处理函数（`$DuiHookOutput`）。
   不要依赖 stdout 传递结构化数据。

## 失败判定

无法启动、超时、返回值不在成功列表中、或结果文件 `action=abort` 之一成立即为失败；失败后的处理见 [hook-config.md](hook-config.md)。
超时时整棵进程树被结束（包括命令启动的子进程）。
