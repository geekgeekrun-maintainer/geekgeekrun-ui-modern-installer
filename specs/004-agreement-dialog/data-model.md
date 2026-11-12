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

`WebView2` → 失败（同步或异步，或 10 s 未就绪）→ `IE` → 失败 → `Failed`。测试开关 `DUI_AGREEMENT_ENGINE=ie` 跳过 WebView2。

- WebView2 用户数据目录：`$PLUGINSDIR\wv2\<第 n 次打开>`；创建并写入探测文件失败 → 不启动 WebView2，直接 `IE`。
- 异步失败 / 超时改用 `IE` 前，结束本进程启动的 msedgewebview2 浏览器进程（连同它可能弹出的错误框）。
- 测试开关 `DUI_WEBVIEW2_DATA=<目录>` 指定数据目录。

## InstalledFlag（`~/ABCD_INSTALLED_FLAG.txt`，NSIS 管理）

| 属性 | 值 |
|------|----|
| 路径 | `$PROFILE\${PRODUCT_NAME}_INSTALLED_FLAG.txt`；测试构建（`TEST_HOOKS`）可由环境变量 `ABCD_FLAG_DIR` 指定目录 |
| 内容 | `1234`（`INSTALLED_FLAG_TOKEN`），安装区段最后写入（静默安装也写） |
| 跳过协议 | 文件内容（逐行读取）包含 `1234` → 回调 `agreement` 返回 `skip`；不存在 / 无法读取 / 不含 → `show` |
| 删除 | 安装失败回滚时；卸载时未勾选“保留所有配置”（静默卸载总是保留） |

## 卸载进度状态文字

`正在{stage}({percent}%)` → 卸载完成、进度条显示到 100% 且最后一次扫光结束后 → `un.progress.done`（“卸载完成” / “Uninstall complete”）。
