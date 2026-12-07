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

$llamaSrv   = Resolve-RepoPath $env:LLAMA_SERVER_BIN './third_party/llama.cpp/build/bin/llama-server.exe'
$modelGguf  = Resolve-RepoPath $env:QWEN4_MODEL_GGUF './models/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf'
$mmprojGguf = Resolve-RepoPath $env:QWEN4_MMPROJ_GGUF './models/mmproj-Qwen4-35B-A3B-Uncensored-BF16.gguf'
$draftGguf  = Resolve-RepoPath $env:QWEN4_MTP_DRAFT_GGUF './models/Qwen4-35B-A3B-Uncensored-MTP-Q4_K_M.gguf'

$port       = if ($env:LLAMA_PORT) { $env:LLAMA_PORT } else { '11441' }
$ctxSize    = if ($env:QWEN4_CTX_SIZE) { $env:QWEN4_CTX_SIZE } else { '131072' }
$ngl        = if ($env:QWEN4_N_GPU_LAYERS) { $env:QWEN4_N_GPU_LAYERS } else { '99' }
$ngld       = if ($env:QWEN4_N_GPU_LAYERS_DRAFT) { $env:QWEN4_N_GPU_LAYERS_DRAFT } else { '99' }
$nCpuMoe    = if ($env:QWEN4_N_CPU_MOE) { $env:QWEN4_N_CPU_MOE } else { '32' }
$loopK      = if ($env:QWEN4_LOOP_K) { $env:QWEN4_LOOP_K } else { '1' }
$kvType     = if ($env:QWEN4_KV_CACHE_TYPE) { $env:QWEN4_KV_CACHE_TYPE } else { 'q8_0' }

$logDir     = Join-Path $repoRoot 'logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$pidFile    = Join-Path $logDir 'llama-128k.pid'
$outLog     = Join-Path $logDir 'llama-128k.out.log'
$errLog     = Join-Path $logDir 'llama-128k.err.log'

function Stop-Llama128K {
    if (Test-Path $pidFile) {
        $pidVal = (Get-Content $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($pidVal -match '^\d+$') {
            $proc = Get-Process -Id ([int]$pidVal) -ErrorAction SilentlyContinue
            if ($proc -and $proc.ProcessName -eq 'llama-server') {
                Stop-Process -Id $proc.Id -Force
                Start-Sleep -Milliseconds 500
            }
        }
        Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
    }
    Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like "*--port $port*" -or $_.CommandLine -like '*qwen4-mtp:128k*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    for ($w = 0; $w -lt 30; $w++) {
        if (-not (Get-Process llama-server -ErrorAction SilentlyContinue)) { break }
        Start-Sleep -Milliseconds 400
    }
}

if ($Stop) {
    Stop-Llama128K
    Write-Host "Stopped llama-server 128K (port $port)."
    exit 0
}

$alreadyHealthy = $false
try {
    $r = Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/health" -TimeoutSec 2
    if ($r.StatusCode -eq 200) { $alreadyHealthy = $true }
} catch {}

if (-not $alreadyHealthy) {
    if (-not (Test-Path $llamaSrv)) { throw "llama-server not found at: $llamaSrv (build it with scripts\build-llama-cpp.cmd)" }
    if (-not (Test-Path $modelGguf)) { throw "Main model GGUF not found at: $modelGguf (download with scripts\model\download_qwen4.py)" }
    if (-not (Test-Path $draftGguf)) { throw "MTP draft GGUF not found at: $draftGguf (build with scripts\mtp\fetch_mtp.py & build_mtp_gguf.py)" }

    Stop-Llama128K
    $env:QWEN4_LOOP_K = $loopK

    $argsList = @(
        '-m', $modelGguf,
        '-md', $draftGguf,
        '--spec-type', 'draft-mtp',
        '--spec-draft-n-max', '1',
        '-ngl', $ngl,
        '-ngld', $ngld,
        '--n-cpu-moe', $nCpuMoe,
        '-c', $ctxSize,
        '-ctk', $kvType,
        '-ctv', $kvType,
        '-fa', 'on',
        '--host', '127.0.0.1',
        '--port', $port,
        '-np', '1',
        '--alias', 'qwen4-mtp:128k',
        '--jinja'
    )
    if (Test-Path $mmprojGguf) {
        $argsList = @('--mmproj', $mmprojGguf, '--no-mmproj-offload') + $argsList
    } else {
        Write-Warning "mmproj not found at $mmprojGguf; starting in text-only mode."
    }

    $p = Start-Process -FilePath $llamaSrv -ArgumentList $argsList -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    Set-Content -Path $pidFile -Value $p.Id -Encoding ascii

    $ready = $false
    for ($i = 0; $i -lt 180; $i++) {
        Start-Sleep -Milliseconds 500
        if ($p.HasExited) { throw "llama-server exited early (code $($p.ExitCode)). Check $errLog" }
        try {
            $r = Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/health" -TimeoutSec 2
            if ($r.StatusCode -eq 200) { $ready = $true; break }
        } catch {}
    }
    if (-not $ready) { throw "llama-server startup timed out. Check $errLog" }
}

$models = Invoke-RestMethod "http://127.0.0.1:$port/v1/models" -TimeoutSec 5
if (-not ($models.data | Where-Object id -eq 'qwen4-mtp:128k')) {
    throw "Expected qwen4-mtp:128k on port $port but it is unavailable."
}
Write-Host "Qwen4 MTP 128K ready on http://127.0.0.1:$port (ctx=$ctxSize, loop_k=$loopK)."
