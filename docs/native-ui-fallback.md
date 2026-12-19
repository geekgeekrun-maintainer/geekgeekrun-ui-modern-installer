# 原生 NSIS 界面（fallback / 强制模式）

`DuiInstaller` 现代界面不可用，或测试/排查需要原生向导时，安装包会使用 NSIS 原生页面。

## 触发条件

1. 环境变量 `USE_NSIS_NATIVE_UI=1`（安装程序与卸载程序都生效，包含机器级提权后的子进程）。
2. 现代界面自身初始化失败：`DuiInstaller::Init`（安装）或 `InitUninstaller`（卸载）返回非 `ok`
   （皮肤/语言资源加载失败、分层窗口创建失败等）。

原生安装界面按“取消”或关闭窗口时会弹出二次确认（默认“否”，选择“是”才退出）。
预检失败（系统版本 / CPU / 内存）和安装包 CRC 校验失败仍然直接报错退出，不进入原生界面。
静默安装 `/S` 不显示任何界面，保持原有无界面流程。

## 安装程序原生页面

采用 MUI2 经典向导样式（标题栏下方白色页眉、标题/副标题、目标文件夹组、所需/可用空间）：

- **MUI2 欢迎页**：作为首屏显示，隐藏“上一步”按钮；目录页点击“上一步”会回到欢迎页而不是退出。欢迎页、完成页左侧插图使用 `installer/assets/native-wizard.jpg`（全彩 JPEG；`DuiOnGUIInit` 在原生模式下用 `DuiInstaller::PrepareWizardBitmap` 解码为 `$PLUGINSDIR\modern-wizard.bmp`，`MUI_WELCOMEFINISHPAGE_BITMAP` 仅内嵌 1x1 占位 BMP，避免 MUI2 重复内嵌未压缩位图撑大安装包）
- **MUI2 目录页**（`MUI_PAGE_DIRECTORY`，不显示用户协议）：
  - 安装目录组、路径输入框 + 浏览按钮、所需空间/可用空间提示
  - 离开时用 `DuiValidate` 校验路径，非法/只读/空间不足会提示并停留
- **原生选项页**（MUI2 页眉样式）：
  - 创建桌面快捷方式复选框，默认勾选
  - 进行干净安装(J) 复选框：仅当清理目录存在时显示；默认不勾选，勾选后离开页面时确认，
    确认后会在旧版本清理之后、解压新文件之前删除清理目录
- **InstFiles 进度页**：NSIS 原生进度页，页眉显示“正在安装 {product} / 正在准备并解压程序文件，请稍候。”
- **完成页**（与欢迎页相同的 MUI2 全窗样式：左侧向导插图 + 右侧“正在完成 … 安装向导”标题/“已安装在你的系统”正文/复选框）：隐藏“上一步”按钮，主按钮文案为“完成”
  - `安装完成后启动(L)` 复选框，默认勾选
  - `访问项目首页(W)` 复选框，默认勾选
  - 点击 `关闭`/完成时执行勾选动作（通过 Explorer 启动产品/打开主页）；测试构建继续写入
    `%TEMP%\abcd-finish-open.txt`。

## 卸载程序原生页面

- **确认页**：页眉显示“卸载 {product}”及“取消勾选下方选项将删除本程序的用户数据。”
  - `保留所有程序配置、职位数据及缓存` 复选框，默认勾选
  - 取消勾选后点击卸载会弹出原生确认框（文案与清除配置确认一致）；确认后卸载阶段删除用户数据，
    取消则恢复勾选并停留页面
- **InstFiles 进度页**：页眉显示“正在卸载 {product} / 正在删除程序文件并清理配置，请稍候。”；完成后自动进入完成页（`SetAutoClose true`）。
- **完成页**（MUI2 全窗样式，与安装完成页一致：左侧全彩向导插图 `installer/assets/native-unwizard.jpg`（由 `un.DuiOnGUIInit` 在原生模式下解码为 `$PLUGINSDIR\modern-wizard.bmp`）+ 右侧“正在完成 … 卸载向导”标题/“已从你的系统卸载”正文/复选框；隐藏“上一步”，主按钮“完成”）：
  - `我期望反馈卸载原因` 复选框（`UNINSTALL_FEEDBACK=1` 时显示），默认勾选
  - 点击 `关闭`/完成时执行反馈动作：如勾选则生成卸载反馈 URL，写入 `$TEMP\${PRODUCT_DIR}-feedback.url`（Internet Shortcut）后由 Explorer 打开（避免 Explorer 命令行约 260 字符截断长 URL；窗口关闭后 `un.onGUIEnd` 会等待约 1 秒再删除该临时文件）；测试构建写入
    `%TEMP%\abcd-uninstall-url.txt`。

## 实现与测试

- NSIS 变量 `$DuiNativeUi` 控制页面分支（`installer/installer.nsi`），所有 `DuiInstaller::*`
  调用在原生模式下都会被跳过或降级为原生 MessageBox。
- 页面使用 NSIS 自带 `nsDialogs` 插件创建，脚本位于 `installer/installer.nsi` 的
  `Native*` / `un.Native*` 函数；文案在 `installer/lang/{SimpChinese,English}.nsh` 的
  `native.*` / `un.native.*` 键。
- `tests/smoke/NativeUi.Tests.ps1` 覆盖强制原生界面完整安装/卸载流程与初始化失败回退。
- 测试构建（`TEST_HOOKS`）可用 `ABCD_FORCE_UI_FAIL=1` 模拟现代 UI 初始化失败以验证回退。
