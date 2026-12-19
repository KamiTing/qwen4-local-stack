param(
    [switch]$Recommended,
    [switch]$PrintConfig,
    [switch]$Stop
)
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ($Recommended) { . "$repoRoot\core\agent\config.ps1" }
$envFile = Join-Path $repoRoot '.env'
if (!$Recommended -and (Test-Path $envFile)) {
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
if ($PrintConfig) { $cfgObj | ConvertTo-Json -Depth 5; return }

$logDir  = Join-Path $repoRoot 'logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$pidFile = Join-Path $logDir 'basalt-128k.pid'
$cfgFile = Join-Path $logDir 'basalt-128k.runtime.json'
$outLog  = Join-Path $logDir 'basalt-128k.out.log'
$errLog  = Join-Path $logDir 'basalt-128k.err.log'

. "$repoRoot\scripts\managed-process.ps1"
if ($Stop) {
    Stop-StackProcess -Record $pidFile -Expected $basaltBin -Port $port
    return
}

if ($Recommended -and (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)) {
    Assert-StackProcess -Record $pidFile -Expected $basaltBin -Port $port | Out-Null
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

    Assert-PortAvailable -Port $port
    Start-Sleep -Seconds 1

    [System.IO.File]::WriteAllText($cfgFile, ($cfgObj | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

    $env:PATH = "$basaltPy;$env:PATH"
    if ($langfixBin) {
        if (-not (Test-Path $langfixBin)) { throw "BASALT_LANGFIX file not found at $langfixBin." }
        $env:BASALT_LANGFIX = $langfixBin
    }
    $p = Start-Process -FilePath $basaltBin -WorkingDirectory $basaltDir -ArgumentList @(
        'serve', '--python', ('"'+(Join-Path $basaltPy 'python.exe')+'"'), '--config', ('"'+$cfgFile+'"')
    ) -PassThru -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    Save-StackProcess -Process $p -Record $pidFile -Port $port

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

if ($Recommended) {
    # Registration and tokenization can succeed even after a failed weight allocation.
    $loaded=$false
    $failure=$null
    for ($i=0;$i -lt 180;$i++) {
        if (!$alreadyHealthy -and $p.HasExited) { break }
        $health=$null
        try {
            $health=Invoke-RestMethod "http://127.0.0.1:$port/health" -TimeoutSec 3 -MaximumRedirection 0
        } catch {}
        if ($health.service -eq 'basalt' -and $health.loaded -and !$health.loading) {
            if ($health.max_context -ne $ctxSize) {throw 'Stop this backend before changing its context size.'}
            $loaded=$true
            break
        }
        $failure=Get-Content -LiteralPath $errLog -Tail 25 -ErrorAction SilentlyContinue |
            Where-Object {$_ -match '^\[server\] error: --resident-budget-gib'} | Select-Object -Last 1
        if ($failure) {break}
        Start-Sleep -Seconds 1
    }
    if (!$loaded) {
        if ($failure -and !$alreadyHealthy -and !$p.HasExited) {
            Stop-StackProcess -Record $pidFile -Expected $basaltBin -Port $port
        }
        throw "Model not loaded. $failure See $errLog. Check available RAM and BASALT_RESIDENT_BUDGET_GIB."
    }
}

$models = Invoke-RestMethod "http://127.0.0.1:$port/v1/models" -TimeoutSec 5
if (-not ($models.data | Where-Object id -eq 'qwen4-mtp:128k')) {
    throw 'Expected qwen4-mtp:128k model unavailable.'
}
$lfTag = if ($langfixBin) { ', langfix=on' } else { '' }
Write-Host "Basalt 128K ($drafter$lfTag) ready on http://127.0.0.1:$port (alias: qwen4-mtp:128k)"
