param(
    [switch]$Stop
)
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$envFile = Join-Path $repoRoot '.env'
if (Test-Path $envFile) {
    foreach ($line in Get-Content $envFile) {
        $trim = $line.Trim()
        if (-not $trim -or $trim.StartsWith('#')) { continue }
        $idx = $trim.IndexOf('=')
        if ($idx -gt 0) {
            $k = $trim.Substring(0, $idx).Trim()
            $v = $trim.Substring($idx + 1).Trim().Trim('"').Trim("'")
            if (-not [Environment]::GetEnvironmentVariable($k, 'Process')) {
                [Environment]::SetEnvironmentVariable($k, $v, 'Process')
            }
        }
    }
}

function Resolve-RepoPath([string]$val, [string]$defaultRel) {
    $p = if ($val) { $val } else { $defaultRel }
    if ([System.IO.Path]::IsPathRooted($p)) { return $p }
    return [System.IO.Path]::GetFullPath((Join-Path $repoRoot $p))
}

$basaltDir = Resolve-RepoPath $env:BASALT_DIR './third_party/basalt'
$basaltBin = Join-Path $basaltDir 'bin\basalt.exe'
$basaltPy  = Resolve-RepoPath $env:BASALT_PY312_SCRIPTS './third_party/basalt/.venv312/Scripts'
$modelPack = Resolve-RepoPath $env:BASALT_MODEL './models/Qwen4-35B-A3B-Uncensored-NVFP4.basalt'
$langfixBin = if ($env:BASALT_LANGFIX) { Resolve-RepoPath $env:BASALT_LANGFIX '' } else { '' }

$port           = if ($env:LLAMA_PORT) { [int]$env:LLAMA_PORT } else { 11441 }
$ctxSize        = if ($env:QWEN4_CTX_SIZE) { [int]$env:QWEN4_CTX_SIZE } else { 131072 }
$drafter        = if ($env:BASALT_DRAFTER) { $env:BASALT_DRAFTER } else { 'mtp' }
$residentBudget = if ($env:BASALT_RESIDENT_BUDGET_GIB) { [int]$env:BASALT_RESIDENT_BUDGET_GIB } else { 9 }
$poolWorkers    = if ($env:BASALT_POOL_WORKERS) { [int]$env:BASALT_POOL_WORKERS } else { 8 }

$logDir  = Join-Path $repoRoot 'logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$pidFile = Join-Path $logDir 'basalt-128k.pid'
$cfgFile = Join-Path $logDir 'basalt-128k.runtime.json'
$outLog  = Join-Path $logDir 'basalt-128k.out.log'
$errLog  = Join-Path $logDir 'basalt-128k.err.log'

function Stop-Basalt128K {
    if (Test-Path $pidFile) {
        $pidVal = (Get-Content $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($pidVal -match '^\d+$') {
            $proc = Get-Process -Id ([int]$pidVal) -ErrorAction SilentlyContinue
            if ($proc -and ($proc.ProcessName -in @('basalt', 'python'))) {
                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 500
            }
        }
        Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
    }
    Get-CimInstance Win32_Process -Filter "Name='basalt.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -eq 'basalt.exe' -or
            ($_.Name -eq 'python.exe' -and $_.CommandLine -like "*$basaltDir*" -and ($_.CommandLine -like '*serve.server*' -or $_.CommandLine -like '*server.py*'))
        } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    for ($w = 0; $w -lt 30; $w++) {
        if (-not (Get-Process basalt -ErrorAction SilentlyContinue)) { break }
        Start-Sleep -Milliseconds 400
    }
}

if ($Stop) {
    Stop-Basalt128K
    Write-Host 'Stopped Basalt 128K.'
    exit 0
}

$alreadyHealthy = $false
try {
    $m = Invoke-RestMethod "http://127.0.0.1:$port/v1/models" -TimeoutSec 2
    if ($m.data | Where-Object id -eq 'qwen4-mtp:128k') { $alreadyHealthy = $true }
} catch {}

if (-not $alreadyHealthy) {
    if (-not (Test-Path $basaltBin)) { throw "basalt.exe not found at $basaltBin. Download basalt-v0.7.1-windows-x64.zip first." }
    if (-not (Test-Path $modelPack)) { throw "Basalt pack not found at $modelPack. Download aurel92/Qwen4-35B-A3B-Uncensored-Basalt first." }
    if (-not (Test-Path (Join-Path $basaltPy 'python.exe'))) { throw "Python 3.12+ venv not found at $basaltPy. See README.md." }

    Stop-Basalt128K
    Start-Sleep -Seconds 1

    $cfgObj = @{
        version = 2
        server  = @{
            host = '127.0.0.1'
            port = $port
        }
        engine  = @{
            kv                       = 'int8'
            'max-context'            = $ctxSize
            'pool-workers'           = $poolWorkers
            'resident-budget-gib'    = $residentBudget
            'ram-reserve-mib'        = 256
            'conversation-cache-mib' = 0
            'checkpoint-pool-mib'    = 256
            drafter                  = $drafter
        }
        models  = @(
            @{
                model            = $modelPack
                alias            = 'qwen4-mtp:128k'
                vision           = 'dynamic'
                'max-running'    = 1
                'fit-max-tokens' = $true
            }
        )
    }
    [System.IO.File]::WriteAllText($cfgFile, ($cfgObj | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

    $env:PATH = "$basaltPy;$env:PATH"
    if ($langfixBin) {
        if (-not (Test-Path $langfixBin)) { throw "BASALT_LANGFIX file not found at $langfixBin." }
        $env:BASALT_LANGFIX = $langfixBin
    }
    $p = Start-Process -FilePath $basaltBin -WorkingDirectory $basaltDir -ArgumentList @(
        'serve', '--config', $cfgFile
    ) -PassThru -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    Set-Content -Path $pidFile -Value $p.Id -Encoding ascii

    $ready = $false
    for ($i = 0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 500
        if ($p.HasExited) { throw "Basalt 128K exited early with code $($p.ExitCode). Check $errLog" }
        try {
            $r = Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/v1/models" -TimeoutSec 2
            if ($r.StatusCode -eq 200) { $ready = $true; break }
        } catch {}
    }
    if (-not $ready) { throw 'Basalt 128K startup timed out.' }
}

$models = Invoke-RestMethod "http://127.0.0.1:$port/v1/models" -TimeoutSec 5
if (-not ($models.data | Where-Object id -eq 'qwen4-mtp:128k')) {
    throw 'Expected qwen4-mtp:128k model unavailable.'
}
$lfTag = if ($langfixBin) { ', langfix=on' } else { '' }
Write-Host "Basalt 128K ($drafter$lfTag) ready on http://127.0.0.1:$port (alias: qwen4-mtp:128k)"
