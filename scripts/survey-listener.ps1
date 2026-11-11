<#
.SYNOPSIS
  Minimal listener for the uninstall survey (specs/002-modern-uninstaller-ui, FR-026): accepts connections on
  127.0.0.1:<Port>, prints each request (headers + body) and optionally appends the raw request to -OutFile.
  Replies 204 so the client sees a normal response. Needs no elevation (loopback, plain TCP).
.EXAMPLE
  ./scripts/survey-listener.ps1                      # run until Ctrl+C
  ./scripts/survey-listener.ps1 -Once -OutFile r.txt # exit after the first request (used by the smoke test)
#>
param(
    [int] $Port = 80,
    [string] $OutFile,
    [switch] $Once,
    [int] $TimeoutSec = 120
)
$ErrorActionPreference = 'Stop'
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()
Write-Host "survey listener on 127.0.0.1:$Port"
$deadline = (Get-Date).AddSeconds($TimeoutSec)
try {
    while ((Get-Date) -lt $deadline) {
        if (-not $listener.Pending()) { Start-Sleep -Milliseconds 50; continue }
        $client = $listener.AcceptTcpClient()
        $stream = $client.GetStream()
        $stream.ReadTimeout = 2000
        $buffer = [byte[]]::new(65536)
        $received = New-Object System.IO.MemoryStream
        $headerEnd = -1; $contentLength = 0
        try {
            while ($true) {
                $n = $stream.Read($buffer, 0, $buffer.Length)
                if ($n -le 0) { break }
                $received.Write($buffer, 0, $n)
                $text = [Text.Encoding]::ASCII.GetString($received.ToArray())
                if ($headerEnd -lt 0) {
                    $headerEnd = $text.IndexOf("`r`n`r`n")
                    if ($headerEnd -ge 0 -and $text -match '(?im)^Content-Length:\s*(\d+)') { $contentLength = [int]$Matches[1] }
                }
                if ($headerEnd -ge 0 -and $received.Length -ge $headerEnd + 4 + $contentLength) { break }
            }
        } catch { }
        $reply = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 204 No Content`r`nConnection: close`r`n`r`n")
        try { $stream.Write($reply, 0, $reply.Length) } catch { }
        $client.Close()
        $raw = [Text.Encoding]::UTF8.GetString($received.ToArray())
        Write-Host $raw
        if ($OutFile) { [IO.File]::AppendAllText($OutFile, $raw + "`n=====`n", [Text.UTF8Encoding]::new($false)) }
        if ($Once) { break }
    }
} finally { $listener.Stop() }
