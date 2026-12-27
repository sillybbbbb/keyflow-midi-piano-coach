# Zero-dependency local HTTP server for opening KeyFlow on iPad Safari over Wi-Fi
# Uses System.Net.Sockets.TcpListener (no administrator privileges required on Windows)

param(
    [int]$Port = 8080
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$indexPath = Join-Path $scriptDir 'index.html'

if (-not (Test-Path $indexPath)) {
    Write-Host "未找到 index.html：$indexPath" -ForegroundColor Red
    exit 1
}

$ips = @()
try {
    $ips = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
        Where-Object {
            $_.IPAddress -notlike '127.*' -and
            $_.IPAddress -notlike '169.254.*' -and
            $_.PrefixOrigin -ne 'WellKnown'
        } |
        Select-Object -ExpandProperty IPAddress -Unique
} catch {
    $ips = [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
        Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and $_.IPAddressToString -notlike '127.*' } |
        ForEach-Object { $_.IPAddressToString }
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Any, $Port)
$listener.Start()

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  KeyFlow · 通用 MIDI 钢琴私教教室 (iPad 局域网服务已启动)" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "电脑本机访问：http://127.0.0.1:$Port/" -ForegroundColor White
if ($ips.Count -gt 0) {
    Write-Host "iPad Safari 访问（确保 iPad 和电脑连在同一个 Wi-Fi）：" -ForegroundColor Yellow
    foreach ($ip in $ips) {
        Write-Host "  -> http://$ip`:$Port/" -ForegroundColor Green
    }
} else {
    Write-Host "未能自动检测到局域网 IP，请运行 ipconfig 查看无线局域网 IPv4 地址，在 iPad 访问 http://<IP>:$Port/" -ForegroundColor Yellow
}
Write-Host ""
Write-Host "按 Ctrl+C 即可停止服务。" -ForegroundColor Gray
Write-Host ""

try {
    while ($true) {
        if (-not $listener.Pending()) {
            Start-Sleep -Milliseconds 60
            continue
        }

        $client = $listener.AcceptTcpClient()
        try {
            $client.ReceiveTimeout = 2000
            $stream = $client.GetStream()
            $buffer = New-Object byte[] 4096
            $read = 0
            try { $read = $stream.Read($buffer, 0, $buffer.Length) } catch {}

            if ($read -gt 0) {
                $reqText = [System.Text.Encoding]::ASCII.GetString($buffer, 0, $read)
                $firstLine = ($reqText -split "`r`n")[0]
                $parts = $firstLine -split ' '
                $reqPath = if ($parts.Length -ge 2) { ($parts[1] -split '\?')[0] } else { '/' }

                if ($reqPath -eq '/' -or $reqPath -eq '/index.html') {
                    $body = [System.IO.File]::ReadAllBytes($indexPath)
                    $header = "HTTP/1.1 200 OK`r`n" +
                              "Content-Type: text/html; charset=utf-8`r`n" +
                              "Content-Length: $($body.Length)`r`n" +
                              "Cache-Control: no-cache`r`n" +
                              "Connection: close`r`n`r`n"
                    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($header)
                    $stream.Write($headerBytes, 0, $headerBytes.Length)
                    $stream.Write($body, 0, $body.Length)
                } else {
                    $notFound = [System.Text.Encoding]::UTF8.GetBytes("Not Found")
                    $header = "HTTP/1.1 404 Not Found`r`n" +
                              "Content-Type: text/plain; charset=utf-8`r`n" +
                              "Content-Length: $($notFound.Length)`r`n" +
                              "Connection: close`r`n`r`n"
                    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($header)
                    $stream.Write($headerBytes, 0, $headerBytes.Length)
                    $stream.Write($notFound, 0, $notFound.Length)
                }
                $stream.Flush()
            }
        } catch {
            # Ignore transient client disconnect
        } finally {
            $client.Close()
        }
    }
} finally {
    $listener.Stop()
    Write-Host "服务已停止。" -ForegroundColor Gray
}
