param(
    [switch]$Verify,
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

# Auto-start local image generation bridge in background (windowless) when ENABLE_IMAGE_BRIDGE=1
$llamaPort = if ($env:LLAMA_PORT) { [int]$env:LLAMA_PORT } else { 11441 }
$imgPort = if ($env:IMAGE_BRIDGE_PORT) { [int]$env:IMAGE_BRIDGE_PORT } else { 11445 }
$enableImg = $env:ENABLE_IMAGE_BRIDGE -and ($env:ENABLE_IMAGE_BRIDGE.ToLower() -in @('1', 'true', 'yes'))
$enableImgFlag = if ($enableImg) { '1' } else { '0' }
if ($enableImg) {
    $imgScript = Join-Path $repoRoot 'scripts\image\image_bridge.py'
    $imgReady = $false
    try {
        $h = Invoke-RestMethod "http://127.0.0.1:$imgPort/health" -TimeoutSec 2
        if ($h.ok) { $imgReady = $true }
    } catch {}
    if (-not $imgReady -and (Test-Path $imgScript)) {
        $pyExe = (Get-Command python.exe -ErrorAction SilentlyContinue).Source
        if ($pyExe) {
            $logDir = Join-Path $repoRoot 'logs'
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
            Start-Process -FilePath $pyExe -ArgumentList @($imgScript) -WorkingDirectory $repoRoot -WindowStyle Hidden -RedirectStandardOutput (Join-Path $logDir 'image-bridge.out.log') -RedirectStandardError (Join-Path $logDir 'image-bridge.err.log') | Out-Null
            for ($i = 0; $i -lt 20; $i++) {
                Start-Sleep -Milliseconds 300
                try {
                    $h = Invoke-RestMethod "http://127.0.0.1:$imgPort/health" -TimeoutSec 2
                    if ($h.ok) { $imgReady = $true; break }
                } catch {}
            }
        }
    }
    # If an image generation job is currently holding the GPU, wait for it to finish before starting the LLM
    for ($i = 0; $i -lt 360; $i++) {
        try {
            $h = Invoke-RestMethod "http://127.0.0.1:$imgPort/health" -TimeoutSec 2
            if (-not $h.busy) { break }
            if ($i -eq 0) { Write-Host '[Pi-Lite] Waiting for in-progress image generation to finish and release VRAM...' }
        } catch { break }
        Start-Sleep -Seconds 1
    }
}

# Start 128K backend (Basalt NVFP4 for Blackwell, or llama.cpp MTP fallback)
$backend = if ($env:QWEN4_BACKEND) { $env:QWEN4_BACKEND.ToLower() } else { 'basalt' }
if ($backend -eq 'basalt') {
    & (Join-Path $repoRoot 'scripts\Start-Basalt-128K.ps1')
} else {
    & (Join-Path $repoRoot 'scripts\Start-Llama-128K.ps1')
}

function To-WslPath([string]$winPath) {
    $full = (Resolve-Path $winPath).Path
    return "/mnt/$($full.Substring(0,1).ToLower())$($full.Substring(2).Replace('\','/'))"
}

$winNodeCmd = Get-Command node.exe -ErrorAction SilentlyContinue
if (-not $winNodeCmd) {
    throw 'Windows node.exe not found in PATH. Install Node.js on Windows first (required for the WSL->Windows loopback bridge).'
}
$winNodeWsl = To-WslPath $winNodeCmd.Source
$wslWs = To-WslPath $workspaceDir
$wslScript = To-WslPath (Join-Path $PSScriptRoot 'run-pi-bwrap.sh')
$winPipe = (Resolve-Path (Join-Path $PSScriptRoot 'win-tcp-pipe.cjs')).Path

$wslEnv = @(
    "PI_WORKSPACE_WSL=$wslWs",
    "WIN_PIPE_SCRIPT=$winPipe",
    "WIN_NODE_WSL=$winNodeWsl",
    "LLAMA_PORT=$llamaPort",
    "IMAGE_BRIDGE_PORT=$imgPort",
    "ENABLE_IMAGE_BRIDGE=$enableImgFlag"
)
if ($Verify) {
    wsl -d Ubuntu -- env @wslEnv bash $wslScript --verify
} else {
    wsl -d Ubuntu -- env @wslEnv bash $wslScript @ExtraArgs
}
