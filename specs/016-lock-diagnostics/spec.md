# Feature Specification: 卸载锁诊断日志

**Feature Branch**: `geekgeekrun`

**Created**: 2026-11-16

**Status**: Draft

**Input**: User description: "加上诊断日志"（针对卸载时 `app.asar` 被占用、无法判断是哪个程序的问题）

## Context

015 之后卸载不会再对安装目录安排重启删除，但文件被占用时只会 `DetailPrint`（默认不可见），
用户无法知道是哪个程序持有文件。需要把「哪个路径被锁、PID 与进程映像」写到一个可读日志里。

## Requirements *(mandatory)*

- **FR-001**: 卸载删除文件失败（文件仍存在）时 MUST 调用 Restart Manager，取得持有该文件的进程
  （PID + 进程映像；取不到映像时用 App 名）。
- **FR-002**: 结果 MUST 追加写入 `~/.geekgeekrun/log/uninstall-lock.log`：
  ```
  --- locked: <path>
  holders: <pid>|<image>;<pid>|<image>
  ```
  没有持有者时写 `holders: (none reported)`。
- **FR-003**: 日志写入 MUST NOT 改变卸载结果：文件仍保留、不安排 `/REBOOTOK`、其它文件照常删除。
- **FR-004**: 插件新增只读导出 `WhoLocks <path>`（契约 2.5.0）；不改变已有函数。
- **FR-005**: 测试构建 MUST 支持 `GGR_LOCK_LOG=<file>` 重定向日志，避免测试写真实主目录。
- **FR-006**: 现有卸载/默认路径/待删项检测行为 MUST 不变。

## Success Criteria

- **SC-001**: 锁住一个文件卸载后，日志存在并包含该文件路径与非空 `holders: <pid>|...`。
- **SC-002**: `PendingFileRenameOperations` 仍无该安装目录的待删项。
- **SC-003**: 契约 `GetVersion` 为 2.5.0；现有用例回归通过。
