# Tasks: 产品协议页由外部构建注入

**Input**: Design documents from `specs/008-product-agreement-page/`
**Prerequisites**: spec.md, plan.md

## Phase 1: 构建注入

- [x] T001 `scripts/pack-skin.ps1`：新增 `-AgreementPage`；外部目录整体覆盖 `agreement/`
  （跳过仓库内 `agreement/*`）；校验文件存在、目录内必须有 `page.html`；去重
- [x] T002 `ui/CMakeLists.txt`：新增 `AGREEMENT_PAGE` 缓存变量；有值时传给 `pack-skin.ps1`，
  并把页面目录加入 `DEPENDS`
- [x] T003 `scripts/build.ps1`：新增 `-AgreementPage`；配置时传 `-DAGREEMENT_PAGE`；
  `-InstallerOnly` 且传了页面时仍重新配置/打包皮肤

## Phase 2: 页面落盘与加载

- [x] T004 `ui/src/app/SkinResources.{h,cpp}`：`ReadEntries(prefix, out)` 枚举 zip 条目
- [x] T005 `ui/src/app/AgreementWindow.cpp`：`WritePage` 写整个 `agreement\`；`page.html`
  占位符替换、正文片段可选；URL 追加 `#/term-of-use`；关闭时递归删除目录
- [ ] T006 单测：`tests/unit/test_agreement_page.cpp` 补「无 body 时只替换外层占位符」
  （`ComposeAgreementPage` 本身已是纯函数且已有用例；缺的是「product 页面无 body」的显式用例）

## Phase 3: 首次运行标志

- [x] T007 `installer/installer.nsi`：`ShowWelcome` 返回 `next` 后记录已同意；安装成功收尾
  时非静默则写 `$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag`
- [x] T008 `installer/installer.nsi`：静默安装不写；安装回滚不写（与成功路径绑定）

## Phase 4: 验证

- [x] T009 `tests/smoke/ProductAgreement.Tests.ps1`：WebView2 与 IE 两种后端（10 条条款、
  未勾选 toast/高亮、全选同意）、同意后标志文件、`/S` 静默不写。用例在
  `ABCD_PRODUCT_INSTALLER` 未设置时跳过，默认 demo 套件不受影响。3/3 通过（2026-11-15）。
- [x] T010 一键构建（demo 默认页 + 传入 geekgeekrun 页面各一次）；`pack-skin.ps1` 默认/覆盖
  两种输入都验证过；`setup-agreement.exe` 与 `setup-agreement-test.exe` 均构建通过
- [x] T011 Windows 实跑结果：WebView2 与 IE 后端、静默/非静默均已记录在上面的临时脚本输出中
  （DPI 截图未做，不阻塞本变更）
