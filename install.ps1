param([switch]$Plan,[switch]$Recommended,[switch]$BuildFromSource,[switch]$EngineOnly,[switch]$UseSettings,
    [switch]$SkipRio,[switch]$RioOnly,[switch]$WithClipboard,[switch]$WithComfyUI,[switch]$InstallComfyUI,
    [switch]$WithImagePack,[switch]$WithAdultLoras,[switch]$WithSdWeights,[string]$ComfyUIDir,
    [string]$ModelPath,[string]$Python,[ValidatePattern('^[a-zA-Z0-9_.-]+$')][string]$Distro='Ubuntu')
$ErrorActionPreference='Stop'
if (($WithAdultLoras -or $ComfyUIDir) -and !$WithImagePack) {throw 'Use -WithImagePack with -ComfyUIDir or -WithAdultLoras.'}
if ($WithImagePack) {
    if ($ComfyUIDir) {
        if ($InstallComfyUI) {throw 'Choose a local ComfyUI directory or a new portable installation.'}
        $ComfyUIDir=(Resolve-Path -LiteralPath $ComfyUIDir -ErrorAction Stop).Path
        if (!(Test-Path -LiteralPath (Join-Path $ComfyUIDir 'main.py') -PathType Leaf)) {throw 'Specify the ComfyUI root containing main.py.'}
        $WithComfyUI=$true
    } elseif ($WithComfyUI) {
        throw 'Provide -ComfyUIDir for existing ComfyUI. The API cannot identify its local model directory.'
    } else {$InstallComfyUI=$true}
    Write-Host 'Qwen Image 2.1 INT8 + Qwen3-VL + VAE + Turbo + PoseStudio + workflows (~17.94 GB if missing).'
    if ($WithAdultLoras) {Write-Host 'Opt-in: four additional adult LoRAs (~0.89 GB). Some upstream downloads require login.'}
}
if ($WithSdWeights) {Write-Host 'Separate sd-cli GGUF and VAE weights (~13.60 GB). No renderer switch.'}
$imageOptions=$WithClipboard -or $WithComfyUI -or $InstallComfyUI -or $WithSdWeights
if (($imageOptions -or $SkipRio -or $RioOnly) -and (!$Recommended -or $EngineOnly)) {
    throw 'Terminal and image options require -Recommended without -EngineOnly.'
}
if (($UseSettings -or $RioOnly) -and (!$Recommended -or $BuildFromSource -or $EngineOnly -or $ModelPath -or $PSBoundParameters.ContainsKey('Distro') -or $SkipRio)) {
    throw 'Use -Recommended -UseSettings or -Recommended -RioOnly without build options.'
}
if ($RioOnly -and ($UseSettings -or $imageOptions)) {throw '-RioOnly cannot configure image options.'}
if ($WithComfyUI -and $InstallComfyUI) {throw 'Choose -WithComfyUI (existing) or -InstallComfyUI (portable).'}
if ($UseSettings -and !(Test-Path -LiteralPath "$PSScriptRoot\config\recommended.local.env" -PathType Leaf)) {
    throw 'No Recommended installation found. Omit -UseSettings for a new installation.'
}
$setupRio=$Recommended -and !$UseSettings -and !$EngineOnly -and !$SkipRio
if ($setupRio) {Write-Host 'Rio: reuse or install x64 MSI + Sarasa Term TC (~78 MB if missing). Back up and merge user config. -SkipRio to opt out.'}
if ($WithClipboard) {Write-Host 'Opt-in: Windows clipboard image access from Pi (/pic, Alt+V).'}
if ($InstallComfyUI) {Write-Host 'Opt-in: ComfyUI NVIDIA portable (~2.06 GB, allow 12 GiB for extraction).'}
if ($WithComfyUI -or $InstallComfyUI) {Write-Host 'ComfyUI bridge: 127.0.0.1:8188. Start ComfyUI separately after installing weights.'}
if ($Recommended -and !$Plan -and (!$UseSettings -or $imageOptions) -and !$Python) {
    $uv=Join-Path $env:APPDATA 'uv\python\cpython-3.12-windows-x86_64-none\python.exe'
    if(Test-Path -LiteralPath $uv){$Python=$uv}
    elseif(Get-Command py.exe -ErrorAction SilentlyContinue){$Python=(& py.exe -3.12 -c 'import sys; print(sys.executable)')}
    else {$Python='python.exe'}
    if (!$Python) {throw 'Specify -Python with the path to Python 3.12 x64.'}
}
if ($RioOnly) {
    if (!$Plan) {
        & $Python -B "$PSScriptRoot\scripts\recommended_extras.py" --rio
        if ($LASTEXITCODE) {throw 'Rio setup failed. See docs/addons.md.'}
    }
    return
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
if (!$Plan -and ($setupRio -or $imageOptions)) {
    $extras=@('-B',"$PSScriptRoot\scripts\recommended_extras.py")
    if ($setupRio) {$extras+='--rio'}
    if ($WithClipboard) {$extras+='--clipboard'}
    if ($WithComfyUI) {$extras+='--comfy'}
    if ($InstallComfyUI) {$extras+='--portable'}
    if ($WithImagePack) {$extras+='--image-pack'}
    if ($ComfyUIDir) {$extras+=@('--comfy-dir',$ComfyUIDir)}
    if ($WithAdultLoras) {$extras+='--adult'}
    if ($WithSdWeights) {$extras+='--sd-weights'}
    & $Python @extras
    if ($LASTEXITCODE) {throw 'Recommended extras failed. See docs/addons.md.'}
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
if ($Recommended) {
    Write-Host 'Ready. Use Start-Recommended.cmd to launch Pi.'
    if ('clipboard' -notin $features) {Write-Host 'Optional clipboard images: Install-Recommended.cmd -UseSettings -WithClipboard'}
    if ('image' -notin $features) {Write-Host 'Optional image models + ComfyUI: Install-Recommended.cmd -UseSettings -WithImagePack (see docs/image-pack.md)'}
}
