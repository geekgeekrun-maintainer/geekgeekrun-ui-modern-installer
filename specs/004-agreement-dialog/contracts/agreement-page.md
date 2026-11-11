# Contract: 协议网页 ↔ 原生窗口

## 全局方法

```js
window.checkAgreement() // -> boolean
```

- 全部条款已勾选：返回 `true`，无副作用。
- 否则：为每个未勾选条款加 `.highlight`，把 toast 文本中的 `{n}` 换成未勾选条数并显示 3 秒，把第一条未勾选条款滚动到可见，返回 `false`。
- 页面未加载完 / 方法不存在 / 脚本出错：原生侧按 `false` 处理。
- 原生侧只在点击“同意”时调用（WebView2：`ExecuteScript("window.checkAgreement()")`，结果 JSON `true`/`false`；IE：`IDispatch` 调用，`VT_BOOL`）。

## 页面约束

- ES5 语法（IE11 标准模式可运行）；`<meta http-equiv="X-UA-Compatible" content="IE=edge">`；`<meta charset="utf-8">`；MOTW 注释。
- 不引用外部资源（离线）；不使用 `<a href>` 跳转；没有横向滚动（`overflow-x: hidden; word-wrap: break-word`）。
- 每个复选框有 `aria-label`（“条款 N” / “Clause N”）；toast `role="alert"`。
- 替换条款：只改 `agreement/<langid>.html` 中的 `<label class="clause">` 列表，无需改原生代码。

## 原生 → 网页的限制（宿主保证）

- 只允许导航到协议页 URL；新窗口、右键菜单、开发者工具、缩放、刷新、打印、浏览器快捷键全部禁用。
- Esc（网页内或原生按钮上）= 不同意。
