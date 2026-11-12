# Quickstart: 构建并试用卸载界面

```powershell
./scripts/build.ps1 -InstallMode user -TestHooks -Slow   # dist/setup-user-hooks-slow.exe（不需要管理员）
```

1. 运行 `dist/setup-user-hooks-slow.exe`，安装到默认目录（`%LOCALAPPDATA%\Programs\abcd`）。
2. 运行 `%LOCALAPPDATA%\Programs\abcd\uninstall.exe`：
   - 确认页：点“暂不卸载” → 窗口立即消失，无对话框。
   - 再次运行：取消勾选或保持“保留所有配置” → “开始卸载”。
   - 过程页：“下一步”置灰（悬停为禁止光标）；填写问卷；完成后点“下一步”。
3. 在 `127.0.0.1:80` 提前起一个监听器可以看到 POST（需要管理员权限监听 80 端口）：

```powershell
./scripts/survey-listener.ps1
```

4. 完成页点“关闭(C)”，默认浏览器打开 `http://example.com/uninstall-survey?os=…&version=1.0.0&product=ABCD`。
5. 自动化：`./scripts/test.ps1`（含新增 `tests/smoke/Uninstall.Tests.ps1`）。
