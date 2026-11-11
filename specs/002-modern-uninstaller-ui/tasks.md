# Tasks: 现代化卸载向导界面

**Input**: `specs/002-modern-uninstaller-ui/`（spec.md、plan.md、research.md、data-model.md、contracts/）

格式：`- [ ] T### [P?] [US?] 描述（路径）`。`[P]` = 可并行（不同文件、无依赖）。

## Phase 1: Setup 与公共修复（所有用户故事的前置）

- [x] T001 准备子模块（`third_party/duilib` @ `6c06c41`，`third_party/doctest` @ v2.4.11），确认现有安装器可构建
- [x] T002 引入 Duilib 补丁 `patches/duilib/0002-shadow-round-corners.patch`（`CShadowUI::SetCornerRadius`）
- [x] T003 [P] 公共修复·圆角白角：`InstallerWindow::InitWindow` 调用 `GetShadow()->SetCornerRadius`；`RootUI::Radius()`（`ui/src/app/InstallerWindow.cpp`、`ui/src/controls/BasicControls.*`）
- [x] T004 [P] 公共修复·滚动条：`ScrollAreaUI` 拇指拖动、点击翻页；`dialogs.xml` 属性顺序（先 `valign` 再 `wordbreak`）与关闭按钮层级
- [x] T005 [P] 公共修复·光标：`InstallerWindow` 处理 `WM_SETCURSOR`（可点击 → 手形，禁用 → `IDC_NO`），`CursorFor` 覆盖按钮 / 复选框 / 链接 / 轮播 / 下拉框
- [x] T006 [P] 公共修复·快捷键：`ApplyMnemonic` 清除旧助记符；弹窗内 `WM_CHAR`；`CaptionButtonUI` 的 `glyphcolor/glyphsize/hoverfade`；`GradientButtonUI` 描边按钮悬停色
- [x] T007 [P] 公共修复·`ModalLoop` 只处理本窗口消息（`ui/src/app/ModalLoop.cpp`）

## Phase 2: Foundational（阻塞所有页面）

- [x] T008 `InstallerWindow::Mode`（Install / Uninstall）与 `GetSkinFile()` 切换；`App::Mode`，`EnsureWindow` 按模式创建页面对象（`ui/src/app/InstallerWindow.*`、`ui/src/plugin/App.*`）
- [x] T009 [P] `core/Survey.{h,cpp}`：原因 id 表、`FormEncode`（UTF-8 百分号编码，`\r\n` → `\n`）+ 单测 `tests/unit/test_survey.cpp`
- [x] T010 [P] `app/SurveyClient.{h,cpp}`：WinHTTP 后台线程 POST、超时 1 s、`Join(1500ms)`；`ui/CMakeLists.txt` 链接 `winhttp`
- [x] T011 [P] 控件 `GradientBarUI`（三色水平渐变条）与 `RecycleIconUI`（矢量回收图标）+ 注册到 `ControlFactory`
- [x] T012 [P] 控件 `DropDownUI`（自绘外框 + V 形箭头）、`MenuItemUI` 与 `InstallerWindow::ShowMenu`（窗口内列表，键盘 / 鼠标 / Esc）
- [x] T013 [P] Duilib 补丁 `0003-edit-multiline.patch`：`CEditUI` 支持 `multiline`（原生多行 EDIT，系统滚动条）
- [x] T014 语言包新增键（1033 / 2052）：窗口标题、确认页、问卷、阶段文字、按钮（均带 `&X` 助记符）、a11y 名称（`ui/skin/lang/*.xml`）
- [x] T015 导出函数骨架与契约 1.1.0：`InitUninstaller`、`ShowUninstallConfirm`、`AttachUninstallProgress`、`SetProgress`、`ShowUninstallDone`；`GetVersion` → 1.1.0（`ui/src/plugin/exports.cpp`、`DuiInstaller.def`）

## Phase 3: US1 + US2 — 确认并卸载 / 暂不卸载 (P1) 🎯 MVP

