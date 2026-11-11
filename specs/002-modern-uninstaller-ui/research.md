# Research: 现代化卸载向导界面

所有决策均基于 001 已实现的代码（`ui/`、`installer/`）。

## R1 页面编排：NSIS 卸载页 + 同一个插件 DLL

- **Decision**: 卸载器使用 `UninstPage custom un.ConfirmCreate` → `UninstPage instfiles "" un.InstShow` →
  `UninstPage custom un.DoneCreate`。三页由 `DuiInstaller.dll` 的新导出函数呈现（契约 1.1.0，见
  [contracts/plugin-contract-delta.md](contracts/plugin-contract-delta.md)）。
- **Rationale**: 与安装器完全对称（Constitution I / II）：删除文件、注册表、快捷方式仍全部在 NSIS 的 `Section "Uninstall"` 中完成，
  界面只收集输入。`AutoCloseWindow true` 让 instfiles 结束后自动进入 `un.DoneCreate`，该函数在插件里先等待用户点击“下一步”
  （此时才解禁），再显示完成页。
- **Alternatives**: 单独再做一个卸载 DLL（体积翻倍，否决）；在同一个 instfiles 页里等待“下一步”（NSIS 无法在 instfiles 完成后阻塞，否决）。

## R2 窗口皮肤：按模式选择 `window_un.xml`

- **Decision**: `InstallerWindow` 增加 `Mode { Install, Uninstall }`；卸载模式下 `GetSkinFile()` 返回 `window_un.xml`，
  其中包含 `un_confirm.xml` / `un_progress.xml` / `un_done.xml` 三页（索引仍为 0/1/2，故 `ShowPage`、淡入淡出、焦点、
  a11y 等代码原样复用）以及同一份 `dialogs.xml` 弹窗层。
- **Rationale**: 窗口尺寸、圆角、阴影、DPI、拖动、键盘处理全部继承；三张设计稿宽高比均 ≈1.56:1，等于 760×490。
- **Alternatives**: 把 6 个页面塞进同一个 TabLayout（卸载时多加载 3 页无用皮肤，且需要改安装页的索引，否决）。

## R3 进度来源：脚本显式上报，而不是子类化 NSIS 进度条

> 实测补充：卸载器的 instfiles 页**不会**因 `AutoCloseWindow true` 自动前进（隐藏的 NSIS 窗口停在“关闭”按钮上），所以
> `AttachUninstallProgress` 同时启动一个 100 ms 定时器，一旦 NSIS 的 Next 按钮（IDOK）被启用就替它点击，随后 NSIS 才会进入
> `un.DoneCreate`。`un.onUninstSuccess` 也不能用（它在离开 instfiles 页之后才被调用）。

- **Decision**: 新增 `SetProgress <percent>`（任意线程）。`Section "Uninstall"` 先统计日志里的条目数，再删除并每删若干项上报一次百分比；
  其余阶段（快捷方式、注册表、配置）用固定权重。
- **Rationale**: 卸载 Section 只有十几条顶层指令，NSIS 自带进度条几乎不动（安装器之所以可用是因为 `File` 指令会推进它）；
  显式上报可控、可测。`SetStage` 沿用，状态文字格式沿用 `正在{stage}({percent}%)`。
- **Alternatives**: 子类化 NSIS 进度条（卸载时进度跳变，否决）。

## R4 多行建议框：给 `CEditUI` 增加 `multiline`（Duilib 补丁 0003）

- **Decision**: 补丁 `patches/duilib/0003-edit-multiline.patch` 给 `CEditUI` 增加 `multiline="true"`：聚焦时创建的原生 EDIT 带
  `ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN | WS_VSCROLL`，不再垂直居中，Enter 换行；未聚焦时由 DuiLib 以 `DT_WORDBREAK` 绘制。
  其余（分层窗口里的弹出式 EDIT、颜色、DPI 字体、Tab 切换）全部沿用 `CEditUI` 现有逻辑。
- **Rationale**: 原生 EDIT 自带自动换行、输入法、复制粘贴和**可拖动的系统滚动条**（避免安装页滚动条拖不动的问题）。补丁只有约 30 行。
- **Alternatives**: 自写控件管理原生 EDIT（重复 `CEditUI` 的全部细节，否决）；`CRichEditUI`（滚动条是 DuiLib 图片滚动条，本项目已将其隐藏，否决）。

## R5 下拉框：自绘外框 + 窗口内列表（`DropDownUI` + `InstallerWindow::ShowMenu`）

- **Decision**: `DropDownUI : CComboUI` 只负责闭合状态（方框、矢量 V 形箭头、焦点环）；激活时发出 `dropdown` 通知，
  `InstallerWindow::ShowMenu` 在窗口内的透明层 `menu_layer` 上弹出列表（`MenuItemUI`），模态运行直到选择 / 点击外部 / Esc；
  键盘 Up / Down / Enter / Space / Esc。选项来自 combo 的 `ListLabelElement`（QQ / E-mail / 微信），发送时映射为稳定 id。
