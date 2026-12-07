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

# Start 192K backend (Basalt NVFP4 for Blackwell, or llama.cpp MTP fallback)
$backend = if ($env:QWEN4_BACKEND) { $env:QWEN4_BACKEND.ToLower() } else { 'basalt' }
if ($backend -eq 'basalt') {
    & (Join-Path $repoRoot 'scripts\Start-Basalt-192K.ps1')
} else {
    & (Join-Path $repoRoot 'scripts\Start-Llama-192K.ps1')
}

function To-WslPath([string]$winPath) {
    $full = (Resolve-Path $winPath).Path
    return "/mnt/$($full.Substring(0,1).ToLower())$($full.Substring(2).Replace('\','/'))"
}

$wslWs = To-WslPath $workspaceDir
$wslScript = To-WslPath (Join-Path $PSScriptRoot 'run-pi-bwrap.sh')
$winPipe = (Resolve-Path (Join-Path $PSScriptRoot 'win-tcp-pipe.cjs')).Path

if ($Verify) {
    wsl -d Ubuntu -- env "PI_WORKSPACE_WSL=$wslWs" "WIN_PIPE_SCRIPT=$winPipe" bash $wslScript --verify
} else {
    wsl -d Ubuntu -- env "PI_WORKSPACE_WSL=$wslWs" "WIN_PIPE_SCRIPT=$winPipe" bash $wslScript @ExtraArgs
}
