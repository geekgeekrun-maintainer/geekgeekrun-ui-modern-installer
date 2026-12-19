; Contract 3.5.0: OpenUrl accepts http(s), records via DUI_OPEN_URL_FILE, and rejects other schemes.
!include "common.nsh"
SilentInstall silent

Section
  DuiInstaller::OpenUrl "https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey&body=%0A%0A%0A-----%0A%E7%89%88%E6%9C%AC%E5%8F%B7%EF%BC%9A0.17.5%2842%29%0A%E6%8F%90%E4%BA%A4%3A50c291%0A%E6%93%8D%E4%BD%9C%E7%B3%BB%E7%BB%9F%E4%BF%A1%E6%81%AF%3A+%60Windows_NT%60+%2F+%6010.0.28000%60+%2F+%60x64%60"
  Pop $0
  ${WriteResult} result $0
  DuiInstaller::OpenUrl "file:///C:/Windows/win.ini"
  Pop $0
  ${WriteResult} invalid $0
SectionEnd
