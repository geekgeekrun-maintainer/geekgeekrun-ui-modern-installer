; Contract: HookRunner.dll 1.0.0 (specs/003-lifecycle-hooks/contracts/hookrunner-contract.md).
; Parameters come from environment variables set by Contract.Tests.ps1:
;   HR_CMD HR_CWD HR_TIMEOUT HR_CTX HR_RESULT HR_LOG [HR_MERGE_RUN HR_MERGE_HOOK HR_MERGE_KEEP]
; Results (ASCII) go to ${RESULT}; Unicode values are checked by the test in HR_RESULT / the merge INI itself.
!include "common.nsh"
!addplugindir /x86-unicode "${HR_DIR}"
SilentInstall silent

Section
  HookRunner::GetVersion
  Pop $0
  ${WriteResult} version $0

  ReadEnvStr $0 HR_CMD
  ReadEnvStr $1 HR_CWD
  ReadEnvStr $2 HR_TIMEOUT
  ReadEnvStr $3 HR_CTX
  ReadEnvStr $4 HR_RESULT
  ReadEnvStr $5 HR_LOG
  HookRunner::Run "$0" "$1" "$2" "$3" "$4" "$5"
  Pop $6
  Pop $7
  Pop $8
  ${WriteResult} status $6
  ${WriteResult} exit $7
  ; (WriteResult uses $9 itself.)
  StrLen $R1 $8
  ${WriteResult} stdout_len $R1
  StrCpy $R1 $8 40
  ${WriteResult} stdout_head $R1

  ; The installer's own environment must not have changed.
  ReadEnvStr $R1 DUI_HOOK_CONTEXT
  ${WriteResult} own_env $R1

  ReadEnvStr $0 HR_MERGE_RUN
  ${If} $0 != ""
    ReadEnvStr $1 HR_MERGE_HOOK
    ReadEnvStr $2 HR_MERGE_KEEP
    HookRunner::MergeResult "$4" "$0" "$1" "$2"
    ${WriteResult} merged 1
  ${EndIf}
SectionEnd
