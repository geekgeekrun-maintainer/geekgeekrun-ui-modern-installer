# Contract delta: DuiInstaller 插件 2.0.0 → 2.1.0（只新增）

正式文档：`docs/plugin-contract.md`（“v2.1.0”一节）。已有导出函数与返回值不变，2.0.0 的脚本不需要修改。

## 新回调 `agreement`

```nsis
GetFunctionAddress $0 DuiAgreementCheck
DuiInstaller::RegisterCallback "agreement" $0
```

| 何时调用 | 输入 | 输出 |
|----------|------|------|
| 首页点击“开始安装”、`validate` 通过（含覆盖确认）之后、显示用户协议窗口之前；每次点击都调用（同一次运行已同意过则不再调用） | `$INSTDIR` | `$R9` = `skip`：不显示协议，`ShowWelcome` 直接返回 `next`；其它值：显示协议 |

- 未注册时与 2.0.0 相同（总是显示协议）。
- 在 UI 线程同步调用（与 `validate` 相同的机制）。

## 本项目的实现（`installer/installer.nsi`）

- `DuiAgreementCheck`：`~/ABCD_INSTALLED_FLAG.txt` 的内容包含 `1234` 时 `skip`，否则（不存在、无法读取、不含）`show`。
- 标记文件的写入与删除见 [data-model.md](../data-model.md)“InstalledFlag”。

## 版本

`GetVersion` 返回 `2.1.0`（契约测试 `tests/contract/Contract.Tests.ps1`、`getversion.nsi`）。

## 测试开关（仅测试，不属于契约）

| 环境变量 | 作用 |
|----------|------|
| `DUI_AGREEMENT_ENGINE=ie` | 强制用 IE 控件显示协议 |
| `DUI_WEBVIEW2_DATA=<目录>` | 指定 WebView2 用户数据目录（不可写时应直接回落 IE、不出现错误框） |
| `ABCD_FLAG_DIR=<目录>` | 测试构建中标记文件所在目录（冒烟测试不碰真实主目录） |
