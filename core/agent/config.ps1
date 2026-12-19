$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$file=if ($Recommended){Join-Path $root 'config\recommended.local.env'}else{Join-Path $root '.env'}
if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw 'Run install.ps1 first.' }
$settings=@{}
foreach($line in Get-Content -Encoding UTF8 -LiteralPath $file){
    if ($line -match '^\s*(#|$)') {continue}
    if ($line -notmatch '^\s*([A-Z][A-Z0-9_]*)\s*=(.*)$') { throw 'Malformed line in .env' }
    $k=$Matches[1]; $v=$Matches[2].Trim().Trim('"').Trim("'")
    if ($settings.ContainsKey($k)) {throw "Duplicate .env key: $k"}
    $settings[$k]=$v
    if ($k -match '^(BASALT_|QWEN4_|LLAMA_|IMAGE_|SD_CLI_BIN$|COMFYUI_DIR$)') {
        [Environment]::SetEnvironmentVariable($k,$v,'Process')
    }
}
function Get-LocalPath([string]$Value) {
    if (!$Value) { throw 'Missing local path' }
    if (![IO.Path]::IsPathRooted($Value)) {$Value=Join-Path $root $Value}
    return [IO.Path]::GetFullPath($Value).TrimEnd('\')
}
function Convert-StackPath([string]$Value) {
    $full=Get-LocalPath $Value
    if ($full -notmatch '^[a-zA-Z]:\\') {throw 'Use a local Windows drive with WSL automount.'}
    return '/mnt/'+$full.Substring(0,1).ToLowerInvariant()+$full.Substring(2).Replace('\','/')
}
$ws=Get-LocalPath $settings.WORKSPACE_DIR
if ($ws.Length -lt 4 -or ($ws+'\').StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or
    ($root+'\').StartsWith($ws+'\',[StringComparison]::OrdinalIgnoreCase) -or $ws -eq $HOME) {
    throw 'Use a dedicated workspace outside the checkout. Do not use your home or an entire drive.'
}
$distro=$settings.WSL_DISTRO
if ($distro -notmatch '^[a-zA-Z0-9_.-]+$') {throw 'Set WSL_DISTRO in .env'}
$backend=$settings.QWEN4_BACKEND
if ($backend -cnotin @('external','basalt','llamacpp')) {throw 'Unknown QWEN4_BACKEND'}
$profiles=Get-Content -LiteralPath (Join-Path $root 'config\profiles.json') -Encoding UTF8 -Raw | ConvertFrom-Json
$enabled=@()
foreach($id in ($settings.PROFILE -split ',')){
    $id=$id.Trim()
    if ($id -cnotin $profiles.PSObject.Properties.Name) {throw "Unknown profile: $id"}
    $enabled+=@($profiles.$id)
}
$chosen=@($settings.PROFILE -split ',' | ForEach-Object {$_.Trim()})
if ($chosen -contains 'lab' -and ($backend -ne 'external' -or $chosen -contains 'daily')) {
    throw 'lab requires external backend and cannot be combined with daily.'
}
$disabled=@($settings.DISABLE_FEATURES -split ',' | ForEach-Object {$_.Trim()})
$features=@(($enabled+@($settings.EXTRA_FEATURES -split ',')) | ForEach-Object {$_.Trim()} | Where-Object {$_ -and $_ -notin $disabled} | Sort-Object -Unique)
foreach ($feature in $features) {
    if ($feature -cnotin @('rio','images','clipboard','web','git-clone','browser','image','static-analysis')) {throw "Unknown feature: $feature"}
}
if($settings.THINKING -cnotin @('off','minimal','low','medium','high','xhigh')){throw 'Invalid THINKING'}
if($settings.QWEN4_CTX_SIZE -notin @('65536','131072')) {throw 'Set QWEN4_CTX_SIZE to 65536 or 131072'}
foreach($port in @($settings.LLAMA_PORT,$settings.IMAGE_BRIDGE_PORT)){
    if ($port -notmatch '^[0-9]+$' -or [int]$port -lt 1024 -or [int]$port -gt 65535){throw 'Expected a port in 1024..65535'}
}
if($settings.LLAMA_PORT -eq $settings.IMAGE_BRIDGE_PORT){throw 'Ports must differ'}
function Invoke-StackLinux([string]$Action, [string[]]$Options=@()) {
    $node=(Get-Command node.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $vars=@("STACK_WORKSPACE=$(Convert-StackPath $ws)","STACK_WINDOWS=$ws","WIN_NODE_WSL=$(Convert-StackPath $node)",
        "WIN_PIPE_SCRIPT=$root\core\agent\win-tcp-pipe.cjs","FEATURES=$($features -join ',')",
        "LLAMA_PORT=$($settings.LLAMA_PORT)","IMAGE_BRIDGE_PORT=$($settings.IMAGE_BRIDGE_PORT)",
        "THINKING=$($settings.THINKING)","QWEN4_CTX_SIZE=$($settings.QWEN4_CTX_SIZE)","USE_EXISTING_RUNTIME=$($settings.USE_EXISTING_RUNTIME)")
    $script=Convert-StackPath "$root\core\sandbox\run.sh"
    wsl.exe -d $distro --exec /usr/bin/env @vars /bin/bash $script $Action @Options
    $script:StackExit=$LASTEXITCODE
    if ($script:StackExit -ne 0 -and !($Action -eq 'chat' -and $script:StackExit -eq 42)) { throw "WSL $Action failed ($script:StackExit)" }
}
