# Contract: 皮肤资源（skin.zip）

> **Updated by [004-agreement-dialog](../../004-agreement-dialog/contracts/skin-resources-delta.md)**: `license/*.txt`、`chk_agree`、`link_license`
> 与相关文案已删除，协议改为 `agreement.xml` 窗口 + `agreement/*.html` 网页。

**Scope**: `ui/skin/` 目录结构、命名规则、语言包键、位图倍率规则。构建时打包为 `skin.zip`，
以 `RCDATA` 资源嵌入 `DuiInstaller.dll`，运行时用 `CPaintManagerUI::SetResourceZip` 从内存加载。

## 目录结构

```text
skin/
├── window.xml          # 根窗口：标题、右上角按钮、页面容器、阴影参数、字体定义
├── welcome.xml         # 首页
├── progress.xml        # 进度页
├── finish.xml          # 完成页
├── dialogs.xml         # 退出确认 / 用户协议 / 重试 / 错误 对话框（窗口内遮罩层）
├── lang/1033.xml       # 英文
├── lang/2052.xml       # 简体中文
├── license/1033.txt    # UTF-8，用户协议全文
├── license/2052.txt
└── images/             # 照片类位图（JPEG）与透明插图（PNG 索引色 + alpha）
    ├── welcome_hero.jpg  welcome_hero@125.jpg … welcome_hero@250.jpg（首页头图）
    ├── carousel_bg.jpg（轮播共享背景，6 个倍率）
    ├── carousel_art1.jpg … carousel_art4.jpg + carousel_art1_mask.png … carousel_art4_mask.png（轮播左侧插图，750×750 高清母版（2.5x）+ 无损灰度 alpha 蒙版，运行时按 DPI 缩放）
    ├── finish_bg.jpg（完成页背景，6 个倍率）
    ├── finish_icon.jpg + finish_icon_mask.png / finish_check.png（完成页应用图标 473×473（2.5x，JPEG+无损 alpha 蒙版）与对勾图层 138×138 无损 PNG）
    ├── un_icon.jpg / un_icon_mask.png（卸载确认/进度/完成页共用 713×798（2.5x）高清卸载图标 + 无损灰度 alpha 蒙版；背景复用 finish_bg.jpg）
    └── finish_bg.jpg（6 个倍率）
```

**实现验证中确认的 DuiLib 行为（编写皮肤时必须遵守）**:

- `<Include source="x.xml"/>` 只插入被包含文件**根元素的子节点**，根元素本身（连同其 `name` / `visible`
  等属性）会被丢弃。因此 `welcome.xml`、`progress.xml`、`finish.xml`、`dialogs.xml` 都以 `<Window>` 作为
  包装根，真正的页面容器放在其内。
- `Box` 是 DuiLib 内置的 `Container` 别名，自定义圆角容器因此命名为 **`RoundBox`**。
- DuiLib 的 `@<scale>` 位图查找只认精确倍率（113% 会去找不存在的 `@113`），所以照片类位图不走 DuiLib 的
  `bkimage`，而由 `ScaledImage` / `Carousel` 控件按最近的已发布倍率加载并高质量缩放（`controls/ImageCache`）。
- DuiLib 的 `roundcorner` 用 `SetWindowRgn`（锯齿），窗口圆角改由根容器 `Root radius="8"` 写入抗锯齿 alpha 遮罩。
  阴影窗口按父窗口的区域挖空，而 `WindowImplBase::OnSize` 总会设置矩形区域，所以插件把 `Root` 的半径传给
  阴影（`patches/duilib/0002-shadow-round-corners.patch`），圆角外侧才会有阴影而不是透出桌面。
- Label 的 `valign` 属性会清除 `DT_WORDBREAK`：需要换行的文字 MUST 把 `wordbreak="true"` 写在 `valign`
  **之后**，否则文字不换行、超出部分被容器裁掉。
## 尺寸与 DPI 规则（Constitution VI）

- 所有 XML 中的坐标、尺寸、字号按 **100%（96 DPI）** 书写，由 Duilib 按当前 DPI 缩放。
- 窗口逻辑尺寸：**760 × 490**（不含阴影）；圆角半径 8；首页头图区高 360、底部面板高 130；
  进度页轮播区高 401、进度条高 14（紧贴轮播区下沿、全宽）、底部面板高 75；完成页全窗背景。
  数值按设计稿截图比例推算（假定截图为 200% 缩放），最终以设计评审为准，只改 XML。
