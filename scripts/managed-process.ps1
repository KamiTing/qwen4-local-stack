function Assert-PortAvailable([int]$Port) {
    if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
        throw "Port $Port is occupied. No service was stopped."
    }
}
function Save-StackProcess($Process,[string]$Record,[int]$Port) {
    @{id=$Process.Id; started=$Process.StartTime.ToUniversalTime().Ticks.ToString(); port=$Port} |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $Record -Encoding ASCII
}
function Assert-StackProcess([string]$Record,[string]$Expected,[int]$Port) {
    if (!(Test-Path -LiteralPath $Record -PathType Leaf)) {throw 'Unmanaged backend. Left running.'}
    $saved=Get-Content -Raw -LiteralPath $Record | ConvertFrom-Json
    $p=Get-Process -Id ([int]$saved.id) -ErrorAction SilentlyContinue
    if (!$p -or $saved.port -ne $Port -or $p.Path -ne $Expected -or
        $p.StartTime.ToUniversalTime().Ticks.ToString() -ne $saved.started) {throw 'Backend identity mismatch. Nothing stopped.'}
    $listener=Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($listener) {
        $owner=$listener.OwningProcess
        for ($i=0;$i -lt 6 -and $owner -ne $p.Id;$i++){
            $owner=(Get-CimInstance Win32_Process -Filter "ProcessId=$owner").ParentProcessId
            if (!$owner){break}
        }
        if ($owner -ne $p.Id) {throw 'Listener is not owned by this stack.'}
    }
    return $p
}
function Stop-StackProcess([string]$Record,[string]$Expected,[int]$Port) {
    $p=Assert-StackProcess -Record $Record -Expected $Expected -Port $Port
    if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
        if ($p.ProcessName -eq 'basalt') {
            $status=Invoke-RestMethod "http://127.0.0.1:$Port/status" -TimeoutSec 4
            if ($status.busy -or $status.queued) {throw 'Backend is busy. Left running.'}
        }
    }
    if ($p.HasExited) {throw 'Process exited during check.'}
    & "$env:WINDIR\System32\taskkill.exe" /PID $p.Id /T /F
    if ($LASTEXITCODE) {throw 'Stop failed'}
    Remove-Item -LiteralPath $Record
}
