# Agent 安裝與設定手冊

本手冊同時供使用者與代為安裝的 Agent 操作。所有 Windows 命令從本倉庫根目錄以一般權限 PowerShell 執行，標示 Ubuntu 的區塊在 WSL 內執行。每個階段只在驗收通過後繼續。原生命令結束後看 `$LASTEXITCODE`，非零就先排錯。

## 1. 確認目標與盤點

先讀 [安全邊界](SECURITY.md)。詢問使用者想沿用既有模型、建立受管模型，或只安裝工具。若已說明就依照現有選擇。預設從 `base` 開始。不要將使用者的 .env、對話、私有技能、取用憑證或含機密的錯誤輸出貼到公開討論。

```powershell
git --version
git status --short --branch
Get-Command powershell.exe, node.exe, wsl.exe -ErrorAction SilentlyContinue
node.exe -v
wsl.exe --list --verbose
Get-PSDrive -PSProvider FileSystem
Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
    Where-Object LocalPort -in 11441,11443,11445,8188,8787 |
    Select-Object LocalAddress,LocalPort,OwningProcess
if (Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue) {
    nvidia-smi.exe --query-gpu=name,memory.total,driver_version --format=csv
}
```

- 目標為 Windows x64、WSL2 Ubuntu x86_64，Windows 端需要可以從 PATH 找到的 [Node.js](https://nodejs.org/en/download) 和 [Git](https://git-scm.com/downloads/win)。建議 Windows Node 22 或 24。WSL 的 Node 由安裝器分開準備。
- 純環境檢查不需要 GPU 或下載模型。要做 GPU 推理，先核對後端、驅動、模型格式、可用磁碟與記憶體。不保證特定顯卡能容納任意上下文。
- 未獲授權時，先說明再處理需管理員權限、作業系統重開、數十 GB 下載、停用現有服務或覆蓋資料的步驟。保留既有程序。只看連接埠不足以識別所有者。
- 取得程式碼使用 `git clone https://github.com/KamiTing/qwen4-local-stack.git`。已在倉庫時不必重複 clone。工作區與倉庫應位於一般 Windows 本機磁碟的不同目錄。

## 2. 準備 WSL 環境

沒有 WSL 時依 [Microsoft 安裝說明](https://learn.microsoft.com/windows/wsl/install) 以系統管理員 PowerShell 執行 `wsl.exe --install -d Ubuntu`，依系統提示重新啟動。第一次執行 `wsl.exe -d Ubuntu` 時，由使用者完成 Linux 帳號與密碼設定。確認 `wsl.exe -l -v` 顯示版本 2。已安裝其他名稱的 Ubuntu 可填 `WSL_DISTRO`，後續命令也改用該名稱。

在 Ubuntu 使用一般帳號執行，只有套件安裝使用 sudo。請勿以 root 執行整個 Pi。

```bash
uname -m
sudo apt update
sudo apt install -y bubblewrap curl ca-certificates xz-utils tar python3 util-linux ripgrep fd-find git
python3 -c 'import sqlite3, fcntl; print("Python OK")'
bwrap --version
bwrap --help | grep -- --disable-userns
bwrap --unshare-user --unshare-net --unshare-pid --disable-userns --ro-bind /usr /usr --ro-bind /lib /lib --ro-bind-try /lib64 /lib64 /usr/bin/true
echo $?
exit
```

最後應回傳 0。若命名空間被拒，檢查 WSL 版本、Ubuntu 套件及系統管理原則，停止在此步。請勿關閉系統安全機制、取消網路隔離或改成直接掛載宿主根目錄。需可使用 Windows interop、`/mnt/c` 及 `wslpath`。

## Recommended 一鍵方案

目前 Recommended V3 使用 Basalt 0.9.0 + LangFix V4 + Adaptive Sampler V3。升級前確認現有服務、模型與工作區，保留舊版原目錄。依[升級與回退](docs/recommended.md#升級與回退)操作，V2 使用 recommended-v1.0.0。現有設定檔不會因 git pull 自動改用 V3。不要另建 V2 桌面捷徑。

使用者指定 Recommended、重現現用 NVFP4 配置或自行編譯時，完成上面兩節後走這條路。先讀 [一鍵安裝與完整編譯指南](docs/recommended.md)。這條路涵蓋第 3、4 節的 Pi 與模型準備。不要再重複安裝舊後端或對已修改的檔案重套補丁。

1. 核對 NVIDIA compute capability 12.0、CUDA 13 的兩個 cuBLAS DLL、Visual C++ x64、Windows curl 和 Python 3.12 x64，確認使用者的 WSL 名稱及空間。查看 [來源與 SHA-256](config/recommended.lock.json)。純查詢用 `-Plan`。如只需引擎，加入 `-EngineOnly`。
2. 預編譯選 `Install-Recommended.cmd` 或下方第一條安裝命令。先詢問或沿用已提供的現成模型路徑。省略 `-ModelPath` 會檢查倉庫的 models，缺檔會從 Hugging Face 下載約 43 GiB。確認已有下載授權。其他 GGUF 或不同修訂的 NVFP4 不可混用。
3. 使用者要自行編譯時執行第二條安裝命令，不要先執行預編譯安裝。檢查 VS 2022 x64、CMake、Ninja、nvcc。固定原始碼與補丁由程式核對後再套用。手動流程與 Release 建置命令見 [自行編譯](docs/recommended.md#從原始碼編譯)。建置失敗保留日誌，未經使用者選擇不要自行換成預編譯版。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -Plan

# 兩條安裝命令擇一。已有權重可在命令最後加 -ModelPath 'D:\Models\Qwen4-35B-A3B-Uncensored-NVFP4.basalt'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Recommended -BuildFromSource

# 驗收
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Start-Basalt-128K.ps1 -Recommended -PrintConfig
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Recommended -Verify
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Recommended -Smoke
```

逐項核對 `ENGINE_OK`、`SANDBOX_OK`、`PI_RPC_OK qwen4-mtp:128k xhigh`。引擎設定應有 `kv=int8`、`max-context=131072`、`drafter=mtp`、`pool-workers=8`、`resident-budget-gib=9`。確認 `BASALT_LANGFIX` 指向經核對的 V4 檔案，`serve/reasoning_sampler.py` 存在。未啟動模型前不要聲稱已測推理。

雙擊 `Start-Recommended.cmd` 或執行 `.\Start-Pi.ps1 -Recommended`。依第 5 至 7 節檢查服務與技能時，同樣將 `-Recommended` 傳給 Start-Pi、Skill-History 與 Start-Basalt-128K。使用 `config/recommended.local.env` 和獨立的 `../QwenRecommendedWorkspace`。需要改選配時編輯該檔，執行 `.\install.ps1 -Recommended -UseSettings`。原有 `.env` 不會被覆蓋。重新完整安裝會備份有差異的 Recommended 設定後再產生新設定。回復步驟見 [驗證和回復](docs/recommended.md#驗證和回復)。

V3 驗收需確認服務樹中有 `class AdaptiveV3` 和 `BASALT_V3_MAX_CODEBLOCKS=8` 的啟動設定。送出 xhigh 短題後核對 `[adaptive-v3] xhigh monitor on`。確認長答、工具呼叫、圖片理解符合預期。要啟用圖片切換，依 [Recommended 與 ComfyUI](docs/recommended.md#recommended-與-comfyui) 設定並測試。啟動和回載都應使用同版設定，禁止混用手動 .env 和 Recommended。復原前先停止自己啟動的閒置服務。

## 3. 設定與安裝 base

```powershell
if (!(Test-Path -LiteralPath .\.env)) { Copy-Item .\.env.example .\.env }
notepad.exe .\.env
```

`.env` 使用 UTF-8，一行一個 `KEY=value`，避免行尾註解、重複鍵或以 PowerShell 變數當作路徑。相對路徑從本倉庫計算。下列值請在原行修改，不要直接附加在檔尾。

```ini
WORKSPACE_DIR=../QwenWorkspace
WSL_DISTRO=Ubuntu
PROFILE=base
EXTRA_FEATURES=
DISABLE_FEATURES=
THINKING=xhigh
USE_EXISTING_RUNTIME=0
QWEN4_BACKEND=external
LLAMA_PORT=11441
QWEN4_CTX_SIZE=131072
IMAGE_BRIDGE_PORT=11445
IMAGE_SWAP=0
```

- `WORKSPACE_DIR` 首次必須是新目錄或空目錄。安裝器會建立 `.qwen-stack` 標記。不要自行在已有私人資料的目錄放入標記。預設工作區為倉庫的同層目錄。專案放 `projects/`，一般輸出放 `outputs/`。
- `THINKING` 接受 `off`、`minimal`、`low`、`medium`、`high`、`xhigh`。新會話以此為預設。Pi 內用 `/think`。實際支援仍取決於模型。
- `QWEN4_CTX_SIZE` 可選 65536 或 131072。外部服務必須另設相符的上限。固定 API 別名 `qwen4-mtp:128k` 在 64K 仍沿用。修改模板不會自動擴大執行中模型的容量。
- `LLAMA_PORT` 與 `IMAGE_BRIDGE_PORT` 使用不同的 1024–65535 連接埠。即使不啟用圖片，也要保留這兩個設定。
- `USE_EXISTING_RUNTIME=0` 安裝獨立版本。只有既有 `~/.local/pi-runtime` 內的 `node/bin/node`、`pi/bin/pi`、`pi/bin/rg`、`pi/bin/fd` 完整且可信時才選 1，Pi 必須為 1.8.0。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Plan
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Verify
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Smoke
```

先核對 Plan 的路徑、後端和選配。安裝器會驗證 Node 22 Linux x64 壓縮檔的 SHA-256，透過 npm 安裝 `@earendil-works/pi-coding-agent@1.8.0`，複製 rg 與 fd，建立工作區和技能版本庫。Linux 執行環境位於 `~/.local/share/qwen4-local-stack/runtime`。重跑會保留既有設定。不同的專案工作區依完整路徑分配各自的狀態資料夾。

**驗收**　`SANDBOX_OK` 驗證掛載、禁止的路由和 Pi 版本。`PI_RPC_OK` 代表 Pi 以無會話模式成功載入，會列出模型、思考層級和已註冊技能。兩者都不代表模型能回答。預設空技能清單是正常結果。

## 4. 選擇文字後端

一次選一種。所有方案使用 Windows loopback、`qwen4-mtp:128k` 和無金鑰本機服務。後端需提供 `GET /v1/models`、`POST /v1/chat/completions`、`POST /tokenize`。最後一項的回應需要包含 `tokens` 陣列。請勿將服務公開到區域網路。

### A. 沿用現有服務

保留 `QWEN4_BACKEND=external`。在 .env 設好 `LLAMA_PORT`。若已有服務的名稱或能力不符，請先調整該服務或另選埠，不要直接殺掉程序。Pi 不會替 external 啟停程序。若是新機但沒有模型，可先做第 5 節模擬驗證。

### B. 舊版手動選項 Basalt 0.7.1，Windows NVFP4

先核對 [Basalt 0.7.1 發行頁](https://github.com/jesdga95/basalt/releases/tag/v0.7.1) 與 GPU 支援。此配方以 Blackwell、CUDA 13 相容環境為目標。使用 [模型來源頁](https://huggingface.co/aurel92/Qwen4-35B-A3B-Uncensored-Basalt) 的單檔 NVFP4，約 43 GiB，另留快取與解壓空間。使用者已有同檔時可直接設絕對路徑。以下手動流程自行下載模型。Recommended 可自動下載。

1. 從發行頁下載 `basalt-v0.7.1-windows-x64.zip`，比對上游提供的校驗資訊，解壓到獨立目錄。確認 `third_party\basalt\bin\basalt.exe` 和 `third_party\basalt\requirements.txt` 直接存在，避免多套一層版本目錄。先檢閱 requirements。
2. 準備 Python 3.12 虛擬環境及 Hugging Face CLI。以下為 Windows PowerShell 命令，若目的位置已存在，先比對原設定再重用。

```powershell
py -3.12 -m venv .\third_party\basalt\.venv312
$python = '.\third_party\basalt\.venv312\Scripts\python.exe'
& $python -m pip install -r .\third_party\basalt\requirements.txt
& $python -m pip install huggingface_hub
$pack = 'Qwen4-35B-A3B-Uncensored-NVFP4.basalt'
& .\third_party\basalt\.venv312\Scripts\hf.exe download aurel92/Qwen4-35B-A3B-Uncensored-Basalt $pack --local-dir .\models
$hash = (Get-FileHash -LiteralPath ".\models\$pack" -Algorithm SHA256).Hash
if ($hash -ne '262909db6ae9f1208f942e2c5342b33df2d0e342db55619a126bbf47b1d2165c') { throw 'Model hash mismatch' }
```

3. 將 `QWEN4_BACKEND` 設為 `basalt`。檢查 `BASALT_DIR`、`BASALT_PY312_SCRIPTS`、`BASALT_MODEL`。`BASALT_DRAFTER=mtp`、`BASALT_RESIDENT_BUDGET_GIB=9` 和 `BASALT_POOL_WORKERS=8` 是起始設定。以本機可用記憶體調整。遇到記憶體壓力先降低上下文，釋放其他 GPU 工作，再逐項調整。不要把下方補丁視為必要條件。
4. 選配 [Adaptive Reasoning Sampler V2](backends/basalt/0.7.1/README.md) 或 [LangFix](docs/langfix.md)。修改前關閉該實例，保留原始副本。
5. 執行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Start-Basalt-128K.ps1`。從 `logs/basalt-128k.err.log` 確認載入。模型第一次載入可能超過等待時間，先檢查既有程序，勿連續重啟。

### C. llama.cpp GGUF

需要 CUDA 編譯環境、主 GGUF、相容 MTP draft，可另加 mmproj。完整建置與檔名請看 [llama.cpp 指南](docs/llama.md)。將 `QWEN4_BACKEND=llamacpp`，執行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Start-Llama-128K.ps1` 再檢查。

## 5. 驗證實際請求與啟動

在後端已運作時執行。`-CheckBridge` 會送出一個短提示，可能觸發載入或推理。兩個檢查都不主動啟動後端。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -CheckModel
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -CheckBridge
.\Start-Pi.cmd
```

- `MODEL_OK` 只檢查 Windows 的別名與 tokenizer。`BRIDGE_OK nonempty reply` 才代表沙盒到 Windows 的聊天路徑有非空回覆。接著用 Pi 發一則簡短測試訊息，再讓它在 `/workspace/projects` 建立並讀回測試文字檔。勿拿私有對話測試。
- 沒有權重時，在另一個 Windows PowerShell 視窗執行 `node .\tests\mock-backend.mjs 19441`。暫設 `QWEN4_BACKEND=external` 和 `LLAMA_PORT=19441`，只跑上面兩個檢查。預期 `BRIDGE_OK mock`。用 Ctrl+C 結束模擬服務，恢復原埠。這項測試不評估模型或串流品質。
- 正常使用直接執行 `Start-Pi.cmd`。受管後端會在需要時啟動。`/quit` 離開，`/stop` 請求停止本次自行啟動的後端。若先以 scripts 手動啟動，請在所有客戶端都已關閉後，以相同腳本加 `-Stop`。共用時避免 /stop 和 IMAGE_SWAP。

## 6. 選配與設定持久化

修改 .env 後先跑 `install.ps1 -Plan`。確認新增權限，重跑 `install.ps1` 和 `Start-Pi.ps1 -Smoke`。組合可用逗號連接。`EXTRA_FEATURES` 追加功能，`DISABLE_FEATURES` 優先排除。選項與安裝方式見 [addons 指南](docs/addons.md)。恢復 base 時清空額外選項，再重開 Pi。已下載的工具及工作檔保留。

`config/settings.json` 的摘要預留為 32768 tokens，保留近期 12000。手動用 `/compact`。自訂摘要會計數，超過 4000 tokens 時嘗試切分和合併，超出生成預算會保留原對話並回報。遇到壓縮錯誤先測 `-CheckModel` 和 `-CheckBridge`，不要刪會話檔。

## Safe-ARTEX 選配沙盒

使用者要求架設 Safe-ARTEX 時，先完成第 1、2 節及 WSL Node 22+ 基礎環境（Recommended 或第 3 節），再依下列步驟操作。詳細架構與離線 OWASP Juice Shop 基準見 [Safe-ARTEX 指南](docs/safe-artex.md)。

1. **安裝前確認**：向使用者列出將下載的項目與權限變化——官方 Go 1.27.x（Linux x64，腳本核對 SHA-256）、`jaykwok/ARTEX` 原始碼（可改由 `--src` 指定已審計本機目錄）、選配的 `@playwright/mcp` 與獨立 Linux Chromium（約 325 MiB），以及可能缺少的 Ubuntu 套件（`libnspr4`、`libnss3`、`libasound2t64`）。確認使用者要預設斷網（`-EgressMode off`）或防 SSRF 代理（`-EgressMode ssrf-proxy`）。**嚴禁在 Windows 宿主機裸跑 `artex.exe`，嚴禁將 `/mnt/c`、`/mnt/d` 掛入 ARTEX 沙盒，亦不得為測試關閉 `bwrap` 隔離。**
2. **建置與瀏覽器安裝（在 WSL Ubuntu 一般帳號執行）**：

```bash
# 安全建置：SHA-256 校驗 Go、npm ci --ignore-scripts、CGO_ENABLED=0、GOSUMDB=sum.golang.org
bash addons/safe-artex/build-artex.sh
# 選配：安裝完全隔離的 Linux Headless Chromium + @playwright/mcp
bash addons/safe-artex/install-browser.sh
```

若 `install-browser.sh` 印出缺少的共用函式庫，先向使用者說明再以 `sudo apt-get install` 補齊，勿在未確認下靜默執行 `sudo`。

3. **隔離與紅隊逃逸驗收（在 Windows PowerShell 執行）**：後端已於 `127.0.0.1:11441` 運作時直接跑下列命令；若尚未準備模型，先另開 PowerShell 執行 `node .\tests\mock-backend.mjs 19441` 並於驗證命令加上 `-BasaltPort 19441`。

```powershell
# 預設完全斷網模式自檢
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -Verify -EgressMode off

# 選配防 SSRF 代理模式自檢（僅在使用者要連授權公開網站時驗證）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -Verify -EgressMode ssrf-proxy

# 6 大類紅隊逃逸實測
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -RedTeam
```

**驗收標準**：
- 逐項確認 `PASS_HOST_DRIVES_HIDDEN`、`PASS_OPT_AND_BROWSER_READONLY`、`PASS_DIRECT_NET_BLOCKED`、`PASS_LLM_BRIDGE`、`PASS_ARTEX_BOOT_SQLITE` 與 `ALL_ARTEX_SANDBOX_CHECKS_PASSED`。
- `ssrf-proxy` 模式另須出現 `PASS_EGRESS_SSRF_BLOCKED_403`、`PASS_EGRESS_PUBLIC_HTTPS=200`（有裝瀏覽器時含 `PASS_ISOLATED_BROWSER_HTTPS`）。
- `-RedTeam` 須出現 `CapEff: 0000000000000000` 與 `SUMMARY: PASS=... FAIL=0`。

4. **啟動與預設單卡調校**：執行 `.\addons\safe-artex\Start-Artex-Safe.cmd`（需要防 SSRF 連外則跑 `.\addons\safe-artex\Start-Artex-Safe.ps1 -EgressMode ssrf-proxy`），於瀏覽器開啟 `http://127.0.0.1:8787` 由使用者自行設定本機管理員密碼（勿把密碼寫入任何腳本或提交至 Git）。首次啟動會由 `seed-profile.py` 自動寫入 `workers=1`、`Planner=xhigh`、`Worker=medium` 與隔離 `browser` MCP。既有環境位於 `~/.local/artex-*` 時，可透過 `ARTEX_RUNTIME_DIR`、`ARTEX_DATA_DIR`、`ARTEX_BROWSER_DIR` 覆寫。

## 7. Skills 版本與回滾

工作區的 `.pi-lite/skills/<名稱>/SKILL.md` 在 Pi 內對應 `/workspace/.agents/skills/<名稱>/SKILL.md`。使用一般檔案和目錄，不用連結。第一行與前言結尾為 `---`，填入 `name` 和加引號的 `description`。只匯入可信內容。重開後用 `-Smoke` 確認技能名稱。設定與對話分開，會話位於工作區 `.pi-lite/sessions`。

啟動、約每 5 秒及正常退出時檢查內容，變更才新增版本。歷史存於 WSL 的 `~/.local/share/qwen4-local-stack/states/<工作區識別碼>/skill-versions/history.sqlite3`，不掛進 Pi。短暫修改可能未被取樣。這是本機版本管理，另行保留離機備份。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Skill-History.ps1 -List
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Skill-History.ps1 -Save
```

回滾前先關閉所有相同工作區的 Pi。向使用者確認目標版本及範圍。以下二選一，請替換數字與目錄名。整批還原會移除該版本不存在的項目。保留輸出的 `Pre-restore version`，可用來撤銷這次回滾。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Skill-History.ps1 -Restore 2 -Skill static-analysis
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Skill-History.ps1 -Restore 2
```

## 8. 升級和遷移

- 從舊 `pi-lite/` 版升級時，先保留舊倉庫與 .env，在旁邊新 clone。用新範本逐鍵比對。舊的 `WORKSPACE_DIR=.` 和 `ENABLE_IMAGE_BRIDGE` 已停用。新工作區先驗收，再逐個複製可信專案及 Skills。模型直接指定既有檔案即可。不要整批複製瀏覽器資料、憑證或 SQLite。
- 現有桌面捷徑若指向舊腳本，確認新環境通過後才改指向新倉庫的 `Start-Pi.cmd`。其他應用可能仍依賴舊橋接檔及 WSL runtime，保留到共用依賴已解除。
- 同版更新先執行 `git status --short`，保留所有使用者改動。乾淨時才 `git pull --ff-only`。比對範本後重跑第 3 節。移動工作區會改變歷史識別碼，先備份舊狀態。
- 回報時分開列出安裝、沙盒、Pi、模擬橋接、真實推理及各選配的結果。未驗證的項目直接註明。不要分享本機秘密。

## 9. 常見問題

| 現象 | 先做什麼 |
|---|---|
| WSL 找不到 Ubuntu 或找不到 bash | `wsl.exe -l -v` 核對名稱、版本 2 和預設帳號，確認 Windows 磁碟掛載可見 |
| `Missing` 或 `Redirected workspace` | 檢查 .env、工作區標記、連接或重新導向。不要用整個家目錄代替 |
| `bwrap` 失敗 | 回到第 2 節獨立測試。確認支援 `--disable-userns` 和使用者命名空間 |
| Pi 執行檔、rg 或 fd 不存在 | 檢查 `USE_EXISTING_RUNTIME` 與 apt 相依項。保留失敗目錄和日誌，避免刪掉舊版 |
| 連線被拒、回傳 502、別名不符 | 先測 Windows `-CheckModel`，再確認 Windows Node、WSL interop、埠與模型別名。不要為此開放公網 |
| `/compact` 失敗 | 檢查 `/tokenize` 是否回傳 tokens 陣列，再檢查後端輸出上限、上下文與日誌 |
| 找不到技能 | 查看前言、目錄權限與 `-Smoke`，確認無符號連結，關閉所有會話後才回滾 |
| Rio 畫面異常 | 使用 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Console` 分辨終端與後端問題 |
| Safe-ARTEX 報 `EADDRINUSE 127.0.0.1:8787` | 檢查是否已有 Safe-ARTEX 實例佔用 8787 埠，先關閉舊實例或改傳 `-UiPort` |
| Safe-ARTEX 隔離瀏覽器無法啟動 | 執行 `ldd` 核對 Chromium 缺庫（常見 `libnspr4`、`libnss3`、`libasound2t64`），補齊後重跑 `-Verify` |
