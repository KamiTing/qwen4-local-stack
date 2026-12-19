param([switch]$Plan)
$ErrorActionPreference='Stop'
$file=Join-Path $PSScriptRoot '.env'
if (!(Test-Path -LiteralPath $file)) {
    if($Plan){throw 'Copy .env.example to .env first. -Plan never writes files.'}
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '.env.example') -Destination $file
}
. "$PSScriptRoot\core\agent\config.ps1"
Write-Host "Target: $ws  WSL: $distro  Backend: $backend  Profile: $($settings.PROFILE)"
Write-Host "Optional features: $($features -join ', ')"
if ($Plan) {return}
if (!(Test-Path -LiteralPath $ws)) { New-Item -ItemType Directory -Path $ws | Out-Null }
if ((Get-Item -Force -LiteralPath $ws).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirected workspace refused.'}
$marker=Join-Path $ws '.qwen-stack'
if (!(Test-Path -LiteralPath $marker -PathType Leaf)){
    if (Get-ChildItem -LiteralPath $ws -Force | Select-Object -First 1) {throw 'Choose an empty workspace. Existing files were not changed.'}
    [IO.File]::WriteAllText($marker,'qwen4-local-stack')
}
Invoke-StackLinux install
Invoke-StackLinux verify
Write-Host 'Installation checked. No model was started.'
