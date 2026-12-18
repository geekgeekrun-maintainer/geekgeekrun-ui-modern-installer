# Skin & Language Resources Delta

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

## `ui/skin/un_confirm.xml`

控件结构不变；`chk_keep` 的文案来自语言资源，因此 XML 不需要改。落地时在 100% / 150% / 200% 下检查：
- 更长的中文文案不换行、不裁切；
- 英文文案在 330 px 的左侧面板内完整显示；若不足，优先缩短英文措辞，而不是挤压右侧按钮。

## `ui/skin/un_progress.xml`（重写）

删除：`GradientBar` 标题条、`un.survey.*` 标题、8 个 `chk_reason_*`、`memo_suggest`、`combo_contact`、`edit_contact`、`btn_next`。

保留/新增（402 + 14 + 74 = 490，状态栏高度与设计参考一致）：

```xml
<Window>
<VerticalLayout name="page_progress" bkcolor="#FFF7F7F7">
  <Container height="402">
    <ScaledImage name="hero" image="images/hero.jpg" />
    <HorizontalLayout mouse="false">
      <GText name="lbl_bye" font="3" textcolor="#FFFFFFFF" valign="vcenter" textpadding="70,26,0,0" mouse="false"
             resourcetext="true" text="un.progress.bye" accname="@text" />
      <VerticalLayout width="242" padding="0,0,65,0" mouse="false">
        <Control height="106" mouse="false" />
        <RecycleIcon name="recycle_icon" height="190" color="#A6FFFFFF" mouse="false" />
        <Control mouse="false" />
      </VerticalLayout>
    </HorizontalLayout>
  </Container>
  <ShimmerProgress name="progress" height="14" mouse="false" fill="#FF0070C0,#FF00A89C" track="#FFE9E9E9"
                   shimmercolor="#C0FFFFFF" />
  <HorizontalLayout height="74" bkcolor="#FFF7F7F7">
    <GText name="lbl_status" font="0" textcolor="#FF333333" valign="vcenter" textpadding="26,0,26,0"
           endellipsis="true" accname="@text" />
  </HorizontalLayout>
</VerticalLayout>
</Window>
```

- 占位插图复用确认页的 `hero.jpg` 与 `RecycleIcon`，不新增位图；后续可替换为正式插图而不改布局。
- 没有问卷控件、没有“下一步”；进度与状态仍由 `${DuiUnStage}` / `${DuiUnProgress}` 驱动。
- 关闭按钮在卸载期间禁用；进度 100% 后自动进入完成页。

## `ui/skin/un_done.xml`

在“关闭”按钮行之后新增（高度预算：490 窗口内仍有余量）：

```xml
<Control height="26" />
<HorizontalLayout height="44">
  <Control />
  <VectorCheckBox name="chk_feedback" theme="dark" boxsize="22" gap="10" font="7" textcolor="#FFFFFFFF"
                  selected="true" shortcut="F" resourcetext="true" text="un.feedback" accname="@text" />
  <Control />
</HorizontalLayout>
<Control />
```

- 深色主题与完成页的渐变背景一致。
- 默认勾选；`DonePage::Enter` 每次进入都重置为勾选，避免上一轮的取消状态残留。
- `accname="@text"` 让读屏直接读出完整文案。

## 语言资源分两套命名空间

- **DuiLib 皮肤**（`ui/skin/lang/2052.xml`、`1033.xml`）：确认对话框、占位过程页、完成页复选框。
- **NSIS**（`installer/lang/SimpChinese.nsh`、`English.nsh`）：卸载阶段文字、`un.FeedbackUrl` 构造的标题与正文 footer。
- 两套资源互不读取；同一个概念需要在两边各写一次时，键名用不同前缀区分（NSIS 用 `un.fb.` / `un.stage.`）。

### DuiLib 皮肤语言键（主分支通用文案）

| 键 | 简体中文 `2052.xml` | English `1033.xml` |
|----|---------------------|--------------------|
| `un.keep` | 保留所有程序配置、职位数据及缓存 (&K) | Keep all app settings, job data, and cache (&K) |
| `un.clear.title` | 清除配置和记录 | Clear settings and records |
| `un.clear.body1` | 你确定要清除本程序的配置、职位数据和缓存吗？ | Are you sure you want to clear this application's settings, job data, and cache? |
| `un.clear.body2` | 这可以确保你在下次安装时可以进行干净安装，但会丢失本次产生的所有历史记录 | This ensures a clean install next time, but all history from this installation will be lost. |
| `un.clear.confirm` | 确认(&O) | Confirm (&O) |
| `un.clear.cancel` | 取消(&C) | Cancel (&C) |
| `un.progress.bye` | 期待再见! | See you again! |
| `un.feedback` | 我期望反馈卸载原因(&F) | I'd like to share why I uninstalled (&F) |

### NSIS `LangString`（`installer/lang/*.nsh`）

| 键 | 简体中文 | English |
|----|----------|---------|
| `un.stage.stop` | 停止程序 | Stopping the application |
| `un.fb.title_prefix` | 卸载反馈 - | Uninstall feedback - |
| `un.fb.intro` | 感谢你花时间告诉我们卸载原因。 | Thanks for taking the time to tell us why you uninstalled. |
| `un.fb.version` | 版本号： | Version: |
| `un.fb.commit` | 提交： | Commit: |
| `un.fb.os_info` | 操作系统信息: | OS info: |

- 中文的 `un.fb.version` / `un.fb.commit` 使用全角冒号；`un.fb.os_info` 使用与 issue #137 一致的半角冒号加空格（值末尾包含一个空格）。
- footer 的行模板（`> ` 前缀、反引号、行末两个空格）在 `un.FeedbackUrl` 中组装，不写进语言资源。

## 删除的资源

| 资源 | 原因 |
|------|------|
| `un.survey.title`、`un.survey.suggest`、`un.survey.contact` | 调查表单移除 |
| `un.reason.0`–`un.reason.7` | 调查表单移除 |
| `un.contact.wechat` | 调查表单移除 |
| `un.next` | “下一步”移除 |
| `a11y.memo`、`a11y.combo_contact`、`a11y.edit_contact` | 调查控件移除 |
| `GradientBarUI`（若确认无其它使用） | 调查页标题条移除 |

## 产品分支覆盖（`geekgeekrun`）

产品分支只改两处文案，不改结构：

| 键 | 产品值 |
|----|--------|
| `un.keep` | 保留所有程序配置、职位数据及缓存 (&K) |
| `un.clear.body1` | 你确定要清除本程序的配置、职位数据和缓存吗？ |

主分支不出现“求职记录”四个字，也不出现产品名。

## 既有资源

- `un.close`、`un.progress.initial`、`un.progress.done`、`progress.format` 不变。
- `dialogs.xml` 不变：确认对话框复用 3 个按钮槽位中的 2 个。
