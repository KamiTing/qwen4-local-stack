param(
    [switch]$PrintMode,
    [Parameter(ValueFromRemainingArguments=$true)][string[]]$ExtraArgs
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

$workspaceDir = if ($env:WORKSPACE_DIR) { $env:WORKSPACE_DIR } else { $repoRoot }
if (-not [System.IO.Path]::IsPathRooted($workspaceDir)) {
    $workspaceDir = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $workspaceDir))
}
$env:WORKSPACE_DIR = $workspaceDir
$env:PI_DOCKER_MODEL = 'qwen4-mtp:192k'
$provider = 'llamacpp'

$dockerCmd = Get-Command docker -ErrorAction SilentlyContinue
if (-not $dockerCmd) {
    $fallback = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\resources\bin\docker.exe'
    if (Test-Path $fallback) {
        $env:PATH = "$(Split-Path $fallback);$env:PATH"
        $dockerCmd = Get-Command docker -ErrorAction SilentlyContinue
    }
}
if (-not $dockerCmd) { throw 'Docker CLI not found in PATH. Install Docker Desktop or add docker to PATH.' }

$dockerReady = $false
try {
    & docker info --format '{{.ServerVersion}}' 2>$null | Out-Null
    $dockerReady = ($LASTEXITCODE -eq 0)
} catch { }
if (-not $dockerReady) { throw 'Docker daemon is not running. Start Docker Desktop first.' }

# Start 192K backend (Basalt NVFP4 for Blackwell, or llama.cpp MTP fallback)
$backend = if ($env:QWEN4_BACKEND) { $env:QWEN4_BACKEND.ToLower() } else { 'basalt' }
if ($backend -eq 'basalt') {
    & (Join-Path $repoRoot 'scripts\Start-Basalt-192K.ps1')
} else {
    & (Join-Path $repoRoot 'scripts\Start-Llama-192K.ps1')
}
if ($LASTEXITCODE -ne 0) { throw 'Qwen4 MTP 192K server startup failed.' }

# Optional: start local image bridge if enabled
if ($env:ENABLE_IMAGE_BRIDGE -eq '1') {
    $imgPort = if ($env:IMAGE_BRIDGE_PORT) { $env:IMAGE_BRIDGE_PORT } else { '11445' }
    $imgReady = $false
    try {
        if ((Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$imgPort/health" -TimeoutSec 2).StatusCode -eq 200) {
            $imgReady = $true
        }
    } catch { }
    $imgScript = Join-Path $repoRoot 'scripts\image\image_bridge.py'
    if (-not $imgReady -and (Test-Path $imgScript)) {
        $logDir = Join-Path $repoRoot 'logs'
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        $imgProc = Start-Process -FilePath 'python' -ArgumentList $imgScript -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput (Join-Path $logDir 'image-bridge.out.log') `
            -RedirectStandardError (Join-Path $logDir 'image-bridge.err.log')
        Set-Content -Path (Join-Path $logDir 'image-bridge.pid') -Value $imgProc.Id -Encoding ascii
    }
}

$compose = Join-Path $PSScriptRoot 'compose.yaml'
& docker compose -f $compose up -d --wait gateway
if ($LASTEXITCODE -ne 0) { throw 'Model gateway startup failed.' }

Write-Host "Pi Docker: $workspaceDir = /workspace; $($env:PI_DOCKER_MODEL); thinking high."
$runArgs = @('compose', '-f', $compose, 'run', '--rm', '--no-deps')
if ($PrintMode) { $runArgs += '-T' }
$runArgs += @('-e', "PI_DOCKER_PROVIDER=$provider", '-e', "PI_DOCKER_MODEL=$($env:PI_DOCKER_MODEL)", 'pi')
if ($PrintMode) { $runArgs += '-p' }
& docker @runArgs @ExtraArgs
exit $LASTEXITCODE
