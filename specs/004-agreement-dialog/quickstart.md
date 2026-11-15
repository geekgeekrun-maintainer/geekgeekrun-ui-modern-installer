# Quickstart: 用户协议弹窗

```powershell
./scripts/build.ps1 -InstallMode user          # 自动获取 WebView2 SDK（本机 NuGet 缓存或 nuget.org）
./dist/setup-user.exe                          # 点“开始安装” → 协议窗口（WebView2）
$env:DUI_AGREEMENT_ENGINE = 'ie'; ./dist/setup-user.exe; $env:DUI_AGREEMENT_ENGINE = $null   # 强制 IE 后端
./scripts/test.ps1                             # 含 tests/smoke/Agreement.Tests.ps1（两种后端）
```

手动验证：

1. 不勾选点同意 → 7 条全部高亮，toast“您还有7条没有读完…”，安装不开始。
2. 勾选第 1 条 → 第 1 条高亮消失；再取消勾选 → 不高亮。
3. 全部勾选 → 同意 → 进入安装进度页。
4. 点“我不同意上方协议(D)” / 关闭 / Esc → 出现“退出安装”确认，选“否”回到首页；再次点开始安装，勾选状态已重置。
