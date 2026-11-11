# Contract test (T013): starts a long-running child, records its PID, then sleeps itself.
# A timeout must end both (Job object), so the child PID must be gone afterwards.
param([Parameter(Mandatory)] [string] $PidFile)
$child = Start-Process -FilePath "$env:SystemRoot\System32\PING.EXE" -ArgumentList '-n', '120', '127.0.0.1' -WindowStyle Hidden -PassThru
Set-Content -LiteralPath $PidFile -Value $child.Id -Encoding ascii
Start-Sleep -Seconds 120
