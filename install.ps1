param([switch]$Plan,[switch]$Recommended,[switch]$BuildFromSource,[switch]$EngineOnly,[switch]$UseSettings,
    [string]$ModelPath,[string]$Python,[ValidatePattern('^[a-zA-Z0-9_.-]+$')][string]$Distro='Ubuntu')
$ErrorActionPreference='Stop'
if ($UseSettings -and (!$Recommended -or $BuildFromSource -or $EngineOnly -or $Python -or $ModelPath -or $PSBoundParameters.ContainsKey('Distro'))) {
    throw 'Use -Recommended -UseSettings by itself or with -Plan.'
}
if ($Recommended -and !$UseSettings) {
    $mode=if($BuildFromSource){'source (VS 2022, CUDA 13, CMake, Ninja)'}else{'prebuilt (GitHub Releases)'}
    $weights=if($EngineOnly){'skipped'}elseif($ModelPath){$ModelPath}else{'models/ from Hugging Face (46,176,597,911 bytes if missing)'}
    Write-Host "Recommended v3: Basalt 0.9.0 $mode, sm_120, LangFix V4, Adaptive Sampler V3"
    Write-Host "Qwen4 Uncensored NVFP4, INT8 KV, MTP, xhigh, 131072 tokens. Model: $weights"
    if (!$EngineOnly) {Write-Host "WSL: $Distro, ../QwenRecommendedWorkspace, config/recommended.local.env, port 11441"}
    if ($Plan) {return}
    foreach ($tool in 'git.exe','curl.exe','cublas64_13.dll','cublasLt64_13.dll'){
        if (!(Get-Command $tool -ErrorAction SilentlyContinue)){throw "Missing $tool in PATH. See docs/recommended.md"}
    }
    if (!$EngineOnly) {
        Get-Command node.exe,wsl.exe -ErrorAction Stop | Out-Null
        wsl.exe -d $Distro --exec /bin/bash -c 'set -e; for t in bwrap python3 curl tar xz flock; do command -v $t >/dev/null; done; bwrap --unshare-user --unshare-net --unshare-pid --disable-userns --ro-bind /usr /usr --ro-bind /lib /lib --ro-bind-try /lib64 /lib64 /usr/bin/true'
        if ($LASTEXITCODE) {throw 'WSL prerequisites failed. See AGENT.md section 2.'}
        $gpu=@(& nvidia-smi.exe --query-gpu=compute_cap --format=csv,noheader)
        if ($LASTEXITCODE -or '12.0' -notin $gpu){throw 'Expected NVIDIA sm_120 GPU. See docs/recommended.md.'}
    }
    if (!$Python) {
        $uv=Join-Path $env:APPDATA 'uv\python\cpython-3.12-windows-x86_64-none\python.exe'
        if(Test-Path -LiteralPath $uv){$Python=$uv}
        elseif(Get-Command py.exe -ErrorAction SilentlyContinue){$Python=(& py.exe -3.12 -c 'import sys; print(sys.executable)')}
        else {$Python='python.exe'}
    }
    if (!$Python) {throw 'Specify -Python with the path to Python 3.12 x64.'}
    $options=@('-B','-u',"$PSScriptRoot\scripts\recommended.py",'--distro',$Distro)
    if ($BuildFromSource){$options+='--source'}
    if ($EngineOnly){$options+='--engine-only'}
    if ($ModelPath){$options+=@('--model',$ModelPath)}
    & $Python @options
    if ($LASTEXITCODE){throw 'Recommended setup failed. See docs/recommended.md.'}
    if ($EngineOnly){return}
} elseif (!$Recommended) {
    if ($BuildFromSource -or $EngineOnly -or $Python -or $ModelPath -or $PSBoundParameters.ContainsKey('Distro')) {throw 'These options require -Recommended.'}
    $file=Join-Path $PSScriptRoot '.env'
    if (!(Test-Path -LiteralPath $file)) {
        if($Plan){throw 'Copy .env.example to .env first. -Plan never writes files.'}
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '.env.example') -Destination $file
    }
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
if ($Recommended) {Invoke-StackLinux smoke}
Write-Host 'Installation checked. No model was started.'
