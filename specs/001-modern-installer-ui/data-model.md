# Data Model: 现代化安装向导界面

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md)

本 feature 不涉及持久化数据库。下列“实体”是 NSIS 与插件之间、以及插件内部各层之间传递的数据结构。
`core/` 中的模型为纯数据 + 纯函数，可脱离窗口单测。

---

## 1. InstallOptions（安装选项）

由首页 / 完成页收集，所有权在 NSIS（变量），插件只读写约定的变量与栈。

| 字段 | 载体 | 类型 | 默认值 | 校验规则 |
|------|------|------|--------|----------|
| installDir | `$INSTDIR` | 路径字符串 | `$PROGRAMFILES64\abcd` | 见 PathRules；NSIS `DuiValidate` 校验空间 / 可写 |
| agreementAccepted | 插件内部（首页） | bool | `false` | 为 `false` 时不允许离开首页（FR-015） |
| createDesktopShortcut | `ShowFinish` 返回值 / 静默默认 | bool | `true` | — |
| launchNow | `ShowFinish` 返回值 | bool | `false` | 仅当用户点击“立刻启动”为 `true` |

**PathRules**（`core/PathRules`，插件侧即时检查，FR-012 / Edge Cases）:

- `Normalize(path)`：去首尾空白、`/` → `\`、合并重复分隔符、去掉末尾 `\`（盘符根除外）。
- `IsValid(path)` → `PathError`：`Empty` | `NotAbsolute`（必须形如 `X:\...` 或 `\\server\share\...`）|
  `IllegalChar`（`<>"|?*` 及冒号出现在盘符之外）| `DriveRootOnly` | `TooLong`（> 240 字符，给文件留余量）| `Ok`。
- `AppendProductDir(selected, dirName)`：所选文件夹最后一段与 `dirName` 不区分大小写相同时原样返回，
  否则追加 `\dirName`。

## 2. ValidationResult（NSIS 校验结果码）

由 NSIS 回调 `DuiValidate` 写入 `$R9`，插件解析并显示对应提示（文字来自皮肤语言包）。

| 码 | 含义 | 附加数据（`$R8`） | 插件行为 |
|----|------|-------------------|----------|
| `ok` | 可以安装 | — | 进入进度页 |
| `space` | 磁盘空间不足 | `<需要KB>:<可用KB>` | 输入框下方错误提示，停留首页 |
| `readonly` | 目录不可写 | — | 错误提示，停留首页 |
| `invalid` | NSIS 判定路径无效（如驱动器不存在） | — | 错误提示，停留首页 |
| `nonempty` | 目录非空或已安装旧版本 | — | 弹出覆盖确认；确认 → 进入进度页 |

## 3. InstallProgress（安装进度）

| 字段 | 来源 | 类型 | 说明 |
|------|------|------|------|
| rawPos | 子类化进度条 `PBM_SETPOS` | int 0–30000 | NSIS instfiles 原始位置 |
| percent | `ProgressMapper` | int 0–100 | `floor(rawPos * 100 / 30000)`，单调不减 |
| displayFraction | `ProgressMapper` | double 0–1 | 绘制用，200 ms 内平滑逼近 `rawPos/30000` |
| stageText | `DuiInstaller::SetStage` | 字符串 | 如“解压文件”；显示为 “正在<stageText>(<percent>%)” |
| error | `DuiInstaller::AskRetry` | 字符串 / 空 | 非空时显示重试对话框 |

阶段（NSIS `LangString`，至少）：`stage.prepare` 准备安装 → `stage.extract` 解压文件 →
`stage.config` 写入配置 → `stage.shortcut` 创建快捷方式。

## 4. CarouselModel（轮播状态，`core/CarouselModel`）

| 字段 | 类型 | 说明 |
|------|------|------|
| count | int ≥ 0 | 轮播项数（来自皮肤） |
| index | int | 当前显示项 |
| fromIndex | int | 动画起始项 |
| direction | enum `Next` / `Prev` | `Next`：新项从右侧滑入；`Prev`：从左侧滑入 |
| animStart | 时间点 / 空 | 动画开始时刻，空表示静止 |
| nextSwitchAt | 时间点 | 下一次自动切换的计划时刻 |

