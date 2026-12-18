; Contract 2.2.0: SetInstallPathLocked / SetScopeSelector / GetInstallScope
; (specs/006-legacy-upgrade-cleanup/contracts/plugin-contract-delta.md).
; Silent run: both setters are no-ops, so the range stays at its default.
!include "common.nsh"
SilentInstall silent

Section
  DuiInstaller::GetInstallScope
  Pop $0
  ${WriteResult} default_scope $0

  ; Must not crash, and must not change the default in silent mode.
  DuiInstaller::SetInstallPathLocked 1 "locked for test"
  DuiInstaller::SetScopeSelector 1 "all"
  DuiInstaller::SetCleanInstallAvailable 1
  DuiInstaller::GetInstallScope
  Pop $0
  ${WriteResult} after_select $0
  DuiInstaller::GetCleanInstall
  Pop $0
  ${WriteResult} clean_install $0
  DuiInstaller::SetBrandName "ABCD"

  DuiInstaller::GetVersion
  Pop $0
  ${WriteResult} version $0
SectionEnd
