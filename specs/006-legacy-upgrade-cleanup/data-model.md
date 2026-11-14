# Data Model: 单包多范围安装与升级前旧版本清理

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md)

本 feature 不引入新的持久化格式：所有状态都落在 NSIS 变量（运行期）与注册表（跨运行）中。
下表是脚本内部使用的模型，供实现与测试对照。

---

## 1. InstallScope（安装范围）

| 字段 | 取值 | 说明 |
|------|------|------|
| `id` | `machine` \| `user` | 对外一律用这两个词；注册表里写 `all` / `current`（与 NSIS 的 `/allusers`、`/currentuser` 一致） |
| `shellContext` | `all` \| `current` | `SetShellVarContext` 的实参 |
| `regRoot` | `HKLM` \| `HKCU` | 卸载注册项、产品键所在的蜂巢 |
| `defaultDir` | `$PROGRAMFILES64\${PRODUCT_DIR}` \| `$LOCALAPPDATA\Programs\${PRODUCT_DIR}` | 全新安装时的默认路径 |
| `needsElevation` | `true` \| `false` | `machine` 为 `true` |

**规则**

- 默认值 `user`（FR-002）。
- 一旦命中旧版本，取值来自旧版本记录，与参数、选择界面无关（FR-006）。
- 卸载程序的范围来自 `InstallScope` 注册表值，不来自启动参数（FR-005，见 research R3）。

---

## 2. ScopeRequest（范围请求，运行期）

| 字段 | 来源 | 取值 |
|------|------|------|
| `param` | 命令行 `/allusers`、`/currentuser` | `machine` \| `user` \| 空 |
| `showUi` | 命令行 `/choose-install-scope` 或环境变量 `ABCD_SHOW_INSTALL_SCOPE_UI=1` | `true` \| `false` |
| `elevated` | 进程令牌（`IsUserAnAdmin`）或 `/ABCDELEVATED` 标记 | `true` \| `false` |

**决策顺序（`.onInit`）**

```text
1. 探测旧版本（HKLM 优先，其次 HKCU）
2. 命中旧版本           → scope = 旧版本范围；忽略 param / showUi（记日志）
3. 未命中且 param 明确  → scope = param
4. 未命中且 showUi      → scope = user，但**先提权**（用户可能选 machine），提权后由界面决定
5. 其它                → scope = user
6. needsElevation(scope) 或 showUi 为真且未提权 → 自举提权后 Quit，子进程从第 1 步重来
```

`showUi` 为真时提权的理由：范围选择界面在欢迎页，用户可能在界面上选「所有用户」，
而提权必须发生在界面之前（UI 线程无法在运行中提权）。代价是这条**部署路径**多一次 UAC，已记入 spec Assumptions。

---

## 3. LegacyInstall（旧版本安装）

脚本里最多同时跟踪两条（machine、user 各一），用固定变量而不是数组（NSIS 无容器）：

| 字段 | 变量 | 说明 |
|------|------|------|
| 命中标记 | `$LegacyFound` | `1` = 至少命中一条（决定是否新增 `stage.legacy` 阶段，见 §4） |
| 共命中几条 | `$LegacyCount` | `1` 或 `2`，用于阶段文字 `(n/2)`（FR-026） |
| 来源 | `$LegacyKind` | `early`（早期安装包）\| `self`（本安装包上一版） |
| 卸载注册项根 | `$LegacyHive` | `HKLM` \| `HKCU` |
| 卸载注册项路径 | `$LegacyUninstKey` | 形如 `Software\Microsoft\Windows\CurrentVersion\Uninstall\<id>` |
| 卸载程序 | `$LegacyUninstaller` | 来自 `UninstallString`，去掉引号与参数（旧脚本的 `func_361` 做的是同一件事） |
| 安装目录 | `$LegacyDir` | 来自卸载项的 `InstallLocation`；缺失时取卸载程序所在目录 |
| 主程序 | `$LegacyExe` | 早期：`geekgeekrun.exe`；本安装包上一版：`InstallLocation` + `DisplayIcon` 推导，失败则跳过终止步骤 |

