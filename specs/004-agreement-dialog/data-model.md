# Data Model: 用户协议弹窗

## AgreementPage（网页，内存中组装，写入 `$PLUGINSDIR\agreement.html`）

| 占位符 | 来源 | 说明 |
|--------|------|------|
| `{{lang}}` | 当前语言 | `zh-CN` / `en` |
| `{{product}}` | `Init` 的产品名 | HTML 转义 |
| `{{body}}` | `agreement/<langid>.html`（缺失时 1033） | 正文片段，原样插入 |
| `{{toast}}` | 语言包 `agreement.toast` | 含 `{n}`，由脚本替换为未勾选条数；HTML 转义 |
| `{{motion}}` | `SPI_GETCLIENTAREAANIMATION` | `motion` / `no-motion`（`<html>` 的 class） |

## Clause（网页 DOM）

- `<label class="clause">` 内含 `<input type="checkbox" aria-label="条款 N">`、`.clause-title`、可选 `.clause-body`。
- 状态：`checked`（用户勾选）、`.highlight`（仅 `checkAgreement()` 为未勾选条款添加；勾选时移除；取消勾选不添加）。

## AgreementResult（`AgreementWindow::Show` 返回）

| 值 | 触发 | 首页行为 |
|----|------|----------|
| `Accepted` | 同意按钮且 `checkAgreement()` 为真 | `ShowWelcome` 返回 `next`；本次运行记住已同意 |
| `Declined` | 不同意 / 关闭 / Esc / Alt+F4 | 停留首页 |
| `Failed` | 两种后端都无法显示 | 首页显示错误“无法显示用户协议”，停留首页 |

## Engine（后端）

`WebView2` → 失败（同步或异步）→ `IE` → 失败 → `Failed`。测试开关 `DUI_AGREEMENT_ENGINE=ie` 跳过 WebView2。
