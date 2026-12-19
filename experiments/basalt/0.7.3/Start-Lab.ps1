param(
    [ValidateSet('mtp','dflash2','dmtp')][string]$Mode='mtp',
    [Parameter(Mandatory)][string]$BasaltDir,
    [Parameter(Mandatory)][string]$Model,
    [ValidateSet(65536,131072)][int]$Context=131072,
    [ValidateRange(1024,65535)][int]$Port=11443,
    [switch]$Plan
)
$ErrorActionPreference='Stop'
$dir=(Resolve-Path -LiteralPath $BasaltDir).Path
$exe=Join-Path $dir 'bin\basalt.exe'
$py=Join-Path $dir '.venv312\Scripts'
if(!(Test-Path -LiteralPath $exe -PathType Leaf) -or !(Test-Path -LiteralPath "$py\python.exe" -PathType Leaf)){throw 'Check Basalt 0.7.3 and .venv312'}
$cfg=Get-Content -Raw -LiteralPath "$PSScriptRoot\lab.json"|ConvertFrom-Json
$cfg.server.port=$Port
$cfg.engine.drafter=$Mode
$cfg.engine.'max-context'=$Context
$cfg.models[0].model=(Resolve-Path -LiteralPath $Model).Path
$json=$cfg | ConvertTo-Json -Depth 6
if($Plan){$json;return}
if(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue){throw "Port $Port busy"}
$file=Join-Path $dir "lab-$Mode.local.json"
[IO.File]::WriteAllText($file,$json,[Text.UTF8Encoding]::new($false))
$env:PATH="$py;$env:PATH"
Push-Location $dir
try { & $exe serve --config $file; if ($LASTEXITCODE) {throw "Lab exited with $LASTEXITCODE"} }
finally {Pop-Location}
