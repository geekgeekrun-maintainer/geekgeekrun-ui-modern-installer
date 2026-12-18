# Contract delta: 皮肤资源（卸载）

新增文件：`ui/skin/window_un.xml`、`un_confirm.xml`、`un_progress.xml`、`un_done.xml`；语言包 `lang/1033.xml` / `lang/2052.xml` 新增键
（按钮文字均带 `&amp;X` 助记符）。

| 控件名 | 页面 | 说明 |
|--------|------|------|
| `lbl_confirm`、`un_confirm_bg`、`un_confirm_icon` | 确认页 | 居中标题（`#19373B`）；云朵背景（复用 `finish_bg.jpg`）+ 2.5x 高清卸载图标（共用 `un_icon.jpg` 713×798 + 无损灰度 alpha 蒙版 `un_icon_mask.png`），三层分离 |
| `chk_keep`（K）、`btn_start`（U）、`btn_cancel`（C） | 确认页 | 保留配置 / 开始卸载（描边）/ 暂不卸载（渐变） |
| `chk_reason_0..7`、`memo_suggest`、`combo_contact`、`edit_contact` | 过程页 | 问卷控件 |
| `progress`、`lbl_status`、`btn_next`（N） | 过程页 | 进度条、状态文字、下一步 |
| `lbl_done`、`btn_close_done`（L） | 完成页 | 标题、关闭 |

不新增位图（回收图标与标题栏渐变由 GDI+ 矢量绘制）；确认页与完成页的背景复用 `images/hero*.jpg`、`images/finish_bg*.jpg`（已有 6 个倍率）。
