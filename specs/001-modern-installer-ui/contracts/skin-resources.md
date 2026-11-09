# Contract: 皮肤资源（skin.zip）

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
├── slides.xml          # 轮播项列表（顺序即播放顺序）
├── lang/1033.xml       # 英文
├── lang/2052.xml       # 简体中文
├── license/1033.txt    # UTF-8，用户协议全文
├── license/2052.txt
└── images/             # 仅照片类位图（JPEG）
    ├── hero.jpg  hero@125.jpg  hero@150.jpg  hero@175.jpg  hero@200.jpg  hero@250.jpg
    ├── slide1.jpg … slide4.jpg（各 6 个倍率）
    └── finish_bg.jpg（6 个倍率）
```

## 尺寸与 DPI 规则（Constitution VI）

- 所有 XML 中的坐标、尺寸、字号按 **100%（96 DPI）** 书写，由 Duilib 按当前 DPI 缩放。
- 窗口逻辑尺寸：**760 × 490**（不含阴影）；圆角半径 8；首页头图区高 360、底部面板高 130；
  进度页轮播区高 401、进度条高 14（紧贴轮播区下沿、全宽）、底部面板高 75；完成页全窗背景。
  数值按设计稿截图比例推算（假定截图为 200% 缩放），最终以设计评审为准，只改 XML。
- 位图：基准文件对应 100%，`@125/@150/@175/@200/@250` 分别为 1.25–2.5 倍像素尺寸。
  `scripts/check-assets.ps1` 校验：每个被 XML 引用的位图 6 个倍率齐全，且像素尺寸 = 基准 × 倍率（±1 px）。
- **禁止**用位图绘制图标、按钮背景、复选框、箭头、阴影——这些由自定义控件矢量绘制。

## 控件命名（插件代码依赖，改名属于契约变更）

| 页面 | name | 类型 | 说明 |
|------|------|------|------|
| window | `title` | Label | “<产品名> 安装程序” |
| window | `btn_min` / `btn_close` | CaptionButton | `hovercolor` 蓝 / 红，渐隐 |
| window | `pages` | TabLayout | 0=welcome 1=progress 2=finish |
| welcome | `hero` | Control | `bkimage=images/hero.jpg` |
| welcome | `edit_path` / `btn_browse` | Edit / Button | `shortcut="B"` 在浏览按钮 |
| welcome | `chk_agree` / `link_license` | VectorCheckBox / LinkText | `shortcut="A"` |
| welcome | `btn_install` | GradientButton | `shortcut="I"`，默认按钮（Enter） |
| welcome | `lbl_path_error` | Label | 校验错误提示（默认隐藏） |
| progress | `carousel` | Carousel | 子项来自 slides.xml |
| progress | `progress` | ShimmerProgress | — |
| progress | `lbl_status` | Label | “正在…(n%)” |
| finish | `lbl_done` / `btn_launch` / `btn_finish` / `chk_shortcut` | Label / GradientButton / OutlineButton / VectorCheckBox | `shortcut` 分别为 L / F / D |

每个可交互控件 MUST 设置 `accname`（语言包键）供 MSAA 使用（FR-052）。

## 自定义控件属性

**颜色写法**：所有颜色属性统一使用 Duilib 的 `#AARRGGBB`（例如 `#66FFFFFF` 为 40% 不透明白色）；
不透明颜色可写 `#RRGGBB`。不要使用 CSS 风格的 `#RRGGBBAA`。

| 控件 | 属性 | 示例 |
|------|------|------|
| GradientButton | `gradient="#14E2F0,#4A62B2"` `angle="20"` `radius="6"` `hotlight="1.08"` | 开始安装 / 立刻启动 |
| CaptionButton | `glyph="min|close"` `hovercolor="#3AA8E0"` `fade="vertical"` `corner="tr"` | 右上角按钮 |
| ShimmerProgress | `fill="#0070C0,#00A89C"` `track="#66FFFFFF"` `shimmercolor="#C0FFFFFF"` | 进度条（轨道为半透明白，叠在品红背景上呈浅粉色，与图3 一致） |
| Carousel | `interval="5000"` `anim="400"` `arrowsize="64"` `dotsize="8,14"` | 轮播 |
| VectorCheckBox | `boxsize="22"` `checkcolor="#14E2F0"` | 协议 / 快捷方式 |

## 语言包键（lang/<langid>.xml）

```text
window.title          = "{product} 安装程序" | "{product} Setup"
welcome.path_label    = "安装路径" | "Install location"
welcome.browse        = "浏览(&B)" | "&Browse"
welcome.agree_prefix  = "我已阅读并接受" | "I have read and accept the "
welcome.license_link  = "用户协议" | "License Agreement"
welcome.install       = "开始安装(&I)" | "&Install"
welcome.need_agree    = "请先阅读并接受用户协议" | "Please accept the License Agreement first"
path.err.empty / .not_absolute / .illegal_char / .too_long / .space / .readonly / .invalid
confirm.overwrite / confirm.exit / common.yes / common.no
progress.format       = "正在{stage}({percent}%)" | "{stage}... ({percent}%)"
finish.done           = "{product} 已安装成功" | "{product} has been installed"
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