**判定为「旧版本」的条件**：卸载注册项存在，且 `DisplayName` 非空（避免把残留的空键当成安装）。

**两个维度**（两者正交，都要覆盖）：

- **来源**：`early` / `self`（spec FR-010）。
- **范围**：`machine`（HKLM）/ `user`（HKCU）（spec FR-004、FR-007）。

清理按「范围」逐个进行：本次安装为机器级时，即使决定范围的是机器级记录，也 MUST 再去 HKCU 找一次用户级记录并清理（FR-007）；
反之用户级安装不碰 HKLM。这一条与「来源」无关，两类来源都适用。

---

## 4. CleanupOutcome（清理结果，每个旧版本一条）

| 结局 | 判据 | 对流程的影响 |
|------|------|--------------|
| `cleaned` | 子进程退出码 0 或 3010/1641（需要重启类视为成功），且**复核**卸载注册项已消失 | 无（并删除已清空的旧安装目录，非空则保留；FR-025） |
| `dead-key` | 卸载注册项在，但 `$LegacyUninstaller` 文件不存在 | 删除该注册项；**不算失败**（FR-042） |
| `failed` | 退出码非 0 且不属于「需要重启」；或 `WaitForSingleObject` 返回 `WAIT_TIMEOUT`(258)；或子进程结束后复核注册项**仍在** | 记日志，继续安装（FR-040） |
| `open-failed` | `CreateProcessW` 返回假（文件损坏、路径过长、被策略拦截等） | 记日志，继续安装 |

`cleaned` 与 `failed` 的分界必须靠**复核**（子进程退出后再读一次卸载注册项），不能只看退出码：
旧卸载器可能返回 0 却因为权限不足而没删掉键。

**阶段文字**（FR-026）：只命中一条时上报 `stage.legacy`；命中两条时在同一阶段文字后追加 `(1/2)`、`(2/2)`。
不新增第二个 LangString——阶段文案保持不变，计数作为参数拼接。

**落日志格式**（写入 `$INSTDIR\dui-install.log`，`;` 开头 = 注释行，不参与卸载的文件清单）：

```text
; legacy early  HKCU  exit=1
; legacy self   HKLM  timeout
; legacy early  HKCU  dead-key removed
```

前两段固定为 `source` 与 `hive`，第三段是结局。卸载程序逐行读日志时只认 `F|` / `D|` 前缀，注释行被自然忽略——
不需要修改 `DuiRemoveLogged`。

---

## 5. 新增的注册表值

| 位置 | 值名 | 类型 | 取值 |
|------|------|------|------|
| `<范围蜂巢>\Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}` | `InstallScope` | REG_SZ | `all` \| `current` |

写入时机：安装区段写卸载注册项时，与其它 `WriteRegStr` 一起。删除时机：卸载程序随整个卸载项一起删除。
不写进产品键（`Software\${PRODUCT_NAME}`）——本项目不使用产品键。

---

## 6. LangString 新增（`installer/lang/*.nsh`）

| 名称 | 简体中文 | 英文 |
|------|----------|------|
| `stage.legacy` | `清理旧版本` | `Removing old version` |
| `legacy.note` | `将自动卸载已安装的旧版本，保留您的配置，安装位置保持不变。` | `The installed old version will be removed automatically. Your configuration is kept and the install location stays the same.` |
| `path.locked` | `升级安装，安装位置不可修改。` | `Upgrade install: the location cannot be changed.` |
| `scope.all` | `为所有用户安装` | `Install for all users` |
| `scope.current` | `仅为当前用户安装` | `Install for me only` |
| `err.elevate` | `需要管理员权限才能为所有用户安装。` | `Administrator privileges are required to install for all users.` |
| `err.pathlocked` | `无法安装到原安装位置` | `Cannot install to the previous location` |
| `err.legacy` | `旧版本已被移除，但新版本未能安装成功。请重新运行安装程序。` | `The old version has been removed, but the new version could not be installed. Please run the installer again.` |

`stage.legacy` 出现在进度页，格式由现有 `progress.format` 拼装（`正在清理旧版本(n%)`）。