**Independent Test**: 运行卸载器，点“暂不卸载”窗口立即消失；再运行，走完三页后产品被移除。

- [x] T016 [US1] 皮肤 `window_un.xml`、`un_confirm.xml`（渐变 hero + 标题 + 回收图标 + 保留配置复选框 + 两个按钮）
- [x] T017 [US1] 皮肤 `un_done.xml`（渐变背景 + 标题 + 关闭(L)）
- [x] T018 [US1] `ConfirmPage`：`Run()` 返回 start / cancel；关闭 / Esc / Alt+C / 暂不卸载直接 `Cancel`，**不调用 ShowDialog**
- [x] T019 [US1] `DonePage`：`Run()`；关闭 / Esc / Enter / Alt+L
- [x] T020 [US1] `installer.nsi`：`UninstPage` 三页、`un.onGUIInit`、`un.ConfirmCreate`、`un.DoneCreate`、`un.onUninstFailed`；`DuiUninstaller.nsh` 宏；打开 `UNINSTALL_DONE_URL`（仅在完成页关闭后）
- [x] T021 [US1] 重写 `Section "Uninstall"`：按阶段 `${DuiUnStage}`、`${DuiUnProgress}`；`$KeepConfig`；`Delete /REBOOTOK`；静默保护；`un.stage.*` LangString
- [x] T022 [US1] 构建并实测：卸载器 manifest（R9）、保留 / 删除配置、暂不卸载无对话框

## Phase 4: US3 — 卸载调查（P2）

**Independent Test**: 本机监听 80 端口，填写后点“下一步”，收到一次与表单一致的 POST；监听器关闭时仍 1 s 内进入完成页。

- [x] T023 [US3] 皮肤 `un_progress.xml`：渐变标题栏、标题、8 个原因复选框（3 列）、建议 Memo、联系方式 DropDown + Edit、进度条、状态文字、下一步
- [x] T024 [US3] `UninstallProgressPage`：`Attach`（下一步禁用、关闭禁用）、`SetStage`、`SetProgress`、`Complete()`（解禁）、`CollectSurvey()`
- [x] T025 [US3] `ShowUninstallDone` 全流程：完成进度 → 等待下一步 / 关闭 → `survey::Post` → 完成页；`Close()` 等待请求写出
- [x] T026 [US3] `scripts/survey-listener.ps1`（HttpListener，打印请求体）

## Phase 5: US4 — 交互细节核对（P2）

- [x] T027 [US4] 全部按钮 `shortcut` 与 `&X` 标签核对；Tab 顺序与焦点；a11y 名称
- [ ] T028 [US4] 四角白角核对：100%–250% 截图放大检查（`scripts/dpi-screens.ps1` 增加卸载页）

## Phase 6: US5 — 进度与健壮性（P3）

- [x] T029 [US5] 慢速负载下进度 / 状态一致且单调；拖动 / 最小化不卡；被占用文件不中断卸载

## Phase 7: Polish

- [x] T030 [P] 冒烟测试 `tests/smoke/Uninstall.Tests.ps1`（UIA：三页流程、下一步禁用 / 启用、光标、Alt 快捷键、POST 内容与不可达服务、配置保留 / 删除、静默卸载）
- [ ] T031 [P] 同步 `docs/plugin-contract.md` 到 1.1.0；更新 `README.md`、`CLAUDE.md` 计划指针
- [ ] T032 `scripts/build.ps1`：体积报告、清单校验（含卸载器）、全部测试通过
- [ ] T033 DPI 截图矩阵（100%–250%）存入 `specs/002-modern-uninstaller-ui/review/`

## 依赖

T001 → 其余；T002 → T003；T008 → T016–T019；T009/T010 → T025；T011–T013 → T016/T023；T015 → T018–T025；
US1/US2（Phase 3）完成即可独立验证 MVP；US3 依赖 Phase 2 的控件与 T010。
