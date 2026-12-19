# 選配安裝與驗收

先完成 [AGENT.md 的基礎驗收](../AGENT.md)。在倉庫根目錄修改 .env，每次只加入一組，執行以下三個命令。重新開啟 Pi 才會套用。只想保留基礎功能時設 `PROFILE=base`，清空 `EXTRA_FEATURES`。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Plan
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Smoke
```

`config/profiles.json` 為選項清單。例子如下。

```ini
PROFILE=daily,analysis
EXTRA_FEATURES=
DISABLE_FEATURES=browser,clipboard
```

| 選項 | 能力及條件 |
|---|---|
| `rio` | 從 PATH 或 Windows 的 Program Files 找 Rio，找不到時沿用目前終端。`-Console` 跳過 Rio |
| `images` | 支援 Kitty 圖片協定時用 `/images` 及 `/big`；Alt+O 切換大小。每個工作區單獨保存顯示偏好 |
| `clipboard` | `/pic`、Alt+V 匯入 Windows 剪貼簿圖片並保存至 `outputs/images`。開啟後沙盒內程式也可調用該路由 |
| `web` | 透過主機搜尋和讀取公開 HTTP(S) 頁面。網頁內容送入對話，查詢會送往搜尋服務 |
| `git-clone` | WSL 需 Git。僅接受 GitHub、GitLab、Hugging Face 的公開 HTTPS URL，放到 `repos/incoming`。Pi 內唯讀，要改請先複製到 `projects` |
| `browser` | 安裝 Playwright 與 Chromium。對單一公開 HTML 頁面製作靜態截圖到 `outputs/browser`。不沿用登入狀態，不執行頁面腳本，不載入子資源。請提供最終網址 |
| `static-analysis` | Linux 靜態分析與報告，資料位於 `outputs/static-analysis` |
| `image` | Windows 本機生圖服務，使用者需另備權重 |

## 終端與瀏覽器

可從 [Rio](https://github.com/raphamorim/rio/releases) 安裝 Windows 版本。安裝 Sarasa Term TC 字型後，可參考 [Rio 設定片段](../addons/terminal/rio.example.toml)。關閉 Rio 後先備份個人設定，再合併需要的欄位，勿覆蓋整份設定。驗收時先打開 `Start-Pi.cmd`，確認中文、換行、圖片和快捷鍵正常。未啟用貼圖時保留 Pi 自己的按鍵。

瀏覽器需 WSL 可啟動啟用沙盒的 Chromium。若缺少系統函式庫，先查看 Playwright 的缺件清單，再決定是否允許使用其 `install-deps chromium`。不要關閉 Chromium 沙盒。只要文字擷取時使用 `EXTRA_FEATURES=web` 即可。

## 靜態檢視

使用 `PROFILE=analysis`。安裝器根據 [static-tools.lock](../addons/static-analysis/static-tools.lock) 下載及驗證 Linux Ghidra、Corvus 和 JDK，安裝到 WSL 使用者的 `~/.local/share/qwen4-local-stack/static-tools`。若來源無法取得或校驗失敗，保留錯誤，勿關閉雜湊檢查。

首次安裝會將已審核的說明複製到技能工作區。檢查 `-Smoke` 有 `skill:static-analysis`，使用自行編譯的 Hello World 作為樣本，只檢視檔案屬性與結構，確認報告寫入 `outputs/static-analysis`。停用模組會撤下工具，不會刪除使用者的技能或報告。

## 生圖

設定 `PROFILE=illustration`，Windows 端需 PATH 中有 `python.exe`。服務僅在啟動聊天時開啟，由 `IMAGE_BRIDGE_PORT` 指定埠。預設不停止文字模型，請留意兩者一起載入時的顯存。`IMAGE_SWAP=1` 僅適用於本次獨佔啟動的受管模型，若其他客戶端共用請保持 0。先用一張低解析度測試圖驗證輸出與聊天恢復。

### sd-cli

安裝 Git、CMake、Ninja、VS C++ Build Tools、相容 CUDA Toolkit。先檢視下載腳本中的來源，確認權重授權、空間與校驗資訊。明確選用後才執行。

```powershell
$env:CUDA_ARCH='120'  # 依硬體調整
.\scripts\image\build-sd-cpp.cmd
python.exe .\scripts\image\download_qwen_image21.py --out .\models\image\qwen-image-2.1
```

設定 `IMAGE_ENGINE=sd-cli`。核對 `SD_CLI_BIN` 指向編譯結果，`IMAGE_MODELS_DIR=./models/image`。預設 Qwen 2.1 Turbo 需要 GGUF 主模型、文字編碼器與 VAE，使用 8 步。下載腳本不代替上游雜湊比對。

### ComfyUI 與 LoRA

此配方適用本機已運作的 ComfyUI 文字生圖。請先依 [ComfyUI 上游](https://github.com/Comfy-Org/ComfyUI) 安裝，確認 `127.0.0.1:8188` 可用，以及 `/object_info` 列有 `TextEncodeQwenImage21`、`LoraLoaderModelOnly` 等所需節點。缺少自訂節點時先審查來源與相容版本。此倉不自動執行第三方自訂節點的安裝器。

1. 將自備的 UNet、CLIP、VAE 分別放入 ComfyUI 的 `models/diffusion_models`、`models/text_encoders` 和 `models/vae`。先讓 ComfyUI 能辨識檔名。
2. 複製 `recipes/lora/qwen21.json` 為 `recipes/lora/qwen21.local.json`。在 .env 設 `IMAGE_ENGINE=comfy`、`IMAGE_RECIPE=./recipes/lora/qwen21.local.json`。配方的前三個檔名必須符合節點清單。
3. 先以空的 `loras` 測試。之後把選定權重放入 ComfyUI 的 `models/loras`。配方可填 `"loras": ["first.safetensors", "second.safetensors"]`。按陣列順序串接，同用 `strength`，範圍為 0 到 2。步數由工具輸入，限制 4 到 50。私有設定檔、圖片及權重不提交。
4. 啟動 Pi，要求生成一張簡單的靜物測試圖，檢查工作區 `outputs/images`。目前公開橋接支援文字生圖。圖片編輯、人物姿勢圖庫和使用者的私人提示需另行整合。

## Safe-ARTEX 獨立安全沙盒

若需要在同一套本機 Qwen4 後端上以零 Docker、無 Windows 磁碟掛載、獨立 Headless Chromium 的方式執行 ARTEX，請參閱 [Safe-ARTEX 隔離沙盒架設指南](safe-artex.md)。此模組完全獨立於 Pi 工作區，預設完全斷網，按需透過防 SSRF Unix Socket 代理連外。