- **Rationale**: 实测 DuiLib 的 `CComboWnd` 弹出窗口是独立顶层窗口，使用自己的 `CPaintManagerUI`，**不继承 DPI 缩放也不继承窗口字体**
  （200% 下列表只有 100% 大小、字体变成系统衬线字体）。窗口内绘制与页面共用同一个 manager，缩放、字体、圆角窗口一致。
- **Alternatives**: 再给 DuiLib 打补丁让弹窗继承 DPI 与字体（需要改 `CComboWnd` 与共享字体表，改动面大，否决）。

## R6 问卷发送：插件内 WinHTTP、后台线程

- **Decision**: `survey::Post()` 在后台线程里用 WinHTTP（`winhttp.dll`，系统自带，无新增运行库）向
  `http://127.0.0.1/uninstall_survey` 发 POST，`application/x-www-form-urlencoded; charset=UTF-8`，所有超时 1 s，
  不使用代理（`WINHTTP_ACCESS_TYPE_NO_PROXY`），失败静默。UI 线程只负责启动线程，`Close()` 时最多等待 1.5 s 让请求写出再退出。
  字段：`product`、`lang`、`reasons`（逗号分隔的稳定 id）、`suggestion`、`contact_type`、`contact`。
- **Rationale**: NSIS 自带 NSISdl 只能 GET，InetC 属新增第三方依赖（Constitution VII）。请求发送属“收集的输入的去向”，不是安装步骤，
  不违反原则 I（在 plan 的 Complexity Tracking 中记录）。
- **Alternatives**: InetC 插件（新依赖，否决）；`ExecShell` 调 curl（Win10 1809 无 curl.exe，否决）。

## R7 光标、快捷键、圆角阴影、滚动条：沿用并采纳 001 分支工作区里已经验证的修复

这 5 个问题在 001 的安装界面已被定位并修复（`001-modern-installer-ui` 分支提交 `4e4f8f0`）。
本分支以快进方式合入该提交，新控件与新页面直接建立在这些公共修复之上（共享控件 / 窗口 / 皮肤层，不改安装页逻辑）：

| 问题 | 根因 | 公共修复 |
|------|------|----------|
| 圆角与阴影之间的白角 | `WindowImplBase::OnSize` 总是给窗口设矩形 region，DuiLib 阴影按 region 挖空，圆角外侧留下阴影缺口 | Duilib 补丁 `0002-shadow-round-corners.patch`：`CShadowUI::SetCornerRadius`；`InstallerWindow::InitWindow` 调用 |
| 弹窗长文本被截断 / 滚动条拖不动 | `valign` 属性会清除 `DT_WORDBREAK`（要先写 valign 再 wordbreak）；DuiLib 滚动条宽度为 0（矢量拇指只画不响应） | `dialogs.xml` 属性顺序；`ScrollAreaUI` 自己处理拇指拖动与翻页 |
| 悬停光标 | DuiLib 对自定义控件不设手形 | `WM_SETCURSOR`：可点击 → `IDC_HAND`，祖先任一禁用 → `IDC_NO` |
| 快捷键 | 按钮复用时旧助记符残留；弹窗内无 Alt 也应可用 | `ApplyMnemonic` 清除旧值；弹窗里 `WM_CHAR` 触发 |
| 暂不卸载直接退出 | 安装页的关闭处理是弹确认 | 卸载确认页的 close handler 直接 `Cancel`，不调用 `ShowDialog` |

另外 `ModalLoop` 钩子只处理本窗口的消息（避免文件夹选择器等弹窗的按键漏进来），一并带入。

## R8 URL 打开：由 NSIS 通过 explorer 启动

- **Decision**: `un.DoneCreate` 返回后，脚本执行 `Exec` 以 `explorer.exe` 打开 URL，URL 由 `/DUNINSTALL_DONE_URL=` 传入（默认值写在 .nsi）。
- **Rationale**: 与安装器启动产品的方式一致（以普通权限打开，而不是提权后的卸载进程）；失败静默。
- **Alternatives**: `ExecShell open`（继承提权令牌，浏览器可能以管理员运行，否决）。

## R9 卸载器 manifest（DPI）

`!packhdr` 合并 PMv2 manifest 的是 exehead；卸载器由同一 exehead 生成。**已实测**：`scripts/verify-manifest.ps1` 对生成的
`uninstall.exe` 输出 `dpiAwareness='PerMonitorV2, PerMonitor'`，无需回退方案。

## R10 用户配置

示例产品没有真实配置。约定用户配置目录为 `$LOCALAPPDATA\${PRODUCT_NAME}`：勾选“保留所有配置”时不动，取消勾选时 `RMDir /r`。
静默卸载（`/S`）等同于保留。该目录由测试创建，验证保留 / 删除两条分支。

## R11 回收图标

用 GDI+ 矢量绘制（三段带箭头的圆弧，旋转 120° 复制），颜色为半透明白，无位图，天然支持全部缩放（Constitution III / VI）。