- 位图：基准文件对应 100%，`@125/@150/@175/@200/@250` 分别为 1.25–2.5 倍像素尺寸。
  `scripts/check-assets.ps1` 校验：每个被 XML 引用的位图 6 个倍率齐全，且像素尺寸 = 基准 × 倍率（±1 px）。
  透明插图图层（`Carousel` 的 `slides` 与 `AlphaImage` 的 `image`/`mask`）例外：使用单张无损真彩 PNG
  母版，运行时由 GDI+ 高质量缩放并 alpha 合成，避免调色板量化造成的色彩断层。
- **禁止**用位图绘制图标、按钮背景、复选框、箭头、阴影——这些由自定义控件矢量绘制。

## 控件命名（插件代码依赖，改名属于契约变更）

| 页面 | name | 类型 | 说明 |
|------|------|------|------|
| window | `title` | GText | “<产品名> 安装程序” |
| window | `btn_min` / `btn_close` | CaptionButton | `hovercolor` 蓝 / 红，渐隐 |
| window | `pages` | TabLayout | 0=welcome 1=progress 2=finish |
| window | `overlay` / `captionbar` | VerticalLayout | 对话框层 / 标题栏层（`Root` 叠放三层） |
| welcome | `hero` | ScaledImage | `image="images/welcome_hero.jpg"` |
| welcome | `path_box` | RoundBox | 包住 `edit_path` 与 `btn_browse` 的圆角边框 |
| welcome | `edit_path` / `btn_browse` | Edit / GradientButton(`style="flat"`) | 浏览按钮文字 `浏览(&B)` 决定 Alt+B |
| welcome | `chk_agree` / `link_license` | VectorCheckBox / LinkText | `shortcut="A"` 在复选框 |
| welcome | `btn_install` | GradientButton | 文字 `开始安装(&I)`，Enter 默认动作 |
| welcome | `lbl_path_error` | GText | 校验错误提示（默认隐藏） |
| progress | `carousel` | Carousel | `image="images/carousel_bg.jpg"` + `slides="images/carousel_art1.jpg;…"`（分号分隔，顺序即轮播顺序）+ `masks="images/carousel_art1_mask.png;…"`（可选灰度 alpha 蒙版）+ `texts="carousel.1;…"`（文字语言键前缀） |
| progress | `progress` | ShimmerProgress | 与轮播叠放在同一 415 高容器底部 |
| progress | `lbl_status` | GText | “正在…(n%)” |
| welcome | `chk_shortcut` | VectorCheckBox | 文字 `创建桌面快捷方式(&D)`，默认勾选（插件 2.0.0 起在首页） |
| finish | `lbl_done` / `btn_launch` / `btn_finish` / `chk_website` | GText / GradientButton / GradientButton(`style="outline"`) / VectorCheckBox | 文字中的 `&L` / `&F` / `&W`；复选框默认勾选（插件 2.0.0；本产品分支已去掉 `chk_readme`） |
| dialogs | `dlg_title` / `dlg_close` / `dlg_scroll` / `dlg_text` / `dlg_btn_0` / `dlg_btn_1` | GText / CaptionButton / ScrollArea / GText / GradientButton | 默认按钮（Enter）显示为主按钮样式；`dlg_close` 等同 Esc，无取消项时隐藏；遮罩层叠在标题栏之上 |

快捷键：按钮 / 复选框文字中的 `&X` 自动成为 Alt+X（`GradientButton`、`VectorCheckBox` 读取文字设置
`shortcut`）；插件自行查找快捷键且只在可见控件中查找，隐藏页面的快捷键不会生效。对话框打开时，
不按 Alt 直接按字母也有效（与 Windows 消息框一致）。

鼠标指针：按钮、复选框、链接可点击时为手形，禁用时为 not-allowed（`IDC_NO`）。

每个可交互控件 MUST 设置 `accname`（语言包键）供 MSAA 使用（FR-052）。

## 自定义控件属性

**颜色写法**：所有颜色属性统一使用 Duilib 的 `#AARRGGBB`（例如 `#66FFFFFF` 为 40% 不透明白色）；
不透明颜色可写 `#RRGGBB`。不要使用 CSS 风格的 `#RRGGBBAA`。

