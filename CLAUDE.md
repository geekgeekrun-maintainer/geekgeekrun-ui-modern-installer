<!-- SPECKIT START -->
For additional context about technologies to be used, project structure,
shell commands, and other important information, read the current plan:
specs/020-build-path-portability/plan.md (builds on specs/019-install-preclean-locked-files/plan.md, specs/018-tombstone-locked-files/plan.md, specs/017-clear-pending-reboot-deletes/plan.md, specs/016-lock-diagnostics/plan.md, specs/015-reboot-safe-uninstall/plan.md, specs/014-agreement-buttons-and-decline/plan.md, specs/013-agreement-follows-first-run-flag/plan.md, specs/012-uninstall-clean-and-hidden-console/plan.md, specs/011-finish-close-exits/plan.md, specs/010-agreement-external-links/plan.md, specs/009-agreement-skip-when-installed/plan.md, specs/008-product-agreement-page/plan.md, specs/007-running-app-check/plan.md, specs/006-legacy-upgrade-cleanup/plan.md, specs/005-preflight-checks/plan.md, specs/004-agreement-dialog/plan.md, specs/003-lifecycle-hooks/plan.md, specs/002-modern-uninstaller-ui/plan.md and specs/001-modern-installer-ui/plan.md)
<!-- SPECKIT END -->

## 工程约定（改代码前先看）

细节与来龙去脉见 [docs/engineering-rules.md](docs/engineering-rules.md)，摘要：

- **启动进程一律 CreateProcess，不要走 Shell。** 测试用 `Start-ProcessDirect`，安装器用
  `Exec` / `kernel32::CreateProcessW`；不要用 `Start-Process`、`ExecShell`、`ShellExecuteEx`。
  shell 会把调用交给附着管理器，带网络来源标记的文件会弹出无人应答的模态框，表现是挂起。
- **签名只用于自动化测试。** `build.ps1 -Sign` 仅测试用；生产打包不加，也不复用自签证书。
- **测试只跑受影响的用例，且必须串行。** 从 diff 推改动落在哪条流程，按用例挑范围，不要"改动在哪个
  文件就跑整个套件"；全套只用于产交付记录。套件按权限分三组（公共 / `Elevation` / `NonElevated`），
  直接跑整个文件不会过滤标签——提权下 WebView2 那几条失败不是回归。各套件共用 HKCU 卸载项与 `%TEMP%` 路径。
