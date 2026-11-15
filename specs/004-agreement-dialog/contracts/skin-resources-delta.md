# Contract delta: 皮肤资源（相对 specs/001-modern-installer-ui/contracts/skin-resources.md）

## 删除

- `license/1033.txt`、`license/2052.txt`
- welcome：`chk_agree`、`link_license`、`lbl_agree_suffix`
- 文案：`welcome.agree_prefix`、`welcome.license_link`、`welcome.agree_suffix`、`welcome.need_agree`、`license.close`、`a11y.chk_agree`

## 新增

- `agreement.xml`（独立窗口皮肤）：`dlg_title`（GText）、`btn_close`（CaptionButton）、`web_host`（容器，网页子窗口的位置）、
  `btn_disagree`、`btn_agree`（GradientButton，主按钮为 `btn_agree`）
- `agreement/page.html`、`agreement/1033.html`、`agreement/2052.html`（见 [agreement-page.md](agreement-page.md)）
- 文案：

| id | zh-CN | en-US |
|----|-------|-------|
| `license.title`（保留） | 用户协议 | License Agreement |
| `agreement.disagree` | 我不同意上方协议(&D) | I do not agree (&D) |
| `agreement.agree` | 我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(&A) | I have read and accept the risks above, and choose to continue (&A) |
| `agreement.toast` | 您还有{n}条没有读完，读完就打勾标记一下吧 | {n} item(s) not read yet. Check each one once you have read it. |
| `agreement.clause` | 条款 {n} | Clause {n} |
| `agreement.err` | 无法显示用户协议 | Unable to display the License Agreement |

## 首页布局

`chk_shortcut` 移到原复选框行的最左侧（图3）。

## 验收后追加（2026-11-12）

- 文案：`un.progress.done` = “卸载完成” | “Uninstall complete”（卸载进度页结束后的状态文字）。
- `CaptionButton`：删除 `corner` / `cornerradius` 属性（`window.xml`、`window_un.xml`、`dialogs.xml`、`agreement.xml`）。悬停背景
  一律为直角矩形，由所在窗口 / 卡片的外形裁切：主窗口由 `RootUI` 的抗锯齿圆角遮罩、协议窗口由 DWM（Windows 11 圆角，
  Windows 10 直角）、对话框卡片由 `RoundBox` 裁切。
- `RoundBox`（`BoxUI`）：子控件按圆角矩形裁切，边框最后绘制（盖住裁切边缘）；`GradientButton style="flat"` 的悬停背景也改为直角。
- 文字渲染（非皮肤属性，记录于此便于换皮肤时参考）：所有原生文字经 `gfx::DrawText` 以 ClearType 渲染，避免灰度抗锯齿让
  Microsoft YaHei UI Regular 显得像细体。
