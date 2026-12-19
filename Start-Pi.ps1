param([switch]$Recommended,[switch]$Verify,[switch]$CheckModel,[switch]$Smoke,[switch]$CheckBridge,[switch]$Console,
    [Parameter(ValueFromRemainingArguments=$true)][string[]]$ExtraArgs)
. "$PSScriptRoot\core\agent\config.ps1"
if ($Verify) {Invoke-StackLinux verify; return}
if ($Smoke) {Invoke-StackLinux smoke; return}
if ($CheckBridge) {Invoke-StackLinux bridge; return}
if (!$Console -and !$CheckModel -and !$ExtraArgs -and 'rio' -in $features){
    $rio=Get-Command rio.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    $exe=if($rio){$rio.Source}else{"$env:ProgramFiles\Rio\rio.exe"}
    if(Test-Path -LiteralPath $exe){
        $modeArgs=@()
        if ($Recommended){$modeArgs+='-Recommended'}
        & $exe --title 'Pi Lite' -w $root -e powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$root\Start-Pi.ps1" -Console @modeArgs
        return
    }
    Write-Warning 'Rio not found. Using current terminal.'
}
$port=[int]$settings.LLAMA_PORT
$managed=if($backend -eq 'basalt'){"$root\scripts\Start-Basalt-128K.ps1"}elseif($backend -eq 'llamacpp'){"$root\scripts\Start-Llama-128K.ps1"}
$borrowed=[bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
if ($Recommended -and $borrowed) {
    . "$root\scripts\managed-process.ps1"
    Assert-StackProcess -Record "$root\logs\basalt-128k.pid" -Expected (Join-Path (Get-LocalPath $settings.BASALT_DIR) 'bin\basalt.exe') -Port $port | Out-Null
}
if ($managed -and !$CheckModel) {
    if ($Recommended) { & $managed -Recommended } else { & $managed }
}
$api="http://127.0.0.1:$port"
if ($Recommended -and $CheckModel) {
    $health=Invoke-RestMethod "$api/health" -TimeoutSec 10 -MaximumRedirection 0
    if ($health.service -ne 'basalt' -or !$health.loaded -or $health.loading -or $health.max_context -ne [int]$settings.QWEN4_CTX_SIZE) {
        throw 'Basalt has not loaded the requested context. Inspect logs/basalt-128k.err.log.'
    }
}
$models=Invoke-RestMethod "$api/v1/models" -TimeoutSec 15 -MaximumRedirection 0
if ('qwen4-mtp:128k' -notin $models.data.id) {throw 'Expected model alias qwen4-mtp:128k'}
$tok=Invoke-RestMethod "$api/tokenize" -Method Post -ContentType application/json -Body '{"content":"test","parse_special":false}' -TimeoutSec 20 -MaximumRedirection 0
if ($tok.tokens -isnot [array]) {throw 'Model must support /tokenize for checkpoint compaction'}
if ($CheckModel){Write-Host 'MODEL_OK (name and tokenizer)'; return}
$script:ImageChild=$null
try {
if ('image' -in $features) { . "$root\addons\image\Start-Bridge.ps1" }
Invoke-StackLinux chat $ExtraArgs
} finally {
    if ($script:ImageChild -and !$script:ImageChild.HasExited) {
        try {
            $h=Invoke-RestMethod "http://127.0.0.1:$($settings.IMAGE_BRIDGE_PORT)/health" -TimeoutSec 2
            if (!$h.busy -and $h.stack -eq $env:IMAGE_INSTANCE) { $script:ImageChild.Kill() }
        } catch {Write-Warning 'Image service status unknown. Check logs.'}
    }
}
if($StackExit -eq 42 -and $managed -and !$borrowed) {
    if ($Recommended) { & $managed -Recommended -Stop } else { & $managed -Stop }
}
