$ErrorActionPreference='Stop'
$port=[int]$settings.IMAGE_BRIDGE_PORT
$env:IMAGE_OUT_DIR=Join-Path $ws 'outputs\images'
if ($settings.IMAGE_ENGINE -cnotin @('sd-cli','comfy')) {throw 'Set IMAGE_ENGINE=sd-cli or comfy'}
if (($borrowed -or $backend -eq 'external') -and $settings.IMAGE_SWAP -eq '1'){throw 'Set IMAGE_SWAP=0 for a shared model.'}
if ($settings.IMAGE_ENGINE -eq 'comfy'){
    $env:IMAGE_RECIPE=Get-LocalPath $settings.IMAGE_RECIPE
    if (!(Test-Path -LiteralPath $env:IMAGE_RECIPE -PathType Leaf)){throw 'Missing IMAGE_RECIPE'}
}
if (!(Test-Path -LiteralPath "$ws\.qwen-stack" -PathType Leaf)) {throw 'Run install.ps1 first'}
$env:IMAGE_STACK_RECOMMENDED=if ($Recommended) {'1'} else {'0'}
$env:IMAGE_INSTANCE=[guid]::NewGuid().ToString('N')
if(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue){throw "Image port $port in use. Do not reuse unknown services."}
$logs=Join-Path $root 'logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$bridgePython=if ($Recommended) { Join-Path (Get-LocalPath $settings.BASALT_PY312_SCRIPTS) 'python.exe' } else { (Get-Command python.exe).Source }
$script:ImageChild=Start-Process -FilePath $bridgePython -WorkingDirectory $root -ArgumentList @('-B',('"' + $root + '\scripts\image\image_bridge.py"')) -PassThru -WindowStyle Hidden -RedirectStandardOutput "$logs\image.log" -RedirectStandardError "$logs\image.err.log"
for ($i=0;$i -lt 30;$i++){
    if($script:ImageChild.HasExited){throw 'Image service exited. Check logs/image.err.log'}
    try{
        $info=Invoke-RestMethod "http://127.0.0.1:$port/health" -TimeoutSec 1
        if ($info.stack -eq $env:IMAGE_INSTANCE) {return}
    }catch{}
    Start-Sleep -Milliseconds 300
}
throw 'Image service startup timed out.'
