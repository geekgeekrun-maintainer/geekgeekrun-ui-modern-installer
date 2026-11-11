# Quickstart: 验证生命周期钩子

## 1. 构建

```powershell
./scripts/build.ps1 -InstallMode user -TestHooks -Hooks installer/hooks/test-hooks.nsh
```

产物为 `dist/setup-user-hooks-withhooks.exe`（`-TestHooks` 加 `-hooks`，`-Hooks` 再加 `-withhooks`）。

`test-hooks.nsh` 为 12 个钩子点都配置了 `tests/hooks/record-hook.ps1`：它把上下文追加写入 `%TEMP%\abcd-hooks-record.txt`，
并按环境变量 `ABCD_HOOK_FAIL=<钩子名>` 让指定钩子返回非零值（按该点的失败策略处理）、`ABCD_HOOK_ABORT=<钩子名>:<文字>` 让指定钩子在结果中要求中止（任何策略下都中止）、`ABCD_HOOK_SLEEP=<钩子名>:<秒>` 让指定钩子睡眠。

## 2. 界面安装 + 卸载：12 个点按顺序执行

1. 运行 `dist/setup-user-hooks-withhooks.exe`，路径改为 `D:\测试 目录\A&B %PATH%\abcd`（或 `%TEMP%` 下同名目录），勾选协议，开始安装，完成后点“完成安装”。
2. 从“应用和功能”或安装目录运行卸载程序，开始卸载，完成后关闭。
3. 打开 `%TEMP%\abcd-hooks-record.txt`：依次出现 `before_progress` … `un_done_closed` 共 12 条，每条的 `install_dir` 与界面显示一致；
   `finish_closed` 之后的条目中 `desktop_shortcut`、`finish_action` 有值；卸载条目中的 `install_dir`、`install_mode` 来自安装记录。
4. 钩子日志：`%TEMP%\ABCD-setup-hooks.log`、`%TEMP%\ABCD-uninstall-hooks.log` 各有 6 条记录。

## 3. 失败与回滚

```powershell
$env:ABCD_HOOK_FAIL = 'after_extract'; Start-Process dist/setup-user-hooks-withhooks.exe
```

安装进行到文件释放完毕后显示失败提示并退出；安装目录、卸载注册表项、快捷方式都不存在；退出码为 2。

## 4. 页面钩子期间窗口不卡

```powershell
$env:ABCD_HOOK_SLEEP = 'before_progress:10'; Start-Process dist/setup-user-hooks-withhooks.exe
```

点击“开始安装”后 10 秒内：窗口可拖动、按钮暂不可用、鼠标为“后台工作中”光标，不出现“未响应”；10 秒后进入进度页。

## 5. 静默模式

```powershell
Start-Process dist/setup-user-hooks-withhooks.exe -ArgumentList '/S' -Wait
Start-Process "$env:LOCALAPPDATA\Programs\abcd\uninstall.exe" -ArgumentList '/S' -Wait
```

记录文件中 12 条全部出现、顺序不变，每条 `silent=1`。

## 6. 自动化

```powershell
./scripts/test.ps1
```

包含 `tests/contract`（HookRunner、SetBusy / HookDialog / 新回调）与 `tests/smoke/Hooks.Tests.ps1`。

## 7. 未配置钩子时无变化

`./scripts/build.ps1 -InstallMode user`（不带 `-Hooks`）构建的安装包体积与本 feature 之前相同、不含 `HookRunner.dll`，现有全部测试通过。
