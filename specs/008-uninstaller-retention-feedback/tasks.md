# Tasks: 卸载程序的保留配置确认与卸载后反馈

**Input**: Design documents from `/specs/008-uninstaller-retention-feedback/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: 本 feature 的 spec / plan 要求自动化验证，因此测试任务已包含在对应故事阶段。

**Organization**: 任务按用户故事分组；US1 / US2 / US4 / US5 / US3 依次落地。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可以并行执行（不同文件，且不依赖未完成的任务）
- **[Story]**: 所属用户故事（US1 / US2 / US3 / US4 / US5）
- 每个任务都给出确切文件路径

## Path Conventions

- NSIS：`installer/`
- 插件与皮肤：`ui/src/`、`ui/skin/`
- 构建与截图：`scripts/`
- 测试：`tests/contract/`、`tests/smoke/`、`tests/unit/`
- 文档：`docs/`、`README.md`

---

## Phase 1: Setup

**Purpose**: 建立当前卸载器的基线，确认改动前的行为。

- [ ] T001 构建当前基线并跑一次卸载确认页用例：`./scripts/build.ps1 -TestHooks -Slow -Sign`，然后 `Invoke-Pester tests/smoke/Uninstall.Tests.ps1 -FullNameFilter '*Confirm page*'`，记录结果（`scripts/build.ps1`、`tests/smoke/Uninstall.Tests.ps1`）

---

## Phase 2: Foundational

**Purpose**: 所有故事共用的语言资源；在任何页面代码之前完成。

- [ ] T002 按 `specs/008-uninstaller-retention-feedback/contracts/skin-resources-delta.md` 更新两套语言资源：`ui/skin/lang/2052.xml` 与 `1033.xml`（`un.keep`、`un.clear.*`、`un.progress.bye`、`un.feedback`）；`installer/lang/SimpChinese.nsh` 与 `English.nsh`（`un.stage.stop`、`un.fb.title_prefix`、`un.fb.intro`、`un.fb.version`、`un.fb.commit`、`un.fb.os_info`）。两套命名空间互不读取；中文 `un.fb.os_info` 用半角冒号加空格，另两行用全角冒号

**Checkpoint**: 文案资源就绪。

---

## Phase 3: User Story 1 - 取消“保留”前先得到明确警告 (P1) 🎯 MVP

**Goal**: 点击已勾选的复选框时先弹窗口内确认对话框；只有“确认”才取消勾选。

**Independent Test**: 反复点击复选框，验证四条取消路径与确认路径的最终勾选状态。

- [ ] T003 [US1] 在 `ui/src/app/Pages.h` 与 `ui/src/app/UninstallPages.cpp` 实现取消勾选拦截：监听 `chk_keep` 的 `DUI_MSGTYPE_SELECTCHANGED`，未勾选时 `Selected(true, false)` 回滚并用 `suppressKeepNotify_` 防重入；`ShowDialog` 使用 `{确认, 取消}`、`defaultIndex = 1`、`cancelIndex = 1`；确认后用 `Selected(false, true)` 真正取消
- [ ] T004 [P] [US1] 在 100% / 150% / 200% 下检查 `ui/skin/un_confirm.xml` 的新文案是否裁切；优先缩短英文文案，必要时只调整左侧面板宽度（`ui/skin/un_confirm.xml`、`ui/skin/lang/1033.xml`）
- [ ] T005 [US1] 更新 `tests/smoke/Uninstall.Tests.ps1`：替换所有“保留所有配置”文案；新增 `Clear-KeepConfig` 辅助函数（点击复选框后在窗口内对话框按“确认”）；覆盖“取消按钮 / Esc / 对话框关闭都保持勾选”“确认后取消勾选”“再次点击直接勾选且无对话框”“默认与主按钮是取消”

**Checkpoint**: US1 可独立验收。

---

## Phase 4: User Story 2 - 确认清除后，卸载彻底删除产品数据 (P1)

**Goal**: 未勾选时递归删除产品数据目录与安装标记；勾选时全部保留；静默总是保留。

- [ ] T006 [US2] 核对 `installer/installer.nsi` 的 `un.stage.config`：`$KeepConfig == "0"` 时执行 `DuiDeleteProductData` 并删除 `$InstalledFlag`，`SetShellVarContext current` 语义正确；同步更新提到“保留所有配置”的注释；仅在确认对话框改变了 `ShowUninstallConfirm` 的返回值时才需要调整代码
- [ ] T007 [P] [US2] 新增产品配置夹具 `tests/fixtures/product/geekgeekrun.json`，包含 `"dataDirs": ["$PROFILE\\.geekgeekrun"]`、反馈 URL、`version/buildVersion/buildHash`、预卸载参数；新增 `tests/contract/ProductConfig.Tests.ps1`，用 `build.ps1 -ProductConfig ... -InstallerOnly -OutName setup-product-test.exe` 构建并断言 `product-data.nsh` 含 `RMDir /r "$PROFILE\.geekgeekrun"`；URL / 预卸载 / 构建信息的断言分别在 T026 / T014 / T026 追加
- [ ] T008 [US2] 扩展 `tests/smoke/Uninstall.Tests.ps1`：未勾选用例改用 `Clear-KeepConfig`，在 `$script:cfgDir` 下创建子目录与嵌套文件，断言整目录递归删除、安装标记删除；另加一条尽力而为用例（用 `FileShare.None` 锁住一个文件，断言卸载仍完成且不弹错误框）；静默用例断言数据目录与标记保留、无对话框、无 URL 文件

**Checkpoint**: US2 可独立验收。

---

## Phase 5: User Story 4 - 卸载前先请产品退出 (P1)

**Goal**: 删除前先运行 `--uninstall`，限时等待，再等 5 秒，然后 taskkill；失败/超时继续；交互与静默都执行。

- [ ] T009 [US4] 在 `scripts/build.ps1` 增加产品配置 `preUninstallArgs` / `preUninstallTimeoutMs` 的读取与默认值，生成 `PRODUCT_PRE_UNINSTALL_ARGS` / `_TIMEOUT_MS`；args 为空时不生成
- [ ] T010 [US4] 新增 `installer/include/PreUninstall.nsh`：为 `PRODUCT_PRE_UNINSTALL_TIMEOUT_MS` 提供 `!ifndef` 默认值；`Function un.DuiStopProduct` 用 `CreateProcessW`（`CREATE_NO_WINDOW`）启动产品 exe，`GetExitCodeProcess` + `WaitMs 100`（静默/`BASELINE` 用 `Sleep 100`）限时等待命令退出；启动失败、非 0 或超时时用 `CreateProcessW` 运行 `taskkill /F /IM` 兜底并等待约 1s（退出码 0 不重复 taskkill）；所有失败只 `DetailPrint`，不中止
- [ ] T011 [US4] 改造 `installer/installer.nsi` 的卸载顺序：`un.onInit` 移除静默 `DuiRunningAppEnsureSilent`；`un.ConfirmCreate` 移除 `DuiRunningAppPrompt`；`Section "Uninstall"` 开头按“静默钩子 7 → `un.stage.stop` + `DuiUnProgress 0` → `Call un.DuiStopProduct` → 静默 `DuiRunningAppEnsureSilent` / 交互 `DuiRunningAppPrompt` → 钩子 8”执行；include `PreUninstall.nsh`
- [ ] T012 [US4] 在 `ui/src/plugin/App.h` / `App.cpp` / `exports.cpp` / `DuiInstaller.def` 增加 `WaitMs <ms>`（UI 线程消息泵，静默空操作）；`kVersion` 改为 `L"3.0.0"`
- [ ] T013 [US4] 更新 `tests/contract/Contract.Tests.ps1` 期望版本 `3.0.0`；新增/扩展最小 `.nsi` 驱动 `WaitMs`，断言按时返回；断言静默下不加载插件
- [ ] T014 [US4] 在 `tests/contract/ProductConfig.Tests.ps1` 补充断言 `product-defines.nsh` 含 `PRODUCT_PRE_UNINSTALL_ARGS` / `_TIMEOUT_MS`；新增预卸载冒烟用例（产品配置夹具设置 `preUninstallArgs: "--installer-request-quit"`、`preUninstallTimeoutMs: 5000`）：启动演示产品后交互卸载，断言产品在删除开始前退出、卸载完成；静默卸载同样执行预卸载且无 UI；再用 `--ignore-installer-request-quit` 断言超时后安装器兜底 taskkill 仍继续；断言等待期间窗口可最小化

**Checkpoint**: US4 可独立验收。

---

## Phase 6: User Story 5 - 过程页占位插图并自动完成 (P2)

**Goal**: 过程页没有调查表单与“下一步”；进度 100% 后自动进入完成页；无 HTTP 问卷。

- [ ] T015 [US5] 重写 `ui/skin/un_progress.xml`：删除 `GradientBar`、调查控件与 `btn_next`；改为 402px hero（`hero.jpg` + `un.progress.bye` + `RecycleIcon`）+ 14px `ShimmerProgress` + 74px `lbl_status`，总高 490（按 `contracts/skin-resources-delta.md`）
- [ ] T016 [US5] 在 `ui/src/app/Pages.h` / `UninstallPages.cpp` / `plugin/App.cpp` 移除问卷与 Next：删除 `CollectSurvey`、`WaitForNext`、`next_`、`btn_next` 逻辑；`ShowUninstallDone` 只做 `Complete()` → `Detach` → `DonePage::Enter()`；移除 `survey::Post` 与 `survey::WaitForPending`
- [ ] T017 [US5] 删除问卷代码与资源：`ui/src/core/Survey.{h,cpp}`、`ui/src/app/SurveyClient.{h,cpp}`、`tests/unit/test_survey.cpp` 及 CMake 条目；删除 `un.survey.*` / `un.reason.*` / `un.contact.*` / `un.next` / `a11y.memo` / `a11y.combo_contact` / `a11y.edit_contact`；移除 `GradientBarUI`（确认无其它使用）；保留 `scripts/survey-listener.ps1` 给负向测试
- [ ] T018 [US5] 更新 `tests/smoke/Uninstall.Tests.ps1`：`Walk-ToProgress` 不再等待“下一步”；断言过程页没有调查控件/“下一步”；进度结束后自动出现完成页；用 `scripts/survey-listener.ps1` 做“没有 POST”的负向断言
- [ ] T019 [US5] 更新 `tests/smoke/Hooks.Tests.ps1`（卸载页钩子用例去掉“下一步”，等待自动完成）与 `tests/smoke/RunningApp.Tests.ps1`（兜底对话框出现在占位过程页）
- [ ] T020 [P] [US5] 更新 `scripts/dpi-screens.ps1`：增加占位过程页（100% / 150% / 200%）截图位

**Checkpoint**: US5 可独立验收。

---

## Phase 7: User Story 3 - 卸载完成页可选择是否反馈 (P2)

**Goal**: 完成页默认勾选反馈；勾选时打开带 footer 的讨论页，取消勾选只退出；正文不含调查答案/联系方式。

- [ ] T021 [US3] 在 `ui/src/app/Pages.h` / `UninstallPages.cpp` 扩展 `DonePage`：`Enter()` 重置 `chk_feedback` 为勾选；新增 `FeedbackWanted()`；不添加调查摘要相关字段
- [ ] T022 [P] [US3] 在 `ui/skin/un_done.xml` 的“关闭”按钮下方增加 `chk_feedback`（`VectorCheckBox`、`theme="dark"`、`selected="true"`、`shortcut="F"`、`resourcetext="true"`、`text="un.feedback"`、`accname="@text"`）
- [ ] T023 [US3] 在 `ui/src/plugin/App.h` / `App.cpp` / `exports.cpp` / `DuiInstaller.def` 增加 `SetUninstallFeedbackEnabled <0|1>` 与 `GetUninstallFeedback`（压 `1|0`）；不增加 `GetUninstallSurveyText`
- [ ] T024 [P] [US3] 在 `scripts/build.ps1` 生成 `UNINSTALL_DONE_SEP`、`UNINSTALL_FEEDBACK`、`PRODUCT_BUILD`（`buildVersion`）、`PRODUCT_COMMIT`（`buildHash`），写入 `product-defines.nsh`；后两者缺省时不生成
- [ ] T025 [US3] 改造 `installer/installer.nsi`：`un.DoneCreate` 依次 `SetUninstallFeedbackEnabled` → `ShowUninstallDone` → `GetUninstallFeedback` → 钩子 → `Close`，只有编译期 `UNINSTALL_FEEDBACK` 与运行期反馈都为 `1` 时才 `Call un.FeedbackUrl`；`un.FeedbackUrl` 输出 `os/version/product/title/body`，正文为引言 + issue #137 footer；测试构建只在真正打开时写 `%TEMP%\abcd-uninstall-url.txt`
- [ ] T026 [P] [US3] 更新 `tests/contract/Contract.Tests.ps1` / `tests/contract/uninstall-feedback.nsi`：3.0.0；`SetUninstallFeedbackEnabled` 只影响复选框可见性；`GetUninstallFeedback` 默认 `1`；`WaitMs` 已由 T013 覆盖；在 `tests/contract/ProductConfig.Tests.ps1` 断言 `product-defines.nsh` 含 `UNINSTALL_DONE_URL` / `UNINSTALL_DONE_SEP "&"` / `UNINSTALL_FEEDBACK "1"` / `PRODUCT_BUILD "41"` / `PRODUCT_COMMIT "9d3408…"`
- [ ] T027 [US3] 扩展 `tests/smoke/Uninstall.Tests.ps1`：默认勾选时 URL 含 `title` / `body`，解码后正文末尾是三行 footer（用 T007 夹具断言 `版本号：0.17.4(41)`、`提交：9d3408`、`操作系统信息: Windows_NT / <release> / <arch>`）；取消勾选时 URL 文件不存在；正文不含调查答案或联系方式；静默卸载不打开网页
- [ ] T028 [P] [US3] 更新 `docs/plugin-contract.md`：新增 v3.0.0（MAJOR）小节，更新 `ShowUninstallDone`、过程页、`WaitMs`、反馈导出，标记 HTTP 问卷退役；更新 `docs/hooks.md` 的卸载钩子点说明（预卸载在钩子点 7 与 8 之间）；更新 `README.md` 卸载章节（预卸载、占位页、自动完成、反馈 footer）

**Checkpoint**: US3 可独立验收。

---

## Phase 8: Polish & Cross-Cutting Concerns

- [ ] T029 [P] 在 `specs/008-uninstaller-retention-feedback/quickstart.md` 补产品分支发布清单：cherry-pick 到 `geekgeekrun` 后覆盖 `un.keep` / `un.clear.body1` 为“求职记录”，并确认产品配置的 `dataDirs` / `uninstallDoneUrl` / `preUninstall*` 与 `build-info.json` 三个字段
- [ ] T030 串行跑受影响用例并记录：`Uninstall.Tests.ps1`、`Contract.Tests.ps1`、`ProductConfig.Tests.ps1`、`Hooks.Tests.ps1 -FullNameFilter '*uninstall*'`、`RunningApp.Tests.ps1 -FullNameFilter '*uninstall*'`；不跑全套，不用并行
- [ ] T031 产交付记录时用 `scripts/test.ps1` 在非提权与提权终端各跑一次全套，确认 SC-006（安装、卸载、协议、升级、运行中检查均不回归）；结果归档到 `dist/test-results/`

---

## Dependencies & Execution Order

### Phase Dependencies

- **T001** 无依赖。
- **T002** 依赖 T001；阻塞 US1 / US4 / US5 / US3 的页面代码。
- **US1（T003–T005）**：T003 与 T004 可并行；T005 依赖 T003。
- **US2（T006–T008）**：T006 可与 US1 并行；T007 可并行；T008 依赖 T003/T005 的测试辅助函数。
- **US4（T009–T014）**：T009、T010、T012 可并行（不同文件）；T011 依赖 T009/T010/T012；T013 依赖 T012；T014 依赖 T011 与产品配置构建。
- **US5（T015–T020）**：T015、T017 可并行；T016 依赖 T015（控件名）；T018 依赖 T016；T019 依赖 T016；T020 依赖 T015。
- **US3（T021–T028）**：T021、T022、T024 可并行；T023 依赖 T021；T025 依赖 T023/T024；T026 依赖 T023；T027 依赖 T025；T028 可与实现并行。
- **Polish（T029–T031）**：T029 可并行；T030 在实现完成后；T031 在产交付记录时。

### User Story Independence

```text
US1：只改确认页 → 可单独交付（MVP）
US2：确认页返回值不变，只依赖现有 $KeepConfig 与产品配置 → 可与 US1 并行验收
US4：预卸载 + WaitMs → 依赖契约 3.0.0；不依赖过程页
US5：过程页 + 自动完成 + 删问卷 → 依赖 T016，但与 US4 共用 installer.nsi/App.cpp
US3：完成页反馈 + footer → 依赖 US5 的完成页自动切换
```

### Parallel Opportunities

- T003（插件）与 T004（皮肤/英文文案）可并行。
- T006（NSIS 数据阶段）与 T007（产品配置夹具）可并行。
- T009 / T010 / T012 可并行。
- T015（皮肤）与 T017（删问卷代码/资源）可并行。
- T021 / T022 / T024 可并行。
- T028 / T029 文档任务可并行。

### Parallel Example: US4

```text
T009  build.ps1 预卸载定义
T010  PreUninstall.nsh
T012  WaitMs 导出与版本 3.0.0
```

### Parallel Example: US3

```text
T021  DonePage 反馈状态
T022  un_done.xml 复选框
T024  build.ps1 URL/构建信息定义
```

## Implementation Strategy

### MVP First

1. 完成 T001–T005（US1）：取消勾选有确认保护。
2. 完成 T006–T008（US2）：确认后真正清除数据。
3. 完成 T009–T014（US4）：卸载前停止产品。
4. 完成 T015–T020（US5）：占位过程页 + 自动完成 + 删问卷。
5. 完成 T021–T028（US3）：完成页反馈与 footer。
6. Polish 后产出交付记录。

### Notes

- 测试与实现共用 `tests/smoke/Uninstall.Tests.ps1`，按 T005 → T008 → T018 → T027 顺序更新，不要同时改同一文件。
- 任何测试都串行执行；机器级用例加 `Elevation` 标签。
- 产品专属文案与 URL 不在主分支提交；发布时按 T029 处理产品分支。
- 契约 3.0.0 是 MAJOR：`ShowUninstallDone` 语义变化与 HTTP 问卷退役必须在 `docs/plugin-contract.md` 中写明。