**常量**: `Interval = 5000 ms`（停留）、`AnimDuration = 400 ms`（ease-out cubic）。

**操作与状态转移**:

```text
Start(now)              : index=0, nextSwitchAt = now + Interval
Tick(now)               : 若 animStart 且 now-animStart ≥ AnimDuration → 动画结束 (animStart=空)
                          若 now ≥ nextSwitchAt 且 count>1 → Go(index+1 mod count, Next, now)
                                                           nextSwitchAt += Interval + AnimDuration
                                                           (按计划时刻累加，不用 now，避免漂移)
NextClicked(now)        : Go(index+1 mod count, Next, now); nextSwitchAt = now + AnimDuration + Interval
PrevClicked(now)        : Go(index-1 mod count, Prev, now); 同上重置计时
DotClicked(i, now)      : i==index 时忽略；否则 Go(i, i>index ? Next : Prev, now)；重置计时
Stop()                  : 离开进度页，停止计时
ReducedMotion           : Go 立即完成（AnimDuration 视为 0）
count ≤ 1               : 不自动切换，不显示箭头 / 圆点
```

**派生值**: `Offset(now)` → 当前项与相邻项的水平偏移（0–1），供绘制。动画进行中再次触发 `Go`：
立即把动画跳到终点，再开始新动画（不叠加）。

## 5. ShimmerModel（扫光，`core/ShimmerModel`）

| 字段 | 类型 | 说明 |
|------|------|------|
| cycleStart | 时间点 | 本轮扫光开始时刻 |
| sweepDuration | 1500 ms | 高光从左端到已完成右端的时长（与长度无关） |
| gap | 500 ms | 两轮之间的间隔 |

**派生**: `HighlightCenterX(now, filledWidth)`：`p = (now - cycleStart) mod (sweep+gap)`；
`p > sweep` → 不绘制；否则 `x = ease(p/sweep) * filledWidth`。`filledWidth == 0` 或 ReducedMotion → 不绘制。
高光宽度 = 6 × 进度条高度（DPI 缩放后），绘制时裁剪到 `[0, filledWidth]`。

## 6. BrandConfig（品牌配置，FR-055）

| 字段 | 来源 | 说明 |
|------|------|------|
| productName | NSIS `!define PRODUCT_NAME` → `Init` 参数 | 标题、完成页大字 |
| productDirName | NSIS `!define PRODUCT_DIR` → `Init` 参数 | 默认路径与浏览时追加的目录名 |
| heroImage / slides[] / finishBackground | 皮肤 `images/` | 替换图片即可换肤，倍率规则见 skin-resources.md |
| licenseText | 皮肤 `license/<langid>.txt` | 协议全文 |
| mainExe | NSIS `!define PRODUCT_EXE` | “立刻启动”目标（NSIS 侧使用） |

## 7. PageState（页面状态机，插件 `InstallerWindow`）

```text
          Init
           │
           ▼
      ┌─────────┐  close→确认→是   ┌───────────┐
      │ Welcome │ ───────────────▶ │ Cancelled │ → ShowWelcome 返回 "cancel" → NSIS Quit
      └────┬────┘                  └───────────┘
           │ 开始安装 & 校验 ok/(nonempty+确认)
           ▼
      ┌──────────┐  AskRetry   ┌───────────┐  重试 → 回到 Installing
      │Installing│ ──────────▶ │ RetryModal│
      └────┬─────┘             └─────┬─────┘  退出 → NSIS Abort → .onInstFailed 回滚 → 退出
           │ instfiles 完成（AutoClose）
           ▼
      ┌─────────┐   立刻启动 / 完成安装 / 关闭
      │ Finish  │ ──────────────────────────▶ ShowFinish 返回 → NSIS 处理快捷方式与启动 → 退出
      └─────────┘
```

| 状态 | 关闭按钮 | 最小化 | 拖动 | 轮播 / 扫光 |
|------|----------|--------|------|-------------|
| Welcome | 可用（确认后退出） | 可用 | 可 | — |
| Installing | **禁用**（半透明） | 可用 | 可 | 运行 |
| RetryModal | 禁用 | 可用 | 可 | 暂停 |
| Finish | 可用（= 完成安装） | 可用 | 可 | — |
