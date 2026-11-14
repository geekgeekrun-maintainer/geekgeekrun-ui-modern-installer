# `.onInit` 提前退出点复查（T047）

问题：在「提权被拒(4)」「锁定路径不可用(5)」「系统要求不满足(3)」三种提前退出之后，旧版本的
文件、注册项与快捷方式是否都原封不动？

## 执行顺序

```
.onInit
  /LANG= 覆盖
  DuiScopeInit            ← 解析范围 → 探测旧版本 → (可能)提权 → 应用范围 → 锁定路径校验
  DuiPreflight            ← 仅静默模式；UI 模式推迟到 .onGUIInit 开头
  flag 路径 / 钩子初始化
.onGUIInit
  DuiPreflight            ← UI 模式在这里，早于插件加载与首页
  DuiInstaller::Init      ← 皮肤加载失败则 Abort
  注册 validate / agreement 回调
```

旧版本的清理只在 `Section` 里发生（`stage.legacy` → `DuiLegacyCleanup`），三处退出都远在它之前。

## 逐个退出点

| 退出码 | 触发位置 | 之前做过什么 | 旧版本 |
|---|---|---|---|
| **4** 提权被拒 | `DuiScopeInit` 的提权分支，`DuiScopeElevate` 内部 `SetErrorLevel 4; Quit` | 只读了注册表（`DuiLegacyDetect`）与环境变量 | 未触碰。提权发生在锁定路径校验**之前**，连探测都没做 |
| **5** 锁定路径不可用 | `DuiScopeInit` 末尾，`DuiValidateLockedPath` 返回非 `ok` | 读注册表、读磁盘剩余空间、写/删一个探测文件 | 未触碰（见下） |
| **3** 系统要求不满足 | 静默：`.onInit` 的 `DuiPreflight`；UI：`.onGUIInit` 开头 | 同上，`DuiPreflight` 只读 | 未触碰 |

`DuiPreflight`（`installer/include/Preflight.nsh`）不含任何 `WriteReg` / `CreateDirectory` /
`FileOpen` / `Delete`，是纯读取与判断。

## 退出码 5 的探测行为

`DuiValidateLockedPath` 需要判断锁定路径可写，做法是：

1. 目录已存在 → 在**父目录**写 `.dui-write-probe`，删掉；
2. 目录不存在 → 创建它，在内部写探测文件，删掉。

第 2 种情况原先会把新建的空目录留在磁盘上——虽不碰旧版本（旧目录本就不存在），但与 FR-011
「检测只读」的说法不符。现在记录「目录是本函数建的」，退出前 `RMDir` 掉，空目录不会残留。

## 结论

三个退出点都发生在清理之前，旧版本保持不变。退出码 5 的路径现在也不再留下空目录。
`LegacyUpgrade`（11 通过）与 `InstallScope`（8 通过）在本轮修改后仍然全绿。
