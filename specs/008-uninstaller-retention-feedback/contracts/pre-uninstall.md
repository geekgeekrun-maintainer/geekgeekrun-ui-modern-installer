# Pre-uninstall Contract: `geekgeekrun --uninstall` + 5s + taskkill

**Feature**: `008-uninstaller-retention-feedback` | **Date**: 2026-12-13

## 职责划分

| 角色 | 负责 |
|------|------|
| 产品 `--uninstall` 命令（headless / runAsNode） | 优雅停止所有 geekgeekrun 进程 → 等待 5 秒 → 执行 `taskkill /F /IM geekgeekrun.exe`（包括它自己）→ 退出 |
| 安装器 | 启动命令、限时等待它退出、失败/超时时执行兜底 taskkill、然后开始删除文件 |

安装器**不重复** 5 秒等待；正常路径下只等待命令退出。

## 产品配置

| 键 | 类型 | 默认 | geekgeekrun | 说明 |
|----|------|------|-------------|------|
| `preUninstallArgs` | string | 空 | `"--uninstall"` | 传给 `$INSTDIR\${PRODUCT_EXE}` 的参数；空则跳过整个预卸载 |
| `preUninstallTimeoutMs` | int | `60000` | `60000` | 等待命令退出的上限；超时后兜底 taskkill |

生成的 NSIS 定义：

```nsis
!define PRODUCT_PRE_UNINSTALL_ARGS "--uninstall"
!define PRODUCT_PRE_UNINSTALL_TIMEOUT_MS "60000"
```

`build.ps1` 只在 `preUninstallArgs` 非空时生成；`PreUninstall.nsh` 为超时提供 `!ifndef` 默认值（60000）。演示构建与没有该配置的产品保持 2.3.0 行为。

## 安装器执行语义

1. **时机**：用户点击“开始卸载”（静默则在流程开始时），在钩子点 7 之后、钩子点 8 与任何删除之前。
2. **启动**：`CreateProcessW`，命令行 `"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_PRE_UNINSTALL_ARGS}`，工作目录 `$INSTDIR`，`CREATE_NO_WINDOW`；不经过 shell。
3. **等待**：轮询 `GetExitCodeProcess`，间隔 100ms；交互用 `DuiInstaller::WaitMs 100`，静默/`BASELINE` 用 `Sleep 100`；总时长不超过 `PRODUCT_PRE_UNINSTALL_TIMEOUT_MS`。
4. **兜底**：命令启动失败、退出码非 0 或超时，用 `CreateProcessW` 运行 `taskkill.exe /F /IM "${PRODUCT_EXE}"`，再等待约 1s；退出码 0 视为命令已完成自己的停止流程，不再重复 taskkill。
5. **继续**：预卸载完成后，交互模式调用 `DuiRunningAppPrompt`，静默模式调用 `DuiRunningAppEnsureSilent`；然后再进入删除阶段。

## 失败处理

| 情况 | 行为 |
|------|------|
| 产品 exe 不存在 | 跳过启动，执行兜底 taskkill（best-effort），继续卸载 |
| 命令启动失败 | 记录 `DetailPrint`，执行兜底 taskkill |
| 命令退出码非 0 | 记录，执行兜底 taskkill（命令可能已用 taskkill 结束自己） |
| 命令超时 | 记录，执行兜底 taskkill；taskkill 负责结束它 |
| 兜底后产品仍在运行（交互） | 运行中对话框作为兜底；用户取消则退出，什么都不删除 |
| 兜底后产品仍在运行（静默） | 退出码 6，不删除任何文件 |

预卸载本身 MUST NOT 删除程序文件、注册表或用户数据；删除仍由后续卸载阶段执行。

## UI 与响应性

- 交互：过程页显示“停止程序”阶段（`un.stage.stop`），进度条保持在 0% 并继续扫光；`WaitMs` 保证窗口可拖动、可最小化、可重绘。
- 静默：不加载插件、不显示任何界面；用 `Sleep` 等待。
- `BASELINE` 构建不加载插件，等待统一用 `Sleep`，但执行顺序与兜底 taskkill 不变。
- 产品命令本身是无 UI 的 headless 进程；安装器不负责隐藏产品自己创建的窗口。

## 测试

- 产品配置夹具：`preUninstallArgs: "--installer-request-quit"`、`preUninstallTimeoutMs: 5000`。
- 启动演示产品后交互卸载，断言产品在删除开始前退出、卸载完成。
- 静默卸载同样执行预卸载且无 UI。
- 用 `--ignore-installer-request-quit` 让命令不退出，断言超时后兜底 taskkill 仍结束产品并继续。
- 无 `preUninstallArgs` 的演示构建：行为与 2.3.0 一致，不执行预卸载。
- 交互用例断言预卸载等待期间窗口仍可最小化/拖动（`WaitMs` 生效）。