| 控件 | 属性 | 示例 |
|------|------|------|
| Root | `radius="8"` | 根容器：叠放各层 + 抗锯齿圆角 |
| GText | 标准 Label 属性（`font` `textcolor` `align` `valign` `wordbreak` `endellipsis` `autocalcwidth/height`） | GDI+ 文字（分层窗口 alpha 正确）+ `&X` 下划线 |
| ScaledImage | `image="images/hero.jpg"` | 照片类位图，按最近倍率加载并 cover 填充 |
| AlphaImage | `image="images/finish_icon.jpg"`（可选 `mask="images/xxx_mask.png"`） | 透明图层：`image` 为无损真彩 PNG 母版或高清 RGB 图 + 独立灰度 alpha 蒙版（如 2.5x JPEG + 蒙版），按控件矩形经 GDI+ 缩放并保留 alpha 绘制 |
| RoundBox | `boxcolor` `boxborder` `boxfocusborder` `boxradius` `boxborderwidth` | 圆角边框容器（子控件获得焦点时边框高亮） |
| ScrollArea | — | 矢量滚动条（可拖动滑块、点击轨道翻页、滚轮）+ 键盘滚动（协议正文） |
| GradientButton | `style="fill\|outline\|flat"` `gradient="#FF14E2F0,#FF4A62B2"` `angle="20"` `radius="6"` `hotlight="1.08"` `focusondark="true"` | 开始安装 / 立刻启动 / 完成安装 / 浏览 |
| CaptionButton | `glyph="min\|close"` `hovercolor="#FF3AA8E0"` `glyphcolor` `hoverglyphcolor` `glyphsize="18"` `hoverfade="true"` | 右上角按钮（自上而下渐隐的悬停背景，直角矩形，由窗口 / 卡片的外形裁切圆角，004 起）；对话框关闭按钮：平时无背景、黑色图标；悬停时纯红背景（`hoverfade="false"`）、白色图标 |
| ShimmerProgress | `fill="#FF0070C0,#FF00A89C"` `track="#66FFFFFF"` `shimmercolor="#C0FFFFFF"` | 进度条（轨道为半透明白，叠在品红背景上呈浅粉色，与图3 一致） |
| Carousel | `image="bg.jpg"` `slides="art1.jpg;art2.jpg"` `masks="art1_mask.png;art2_mask.png"` `texts="carousel.1;carousel.2"` | 分层轮播（仅展示）：背景层 + 透明插图层 + 文本层实时合成；插图资产统一为 300×300 画布（内容可见面积相同、透明度重心位于画布中心），整体绘制在 100% 下中心 x=203/y=207.5 的同一插槽中；每 4 秒切换并循环，300 ms 淡出淡入（`core/CarouselModel` 固定） |
| VectorCheckBox | `theme="light\|dark"` `bordercolor` `boxsize="22"` `gap="10"` `checkcolor="#FF14A8E0"` | 协议 / 快捷方式；`bordercolor` 可覆盖主题默认边框色（如浅色完成页的 `#19373B`） |

## 语言包键（lang/<langid>.xml）

```text
window.title          = "{product} 安装程序" | "{product} Setup"
welcome.path_label    = "安装路径" | "Install location"
welcome.browse        = "浏览(&B)" | "&Browse"
welcome.agree_prefix  = "我已阅读并接受" | "I have read and accept the "
welcome.license_link  = "用户协议" | "License Agreement"
welcome.install       = "开始安装(&I)" | "&Install"
welcome.clean         = "进行干净安装(&C)" | "Perform a clean install (&C)"
welcome.clean_confirm_body = "你确定要清除本程序的较旧安装保留的配置、职位数据和缓存吗？" | "Are you sure you want to clear the settings, job data, and cache kept from the previous installation?"
welcome.need_agree    = "请先阅读并接受用户协议" | "Please accept the License Agreement first"
path.err.empty / .not_absolute / .illegal_char / .too_long / .space / .readonly / .invalid
confirm.overwrite / confirm.exit / common.yes / common.no
progress.format       = "正在{stage}({percent}%)" | "{stage}... ({percent}%)"
carousel.N.title / carousel.N.body = 轮播第 N 张的右侧文字层；值里的 "\n" 为强制换行（N=1..4）
finish.done           = "{product}"（完成页第一行）
finish.brand_name     = "甲乙丙丁"（完成页第二行；产品配置可用 brandName 覆盖，如 geekgeekrun 为"牛人快跑"）
finish.subtitle       = "安装成功，祝求职顺利" | "Installed successfully. Good luck!"
finish.launch         = "立刻启动(&L)" | "&Launch now"
finish.finish         = "完成安装(&F)" | "&Finish"
finish.shortcut       = "创建桌面快捷方式(&D)" | "Create &desktop shortcut"
retry.title / retry.retry / retry.exit
license.title / license.close
a11y.*                = 读屏名称（如 a11y.btn_close = "关闭" | "Close"）
```

`&` 标记的字母渲染为下划线并作为 Alt 快捷键；`{product}`、`{stage}`、`{percent}` 为插件替换的占位符。

## 换肤 / 换品牌（FR-055）

替换 `images/` 中同名位图（保持 6 倍率）、`license/*.txt`、语言包文字，修改 `build.ps1` 传入的
`PRODUCT_*` 定义即可，无需改动 C++ 代码。
