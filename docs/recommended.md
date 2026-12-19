# Recommended 安裝與自行編譯

想直接用，請先看「第一次安裝」。想自行建置，請看 [從原始碼編譯](#從原始碼編譯)。兩條路沿用同一份 [版本與 SHA-256 清單](../config/recommended.lock.json)、Pi 設定與 [Sampler V3](../backends/basalt/0.9.0/README.md)。所有命令從本倉庫根目錄以一般權限執行。

## 第一次安裝

1. 完成 [AGENT 第 1、2 節](../AGENT.md#1-確認目標與盤點)，包含 Windows x64、Git、Node 22 或 24、WSL2 Ubuntu 和 Bubblewrap。要用其他 Ubuntu 發行版名稱，在安裝時加 `-Distro Ubuntu-24.04`。建議把倉庫放在短路徑，例如 `D:\src\qwen4-local-stack`。
2. 準備 [Python 3.12 x64](https://www.python.org/downloads/windows/)、Windows curl.exe、[Visual C++ x64 執行階段](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist) 和 [CUDA Toolkit 13](https://developer.nvidia.com/cuda-downloads)。開新的 PowerShell 檢查下列項目。顯卡需支援 sm_120，參考機為 RTX 5070 Ti Laptop 12 GiB、32 GiB 系統記憶體。確認驅動支援該 CUDA 版本。若顯示其他運算能力，先看 [相容後端](../AGENT.md#4-選擇文字後端)。
3. 檢閱 [模型來源](https://huggingface.co/aurel92/Qwen4-35B-A3B-Uncensored-Basalt) 和 [第三方授權](../THIRD_PARTY.md)。沒有現成模型時預留至少 50 GiB SSD 空間，編譯另留工具鏈與建置空間。模型為 46,176,597,911 bytes，單獨由 Hugging Face 下載。不要將工作區放在倉庫裡。

```powershell
Get-Command git.exe,node.exe,curl.exe,cublas64_13.dll,cublasLt64_13.dll
nvidia-smi.exe --query-gpu=name,compute_cap,memory.total --format=csv
py -3.12 -V
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -Plan
```

**預編譯版**　先儲存工作並關閉 Rio。雙擊 `Install-Recommended.cmd`。等待 `ENGINE_OK`、`RIO_OK`、`SANDBOX_OK`、`PI_RPC_OK` 全部通過，再雙擊 `Start-Recommended.cmd`。安裝時不啟動模型。`-Plan` 只列計畫，`-EngineOnly` 只裝引擎和 Python 環境，略過模型、終端與 WSL。以下三種安裝方式擇一。

```powershell
# 一鍵入口的 PowerShell 等價命令
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended

# 已有相同權重，請代入自己的檔案。路徑可含空白
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -ModelPath 'D:\Models\Qwen4-35B-A3B-Uncensored-NVFP4.basalt'

# 只準備引擎。沒有 py 啟動器時也可以直接指定 Python
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -EngineOnly -Python 'C:\Python312\python.exe'
```

安裝器核對原始碼、補丁、發布包、預編譯引擎、視覺元件、LangFix 和模型的 SHA-256。`-ModelPath` 只讀取該檔案，不複製或改寫。未提供時查找 `models\Qwen4-35B-A3B-Uncensored-NVFP4.basalt`，缺檔才下載。雜湊不符會中止。HTTPS 斷線可重跑原命令續傳 `.part`。若伺服器不支援續傳或校驗失敗，先將有問題的快取移到別處再重試。不要跳過雜湊檢查。

## 終端與圖像選項

請使用 [main 安裝包](https://github.com/KamiTing/qwen4-local-stack/archive/refs/heads/main.zip)。這些選項適用預編譯及自編完整安裝。舊版 `recommended-v3.0.0` 的安裝腳本尚未包含這些選項。

| 選項 | 行為 |
|---|---|
| 完整安裝預設 | 沿用已有 Rio，缺少時下載 Windows x64 MSI，可能跳出 UAC。補齊目前帳號的 Sarasa Term TC 四種字型。首次最多下載約 78 MB。需要可解 7z 的 Windows `tar.exe` |
| `-SkipRio` | 不安裝、不修改終端或字型。啟動時仍可使用已有 Rio。要繞過 Rio 請用 `Start-Pi.ps1 -Recommended -Console` |
| `-RioOnly` | 只補裝終端並套用外觀。可在已有安裝時獨立執行，不需要重裝模型 |
| `-WithClipboard` | 開啟 `/pic`、Alt+V，允許 Pi 工作環境內的程式讀取 Windows 剪貼簿圖片。圖片存入工作區的 `outputs/images` |
| `-WithComfyUI` | 連接現有本機 ComfyUI，啟用 `generate_image`，不另外下載程式 |
| `-InstallComfyUI` | 下載並解壓 NVIDIA 免安裝版，啟用同一個生圖工具。約 2.06 GB，下載後另預留 12 GiB 解壓空間。與上一項二選一 |
| `-WithImagePack` | 安裝 [生圖模型包](image-pack.md)、三個一般 LoRA 和四個工作流。未指定 `-ComfyUIDir` 會一併安裝 NVIDIA 免安裝版 |
| `-ComfyUIDir` | 搭配模型包，指定現有 ComfyUI 的根目錄，符合雜湊的權重直接沿用 |
| `-WithAdultLoras` | 僅搭配模型包加裝四個成人向 LoRA，預設不開啟 |
| `-WithSdWeights` | 獨立下載 sd-cli 的兩個 GGUF 和 VAE，不切換生圖引擎 |

終端顯圖（`/images`、`/big`）及 Qwen 圖片理解預設可用。可把圖片放進工作區的 `projects`，在 Pi 請模型讀取 `/workspace/projects/test.png` 並描述內容。這不需要剪貼簿或 ComfyUI。兩種額外權限預設關閉。

在倉庫根目錄的 PowerShell 選擇需要的命令。完整安裝若已有模型請同時傳入 `-ModelPath`。若使用已安裝的 Recommended，請用 `-UseSettings` 加裝選項，保留原模型、工作區、其他選項和 Rio 外觀。

```powershell
# 只套用 Rio
.\Install-Recommended.cmd -RioOnly

# 新安裝，同時開剪貼簿並連接現有 ComfyUI
.\Install-Recommended.cmd -WithClipboard -WithComfyUI

# 已安裝，只加剪貼簿
.\Install-Recommended.cmd -UseSettings -WithClipboard

# 已安裝，加裝 ComfyUI NVIDIA 免安裝版
.\Install-Recommended.cmd -UseSettings -InstallComfyUI
```

**備份與回復**　外觀設定作用於此 Windows 帳號的 Rio。安裝器解析 `%LOCALAPPDATA%\rio\config.toml`，有變動時先將原檔逐位元組備份為同目錄的 `config.toml.<識別碼>.bak`，再合併 [建議鍵](../addons/terminal/rio.example.toml)。重疊鍵採用建議值，其他自訂項目保留。無變動就不寫入。無法解析時保留原檔，修正後重跑 `-RioOnly`。需要復原時關閉 Rio，將備份複製回原檔。首次建立的設定檔可改名停用。

加裝圖像功能也會先備份變動前的 `config/recommended.local.env`。要取消選項，在該檔的 `EXTRA_FEATURES` 移除 `clipboard` 或 `image`，或在 `DISABLE_FEATURES` 停用，再執行 `Install-Recommended.cmd -UseSettings`。如已明確停用，需先移除停用項才可加裝。停用不會刪除已存圖片及程式。

## 重現的設定

外觀細節與手動設定見 [Rio 建議設定](addons.md#rio-建議設定)。

| 項目 | 設定 |
|---|---|
| 模型與引擎 | Qwen4-35B-A3B-Uncensored NVFP4，Basalt 0.9.0，qwen4exp，CUDA sm_120 |
| 推理 | 131072 tokens，INT8 KV，MTP，單一並行請求，動態視覺，fit-max-tokens |
| 記憶體 | resident budget 9 GiB，8 workers，RAM reserve 256 MiB，checkpoint pool 256 MiB，conversation cache 0 MiB。9 GiB 是常駐專家的系統 RAM 預算，顯存另計 |
| 語言與取樣 | LangFix V4，預設 xhigh、temperature 1.0、top_p 0.95。Sampler V3 在符合條件的 xhigh 請求偵測循環才介入。強制格式、stop 或 logprobs 等請求可能略過正文保護 |
| Pi | 1.8.0，輸出上限 32768，摘要預留 32768，保留近期 12000，分段壓縮、Skills 版本與回滾。`/think` 可改思考層級 |
| 介面 | Windows `127.0.0.1:11441`，別名 `qwen4-mtp:128k`，WSL2 Bubblewrap、Rio 優先、終端圖片顯示 |

預設重現模型、取樣與 Pi 核心配置。私人 Skills、對話、帳號資料、LoRA 和其他模型不會一併複製。網頁、Git、瀏覽器、剪貼簿、靜態分析和生圖請依 [選配指南](addons.md) 準備。要加入日用擴充，將 `config\recommended.local.env` 的 `PROFILE` 改為 `recommended,daily`。需要額外分析工具可加 `analysis`，準備好獨立繪圖後端與權重後才加 `illustration`。每次調整後執行 `install.ps1 -Recommended -UseSettings`。這可保留自己的模型、路徑與埠號。`-UseSettings` 只處理 Pi 和選配，省略引擎與模型下載。

## 從原始碼編譯

需要 Visual Studio 2022 Build Tools 的「使用 C++ 的桌面開發」、MSVC x64、Windows SDK、C++ CMake tools、Ninja 和 CUDA 13 的 nvcc。可使用 x64 Native Tools Command Prompt。一般 PowerShell 會透過 vswhere 和 vcvars64.bat 尋找工具鏈。路徑越短越好。

```powershell
# 自行建置引擎與視覺元件，不下載本專案的預編譯執行檔，也不需要先下載 43 GiB 模型
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -BuildFromSource -EngineOnly

# 建置並完成安裝，已編好的檔案由 Ninja 增量重用。可再加 -ModelPath
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -BuildFromSource
```

流程使用 [Basalt e013a79](https://github.com/jesdga95/basalt/tree/e013a79b3a598630784c716f058a0db1185e9f2e) 和 [LangFix bb2d735](https://github.com/yi-sudo/qwen4-langfix-basalt/tree/bb2d735a5d9b596cdf27711c9502deed9de9c26d)。`langfix-v4-090.patch` 修改 C++ 和 CUDA。`langfix.bin` 是上游提供的探針資料，兩種模式載入相同內容。`adaptive-v3.patch` 修改 Python 服務，單獨編譯 exe 不會啟用 Sampler。編譯器版本與路徑會影響二進位內容，自編版不要求 exe 雜湊等同發布包。

### 手動重做各步驟

想閱讀或修改補丁時，在新目錄執行下列 PowerShell。使用獨立 Git checkout，可直接檢視差異。請先讀 [Build-Engine.cmd](../scripts/Build-Engine.cmd) 和 [安裝器](../scripts/recommended.py)。

```powershell
$ErrorActionPreference='Stop'
$lock=Get-Content .\config\recommended.lock.json -Raw | ConvertFrom-Json
$src=Join-Path $PWD 'third_party\manual-basalt'
if(Test-Path $src){throw 'Please choose a new directory'}
git clone --no-checkout https://github.com/jesdga95/basalt.git $src
if($LASTEXITCODE){throw 'clone failed'}
git -C $src -c core.autocrlf=false checkout --detach $lock.basalt
if($LASTEXITCODE){throw 'checkout failed'}
$origin="https://raw.githubusercontent.com/yi-sudo/qwen4-langfix-basalt/$($lock.langfix)"
foreach($name in @('langfix.bin')) {
    curl.exe -q -fL --retry 3 "$origin/$name" -o "$src\$name"
    if($LASTEXITCODE -or (Get-FileHash "$src\$name").Hash -ne $lock.sha256.$name){throw $name}
}
$sampler=(Resolve-Path .\backends\basalt\0.9.0\adaptive-v3.patch).Path
if((Get-FileHash $sampler).Hash -ne $lock.sha256.'adaptive-v3.patch'){throw 'Sampler mismatch'}
$native=(Resolve-Path .\backends\basalt\0.9.0\langfix-v4-090.patch).Path
if((Get-FileHash $native).Hash -ne $lock.sha256.'langfix-v4-090.patch'){throw 'LangFix mismatch'}
foreach($patch in $native,$sampler) {
    git -C $src -c core.autocrlf=false apply --check $patch
    if($LASTEXITCODE){throw 'Patch check failed'}
    git -C $src -c core.autocrlf=false apply $patch
    if($LASTEXITCODE){throw 'Patch failed'}
}
git -C $src status --short
& .\scripts\Build-Engine.cmd $src
if($LASTEXITCODE){throw 'Build failed'}
py -3.12 -m venv "$src\.venv312"
if($LASTEXITCODE){throw 'venv failed'}
$python="$src\.venv312\Scripts\python.exe"
$deps=& $python -c "import sys,tomllib; print(*tomllib.load(open(sys.argv[1],'rb'))['project']['dependencies'],sep=chr(10))" "$src\pyproject.toml"
if($LASTEXITCODE){throw 'Dependency read failed'}
& $python -m pip install --only-binary=:all: @deps
if($LASTEXITCODE){throw 'pip failed'}
& "$src\.venv312\Scripts\python.exe" -m compileall -q "$src\serve"
if($LASTEXITCODE){throw 'Python compile failed'}
& "$src\bin\basalt.exe" --version
Test-Path "$src\bin\basalt-vision.exe"
Test-Path "$src\serve\reasoning_sampler.py"
```

建置腳本底層等同於在已套補丁的 Basalt 根目錄、x64 開發者命令提示字元執行下列命令。

```cmd
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_TRY_COMPILE_CONFIGURATION=Release -DBUILD_TESTING=OFF -DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_MODELS=qwen4exp
cmake --build build --target basalt basalt-vision --parallel 2
```

手動建置完成後，沿用 [AGENT 的 base 路線](../AGENT.md#3-設定與安裝-base)，在 `.env` 將 `QWEN4_BACKEND=basalt`、`BASALT_DIR=./third_party/manual-basalt`、`BASALT_PY312_SCRIPTS=./third_party/manual-basalt/.venv312/Scripts`、`BASALT_LANGFIX=./third_party/manual-basalt/langfix.bin` 及 `BASALT_MODEL` 指向實際檔案。可設 `PROFILE=recommended` 啟用 Rio 與圖片。用一般 `Start-Pi.cmd` 啟動此手動配置。若已完成 Recommended 安裝，可改在 `config\recommended.local.env` 指向這份手動建置，使用 `-UseSettings` 套用。

## 驗證和回復

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Start-Basalt-128K.ps1 -Recommended -PrintConfig
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Recommended -Verify
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Recommended -Smoke
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Skill-History.ps1 -Recommended -List
```

以上命令都不啟動 GPU 模型。安裝後可另用 `py -3.12 -B tests/check-recommended.py --tree third_party/recommended-v3/prebuilt` 檢查探針與取樣器的分級介入，自編版改用 `third_party/recommended-v3/source`。真正驗證推理時開啟 `Start-Recommended.cmd`，提問「請只回覆 37 加 5 的答案」。另開 PowerShell 可用 `.\Start-Pi.ps1 -Recommended -CheckModel` 檢查載入狀態、別名和分詞，用 `.\Start-Pi.ps1 -Recommended -CheckBridge` 從沙盒實際送出一個短提示。查看 `logs/basalt-128k.runtime.json`、`logs/basalt-128k.err.log` 和 `logs/basalt-128k.out.log`。離開 Pi 後，確認沒有其他工作再停止這個安裝啟動的服務。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Start-Basalt-128K.ps1 -Recommended -Stop
```

- `.env` 和 `Start-Pi.cmd` 仍是原流程。Recommended 只使用 `config/recommended.local.env` 與同層工作區 `../QwenRecommendedWorkspace`。預編譯和自編譯目錄分別在 `third_party/recommended-v3/prebuilt`、`source`。共用 `venv` 和 `cache`。
- 再次執行完整安裝會重新產生 Recommended 設定，有差異時舊檔保存為 `third_party/recommended-v3/previous-*.env`。切換前停止自己啟動的服務，重跑原命令並保留 `-ModelPath`，或複製選定的備份回 `config/recommended.local.env` 再跑 `-UseSettings`。切換時保留工作檔與對話。
- 若 11441 已被其他服務使用，保留現有服務。可在 Recommended 設定改 `LLAMA_PORT`，再重開。避免同時載入兩份大模型。服務已啟動時，改參數前先確認是否能停用自己的那份。
- 若出現 `--resident-budget-gib 9.0 too high`，查 `logs/basalt-128k.err.log` 的可用 RAM 與 `max`。先等其他編譯或高記憶體工作結束再試。仍不足可將 `BASALT_RESIDENT_BUDGET_GIB` 降到低於 `max` 的正整數並重開，速度可能降低。`/v1/models` 可列出模型時仍可能尚未載入，請核對 `/health` 的 `loaded`。
- 若編譯出現 C1902，確認使用 VS x64 開發環境、Release 和全新的建置目錄。檢查 MSVC 與偵錯資料庫工具版本。部分 CUDA 核心可能幾分鐘沒有新輸出，可看 `build/.ninja_log` 與 nvcc、cicc、ptxas 的 CPU 時間。資源不足可把 `--parallel 2` 改為 1。
- 補丁錯誤先核對 commit、LF 換行和是否重複套用。若先前改過引擎目錄，將它另外保存後再由乾淨來源重建。下載雜湊只驗證取得的內容，無法保障後來被修改的檔案。

## 升級與回退

新版本為 `recommended-v3.0.0`。舊版名稱為 `recommended-v1.0.0`，內含 Basalt 0.7.1 與 Sampler V2。兩版均使用原本的安裝及啟動按鈕，沒有新增舊版啟動入口。

1. 完成目前工作，停止自己啟動的後端，確認 11441 和圖片服務埠已騰空。備份本機設定和工作區。舊版可保留在原目錄，新版解壓或 clone 到另一個資料夾。預設同層工作區會相同，兩版不可同時使用。想隔離工作檔請分別放在不同父目錄。
2. 執行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -ModelPath 'D:\Models\Qwen4-35B-A3B-Uncensored-NVFP4.basalt'`，路徑改為已有模型。V3 存在 third_party/recommended-v3，安裝不會刪除 recommended-v1。已裝 V2 的使用者只更新程式碼、不重新安裝時，舊設定仍然指向 V2。
3. 使用 `Start-Recommended.cmd`。xhigh 的服務紀錄會出現 `[adaptive-v3] xhigh monitor on`，啟動指令會傳入 BASALT_LANGFIX。舊環境自訂項目請逐一合併，保留新版的引擎、Python、探針路徑。若改用手動設定，設 BASALT_V3_MAX_CODEBLOCKS=8 與 BASALT_LANGFIX，再依手動模式啟動。
4. 要切回 V2，停止 V3 與同版的圖片橋接服務，從保留的原目錄啟動舊版。也可另行下載 [V2 安裝包](https://github.com/KamiTing/qwen4-local-stack/archive/refs/tags/recommended-v1.0.0.zip)，在獨立目錄執行舊版安裝命令，沿用同一份模型，再開該目錄的 `Start-Recommended.cmd`。不要把舊版 exe 複製進新版服務樹。舊版不含 PR #3015 的修復。

## Recommended 與 ComfyUI

需要一併安裝權重、LoRA 與工作流時，請改用 [模型包選項](image-pack.md)。以下說明適用於自行準備權重的使用者。

選擇 `-InstallComfyUI` 時，完成後從 `third_party\recommended-v3\comfy-0.49.0\ComfyUI_windows_portable` 開啟 `run_nvidia_gpu.bat`。安裝器不會自動執行它，也不下載生圖權重、LoRA 或第三方節點。若使用 `-WithComfyUI`，直接啟動自己的 ComfyUI。請先依 [配方說明](addons.md#comfyui-與-lora) 準備模型，確認服務僅供本機使用。首次啟用預設 `IMAGE_SWAP=0`。生圖前會查詢 `/object_info`，缺少節點、配方中的模型或 LoRA 時會在卸載 Qwen 前報錯。

**顯存有限時**　只在 Pi 獨佔文字後端及本機 8188 時，才將 `config/recommended.local.env` 的 `IMAGE_SWAP` 改為 `1`。使用上述生圖選項後，無需再加 `illustration`。檢查 `IMAGE_ENGINE=comfy` 和 `IMAGE_RECIPE` 路徑。執行 `.\install.ps1 -Recommended -UseSettings` 再用 `Start-Recommended.cmd` 讓本次 Pi 啟動專用後端。生圖時橋接程式會以同一份 Recommended 設定停用、回載受管引擎，等待模型就緒。若 ComfyUI 還有其他任務，橋接程式不會強制卸載。待佇列清空後用 `.\scripts\Start-Basalt-128K.ps1 -Recommended` 恢復。外部或共用後端維持 `IMAGE_SWAP=0`。
