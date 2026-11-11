# Contract test (T013): writes a UTF-8 (no BOM) result file with Chinese text; the runner normalises it so
# ReadINIStr reads it correctly. Non-ASCII text is built from code points: Windows PowerShell 5.1 reads a
# BOM-less script in the ANSI code page.
$note = -join ([char[]](0x4E2D, 0x6587, 0x7ED3, 0x679C))     # 中文结果
$out = -join ([char[]](0x8F93, 0x51FA, 0x4E2D, 0x6587))      # 输出中文
$text = "[result]`r`nnote=$note`r`nkeep.license_id=XYZ-123`r`nother=v`r`n"
[IO.File]::WriteAllText($env:DUI_HOOK_RESULT, $text, (New-Object Text.UTF8Encoding $false))
$bytes = [Text.Encoding]::UTF8.GetBytes($out)
$stdout = [Console]::OpenStandardOutput()
$stdout.Write($bytes, 0, $bytes.Length)
$stdout.Flush()
exit 0
