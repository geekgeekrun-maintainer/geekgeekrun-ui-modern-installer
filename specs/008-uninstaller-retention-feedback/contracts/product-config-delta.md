# Product Config Delta

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

主分支不新增产品名或产品路径，只让现有 `-ProductConfig` JSON 承担四项职责：反馈网址、数据目录、构建信息、预卸载命令。

## `version` / `buildVersion` / `buildHash`

- 产品打包脚本（`packages/ui/scripts/build-nsis-installer.ps1`）读取 `packages/ui/src/common/build-info.json`，把三个字段原样写入产品配置：
  ```json
  {
    "version": "0.17.4",
    "buildVersion": 41,
    "buildHash": "9d3408d1f3fd5bba0e44736233408e2be2e48536"
  }
  ```
- 构建时生成：
  - `PRODUCT_VERSION`：`version`（已有）。
  - `PRODUCT_BUILD`：`buildVersion`（新）。
  - `PRODUCT_COMMIT`：`buildHash`（新，footer 显示前 6 位）。
- 安装器不在运行期读取 `build-info.json`；它是构建期文件，安装后的机器上没有。
- 没有 `buildVersion` 时 footer 省略 `(<构建号>)`；没有 `buildHash` 时省略“提交”行。

## `uninstallDoneUrl`

- 语义扩展：从“卸载完成后无条件打开的网页”变为“用户勾选‘我期望反馈卸载原因’后打开的反馈网页”。
- 构建时额外生成：
  - `UNINSTALL_DONE_SEP`：网址含 `?` 时为 `&`，否则为 `?`。
  - `UNINSTALL_FEEDBACK`：网址非空为 `1`，否则为 `0`（为 `0` 时完成页隐藏复选框）。
- geekgeekrun 取值：
  ```json
  "uninstallDoneUrl": "https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey"
  ```
- 演示构建不提供该键时沿用 `installer.nsi` 的 `http://example.com/uninstall-survey` 与 `UNINSTALL_FEEDBACK=1`，测试构建行为可预测。

## `preUninstallArgs` / `preUninstallTimeoutMs`

- 语义：卸载开始、删除任何文件之前，先以无界面方式运行产品主程序并传入 `preUninstallArgs`；该命令自己完成“优雅停止 → 等 5 秒 → `taskkill /F /IM`”。安装器限时等待它退出，失败/超时时执行兜底 taskkill。
- geekgeekrun 取值：
  ```json
  {
    "preUninstallArgs": "--uninstall",
    "preUninstallTimeoutMs": 60000
  }
  ```
- 构建时生成 `PRODUCT_PRE_UNINSTALL_ARGS` / `_TIMEOUT_MS`；`preUninstallArgs` 为空时不生成，卸载器跳过整个预卸载步骤。
- 5 秒等待与主 taskkill 是产品命令的内部行为，不需要安装器配置。
- 演示构建不提供这些键，行为与 2.3.0 一致（不执行预卸载）；测试通过产品配置夹具覆盖。
- 安装器不在运行期读取产品仓库文件；参数与时机由构建期注入。

## `dataDirs`

- 语义不变：未保留配置时递归删除的目录列表。
- geekgeekrun 必须包含用户主目录下的数据目录：
  ```json
  "dataDirs": ["$PROFILE\\.geekgeekrun"]
  ```
- `$PROFILE`、`$LOCALAPPDATA` 等 NSIS 变量在生成的 `.nsh` 中原样保留；卸载器在删除前把 shell 上下文切到当前用户，机器级安装下也指向发起卸载的用户。
- 演示/模板构建不配置 `dataDirs` 时删除 `$PROFILE\.abcd-installer`（测试用 `ABCD_CLEAN_DIR` 重定向）。

## geekgeekrun 打包配置示例（产品仓库，不属于本仓库）

```json
{
  "name": "GeekGeekRun",
  "dir": "geekgeekrun",
  "exe": "geekgeekrun.exe",
  "version": "0.17.4",
  "buildVersion": 41,
  "buildHash": "9d3408d1f3fd5bba0e44736233408e2be2e48536",
  "uninstallDoneUrl": "https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey",
  "preUninstallArgs": "--uninstall",
  "preUninstallTimeoutMs": 60000,
  "dataDirs": ["$PROFILE\\.geekgeekrun"],
  "legacy": { "...": "..." }
}
```

## 验收

- 用上述配置构建后：
  - 卸载开始后、删除前先运行 `geekgeekrun.exe --uninstall`；该命令自己等 5 秒并 taskkill，安装器等它退出；
  - 未勾选保留 → `~/.geekgeekrun` 整目录被删除；
  - 勾选保留 → 目录原样保留；
  - 过程页没有调查表单与“下一步”，进度 100% 后自动进入完成页；
  - 完成页勾选反馈 → 打开的网址以 `&title=` / `&body=` 追加在 `category` 之后；
  - 正文 footer 为 `版本号：0.17.4(41)`、`提交：9d3408`，以及 `操作系统信息: Windows_NT / <release> / <arch>` 一行（三个系统值在 Markdown 中分别用反引号包裹）。
- 主分支的全套测试不依赖 geekgeekrun 配置。
