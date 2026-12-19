; Contract 3.7.0: analytics exports, whitelist validation and recorded request payload.
!include "common.nsh"
SilentInstall silent

Section
  DuiInstaller::InitAnalytics "test-measurement-id" "test-api-secret" "0.17.5" "50c291029ac809820f45cf4e9d78622bfd1e6488" "0.17.6" "abcdef0123456789abcdef0123456789abcdef01" "fresh" "1"
  Pop $0
  ${WriteResult} init $0
  DuiInstaller::SetAnalyticsMode "native"
  DuiInstaller::TrackEvent "installer_started" "install_scope=current"
  Pop $0
  ${WriteResult} started $0
  DuiInstaller::TrackEvent "installer_install_failed" "install_scope=current;clean_install=0;failure_reason=preflight_os+preflight_cpu"
  Pop $0
  ${WriteResult} failed $0
  DuiInstaller::TrackEvent "installer_install_failed" "install_dir=C:\\secret"
  Pop $0
  ${WriteResult} badkey $0
  DuiInstaller::TrackEvent "not_an_event" "install_scope=current"
  Pop $0
  ${WriteResult} badevent $0
  DuiInstaller::TrackEvent "installer_finish_clicked" "finish_action=launch;open_website=0;install_scope=all"
  Pop $0
  ${WriteResult} finish $0
  DuiInstaller::FlushAnalytics 1000
SectionEnd
