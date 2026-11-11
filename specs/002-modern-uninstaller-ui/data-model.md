# Data Model: 现代化卸载向导界面

## 1. UninstallOptions（确认页 → NSIS）

| 字段 | 类型 | 说明 |
|------|------|------|
| `start` | `start` \| `cancel` | 用户点“开始卸载”还是退出（暂不卸载 / 关闭 / Esc） |
| `keepConfig` | `1` \| `0` | “保留所有配置”是否勾选，默认 `1` |

## 2. SurveyForm（过程页内部，发送时序列化）

| 字段 | 取值 | 表单字段名 |
|------|------|-----------|
| 原因 | 0..8 个稳定 id：`unmet_needs` `conflict` `disk_space` `hard_to_use` `slow` `ads` `not_mine` `reinstall` | `reasons`（逗号分隔，可为空串） |
| 建议 | 自由文本，换行 `\r\n` → `\n` | `suggestion` |
| 联系方式类型 | `qq` \| `email` \| `wechat`（默认 `qq`） | `contact_type` |
| 联系方式内容 | 自由文本，不校验 | `contact` |
| 产品名 / 语言 | `ABCD` / `1033` `2052` | `product`、`lang` |

序列化：`application/x-www-form-urlencoded; charset=UTF-8`，值按 UTF-8 百分号编码（空格 → `%20`）。

## 3. UninstallProgress

| 字段 | 说明 |
|------|------|
| `percent` | 0–100，单调不减，由脚本上报 |
| `stage` | 阶段文字（`删除文件` `删除快捷方式` `清理注册表` `清理配置`） |
| `completed` | 过程页是否已收到“完成”（`ShowUninstallDone` 进入时置位，解禁“下一步”） |

## 状态机

```
Confirm --开始卸载--> Progress(running) --Section 结束 / ShowUninstallDone--> Progress(completed)
Confirm --暂不卸载 / 关闭 / Esc--> (退出，无对话框，不打开 URL)
Progress(completed) --下一步 或 关闭--> POST 问卷 --> Done --关闭--> (退出，打开 URL)
```
