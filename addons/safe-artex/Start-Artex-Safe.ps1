param(
    [switch]$Verify,
    [switch]$RedTeam,
    [switch]$ResetData,
    [switch]$JuiceShop,
    [switch]$Recommended,
    [ValidateSet('off', 'ssrf-proxy')][string]$EgressMode = 'off',
    [int]$UiPort = 8787,
    [int]$BasaltPort = 0,
    [string]$ModelId = 'qwen4-mtp:128k',
    [string]$WslDistro = '',
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs
)
$ErrorActionPreference = 'Stop'

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$envFile = if ($Recommended) {
    Join-Path $repoRoot 'config\recommended.local.env'
} else {
    Join-Path $repoRoot '.env'
}

# Read optional defaults from .env / recommended.local.env without requiring it
$cfg = @{}
if (Test-Path -LiteralPath $envFile -PathType Leaf) {
    foreach ($line in Get-Content -Encoding UTF8 -LiteralPath $envFile) {
        if ($line -match '^\s*(#|$)') { continue }
        if ($line -match '^\s*([A-Z][A-Z0-9_]*)\s*=(.*)$') {
            $cfg[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'")
        }
    }
}

if (-not $WslDistro) {
    $WslDistro = if ($cfg['WSL_DISTRO']) { $cfg['WSL_DISTRO'] } else { 'Ubuntu' }
}
if ($BasaltPort -le 0) {
    $BasaltPort = if ($cfg['LLAMA_PORT']) { [int]$cfg['LLAMA_PORT'] } else { 11441 }
}

function Convert-WinToWslPath([string]$winPath) {
    $full = [IO.Path]::GetFullPath($winPath)
    if ($full -notmatch '^[a-zA-Z]:\\') { throw "Expected local Windows path: $full" }
    return "/mnt/$($full.Substring(0, 1).ToLowerInvariant())$($full.Substring(2).Replace('\', '/'))"
}

# 1. Ensure local OpenAI-compatible LLM backend is reachable on 127.0.0.1:$BasaltPort
$llmReady = $false
try {
    $m = Invoke-RestMethod "http://127.0.0.1:$BasaltPort/v1/models" -TimeoutSec 2
    if ($m.data -and $m.data.Count -gt 0) { $llmReady = $true }
} catch {}

if (-not $llmReady) {
    $basaltStarter = Join-Path $repoRoot 'scripts\Start-Basalt-128K.ps1'
    if ((Test-Path -LiteralPath $envFile -PathType Leaf) -and (Test-Path -LiteralPath $basaltStarter -PathType Leaf)) {
        Write-Host "[safe-artex] Local LLM on 127.0.0.1:$BasaltPort not running; launching Start-Basalt-128K.ps1..." -ForegroundColor Cyan
        $bArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $basaltStarter)
        if ($Recommended) { $bArgs += '-Recommended' }
        & powershell.exe @bArgs
        for ($i = 0; $i -lt 60; $i++) {
            Start-Sleep -Milliseconds 500
            try {
                $m = Invoke-RestMethod "http://127.0.0.1:$BasaltPort/v1/models" -TimeoutSec 2
                if ($m.data -and $m.data.Count -gt 0) { $llmReady = $true; break }
            } catch {}
        }
    }
    if (-not $llmReady) {
        throw "No local OpenAI-compatible LLM found on http://127.0.0.1:$BasaltPort/v1/models. Start Basalt or llama.cpp first."
    }
}

$winNode = (Get-Command node.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$winNodeWsl = Convert-WinToWslPath $winNode
$winPipeScript = Join-Path $repoRoot 'core\agent\win-tcp-pipe.cjs'
if (-not (Test-Path -LiteralPath $winPipeScript -PathType Leaf)) {
    throw "Missing pipe script: $winPipeScript"
}

$runShWsl = Convert-WinToWslPath (Join-Path $PSScriptRoot 'run-artex-bwrap.sh')
$redTeamShWsl = Convert-WinToWslPath (Join-Path $PSScriptRoot 'redteam-escape-test.sh')
$jsFlag = if ($JuiceShop) { '1' } else { '0' }

if ($ResetData) {
    Write-Host '[safe-artex] Resetting isolated ARTEX data directory (~/.local/share/qwen4-local-stack/artex-data)...' -ForegroundColor Yellow
    wsl.exe -d $WslDistro -- bash -lc 'rm -rf "$HOME/.local/share/qwen4-local-stack/artex-data"'
}

$envVars = @(
    "ARTEX_UI_PORT=$UiPort",
    "ARTEX_BASALT_PORT=$BasaltPort",
    "ARTEX_LLM_MODEL=$ModelId",
    "ARTEX_EGRESS_MODE=$EgressMode",
    "ARTEX_ENABLE_JUICESHOP=$jsFlag",
    "WIN_NODE_WSL=$winNodeWsl",
    "WIN_PIPE_SCRIPT=$winPipeScript"
)
foreach ($optKey in @('ARTEX_RUNTIME_DIR', 'ARTEX_DATA_DIR', 'ARTEX_BROWSER_DIR', 'ARTEX_JUICESHOP_DIR', 'ARTEX_NODE_DIR')) {
    $optVal = [Environment]::GetEnvironmentVariable($optKey, 'Process')
    if ($optVal) { $envVars += "$optKey=$optVal" }
}

if ($RedTeam) {
    wsl.exe -d $WslDistro --exec /usr/bin/env @envVars /bin/bash $redTeamShWsl
    exit $LASTEXITCODE
}

if ($Verify) {
    wsl.exe -d $WslDistro --exec /usr/bin/env @envVars /bin/bash $runShWsl --verify
    exit $LASTEXITCODE
}

Write-Host ''
Write-Host '================================================================' -ForegroundColor Green
Write-Host '  Safe-ARTEX Sandbox (WSL2 + bwrap --unshare-all, Zero Docker)' -ForegroundColor Green
Write-Host "  Web UI     : http://127.0.0.1:$UiPort" -ForegroundColor White
Write-Host "  Local LLM  : http://127.0.0.1:$BasaltPort/v1  (model: $ModelId)" -ForegroundColor White
Write-Host "  Egress     : $EgressMode (SSRF-guarded proxy when ssrf-proxy)" -ForegroundColor White
Write-Host '  Isolation  : Zero /mnt/* host drives, RO binary & browser, CapEff=0' -ForegroundColor Yellow
Write-Host '  Press Ctrl+C to stop cleanly.' -ForegroundColor DarkGray
Write-Host '================================================================' -ForegroundColor Green
Write-Host ''

wsl.exe -d $WslDistro --exec /usr/bin/env @envVars /bin/bash $runShWsl @ExtraArgs
