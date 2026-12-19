# Qwen4 Local Stack

在 Windows 上使用本機 Qwen4，讓 Pi 跑在 WSL2 Ubuntu 的 Bubblewrap 沙盒。預設先安裝純文字工作環境，可以先驗證隔離和 Pi 載入，再準備模型。模型、瀏覽器、圖像工具和分析套件不隨 Git 倉庫下載。

**[安裝與設定指南 AGENT.md](AGENT.md)** · [選配與工作流](docs/addons.md) · [隔離及資料邊界](SECURITY.md) · [第三方來源](THIRD_PARTY.md)

## Recommended 一鍵安裝

適用於 Windows x64、WSL2 Ubuntu、NVIDIA sm_120 和 CUDA 13。先完成 [環境準備](docs/recommended.md#第一次安裝)，下載 [最新安裝程式與原始碼](https://github.com/KamiTing/qwen4-local-stack/archive/refs/heads/main.zip) 並解壓，或使用 Git clone。舊版 `recommended-v3.0.0` 仍提供引擎，其原始碼包尚未整合下列終端安裝功能。

1. 雙擊 [Install-Recommended.cmd](Install-Recommended.cmd)。自動安裝 Basalt 0.9.0、LangFix V4、Adaptive Reasoning Sampler V3 與 Pi。缺少模型時會下載約 **43 GiB** 的 Qwen4-35B-A3B-Uncensored NVFP4。
2. 通過檢查後雙擊 [Start-Recommended.cmd](Start-Recommended.cmd)。預設 **128K、INT8 KV、MTP、xhigh**。原本 `.env` 與 `Start-Pi.cmd` 可繼續使用。

已有權重可用 `-ModelPath`。想自己編譯可用 `-BuildFromSource`，也提供手動 CMake 步驟。

**終端與圖片**　完整安裝會補齊 Rio、Sarasa Term TC 四種字型並套用 [繁中外觀](docs/addons.md#rio-建議設定)。這會影響同一帳號的 Rio 視窗。有變動時先備份，再合併建議值並保留其他偏好。要保留現有外觀請執行 `Install-Recommended.cmd -SkipRio`。

預設支援終端顯圖與 Qwen 看圖。需要剪貼簿貼圖可加 `-WithClipboard`。只接已有 ComfyUI 用 `-WithComfyUI`，只補裝生圖程式用 `-InstallComfyUI`。詳見 [終端與圖像選項](docs/recommended.md#終端與圖像選項)。

**[一鍵生圖模型包](docs/image-pack.md)**　已安裝 Recommended 可執行 `.\Install-Recommended.cmd -UseSettings -WithImagePack`。包含 ComfyUI、Qwen Image 2.1 INT8、文字編碼器、VAE、Turbo、PoseStudio 及四套 API 工作流。現有 ComfyUI 請加 `-ComfyUIDir 'D:\AI\ComfyUI'`。首次下載模型約 17.94 GB，免安裝版另約 2.06 GB。成人向 LoRA 只在另加 `-WithAdultLoras` 時下載。權重由原站提供，部分需登入。

**[詳細安裝與自行編譯](docs/recommended.md)** · [GitHub Releases 與校驗檔](https://github.com/KamiTing/qwen4-local-stack/releases/tag/recommended-v3.0.0) · [版本鎖定檔](config/recommended.lock.json)

V3 在 Qwen4 xhigh 監控推理及整段正文，保留官方單一 token 防護。舊版請使用 [V2 發行頁](https://github.com/KamiTing/qwen4-local-stack/releases/tag/recommended-v1.0.0) 或參考[升級與回退](docs/recommended.md#升級與回退)。[功能、限制與測試](backends/basalt/0.9.0/README.md)。


### 交給 Agent 安裝

把下列要求交給能使用 Windows PowerShell 的 Agent。

> 請依此倉庫的 AGENT.md 檢查環境，優先評估 Recommended，列出缺少的相依項和下載大小。已有同檔請用 -ModelPath。若我要求自編，請使用 -BuildFromSource。完成沙盒與 Pi 載入驗證。保留現有工作區與模型服務。請先列出缺少的項目、下載大小和新增的權限，再決定要加裝哪些選配。最後列出命令、結果和未驗證項目。

### 只裝基礎環境

已安裝 Git、Windows Node.js、WSL2 Ubuntu 和 [Linux 相依套件](AGENT.md#2-準備-wsl-環境) 時，在 PowerShell 執行下列命令。初次安裝用全新的目錄，舊版使用者請先讀 [遷移說明](AGENT.md#8-升級和遷移)。

```powershell
git clone https://github.com/KamiTing/qwen4-local-stack.git
Set-Location qwen4-local-stack
Copy-Item .env.example .env
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Plan
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Pi.ps1 -Smoke
```

看到 `SANDBOX_OK` 和 `PI_RPC_OK` 表示基礎環境可用。預設 `QWEN4_BACKEND=external`。有相容服務可直接連線，沒有服務請依 [後端設定](AGENT.md#4-選擇文字後端) 準備 Basalt 或 llama.cpp。完成後雙擊 `Start-Pi.cmd`。

### 選擇安裝內容

| `PROFILE` | 啟用哪些功能 | 另外準備 |
|---|---|---|
| `base` | Pi 1.8.0、分段摘要、隔離工作區、可寫 Skills 與主機端版本管理 | 一個本機聊天及計數服務 |
| `recommended` | base 加 Rio 優先、終端圖片顯示 | 用 `-Recommended` 安裝受管引擎和模型 |
| `daily` | 加入 Rio、圖片顯示、剪貼簿、網頁、Git 和靜態網頁截圖 | Rio 可選，瀏覽器另下載 Chromium |
| `analysis` | 加入授權檔案的靜態檢視與報告 | Ghidra、Corvus、JDK，由安裝程式核對雜湊 |
| `illustration` | 加入圖片顯示與圖像橋接 | 手動準備 sd-cli 或 ComfyUI 與權重，Recommended 也可用模型包 |
| `lab` | 使用外部實驗服務，沿用 base 隔離 | 自行準備 [Basalt 0.7.3](experiments/basalt/0.7.3/README.md) |

功能可組合，例如 `PROFILE=daily,analysis`。`DISABLE_FEATURES=browser,clipboard` 可取消個別權限。設定檔只選功能，後端和補丁要獨立指定。`lab` 與 `daily` 互斥。

### 目錄

| 路徑 | 用途 |
|---|---|
| `core/agent/` | 主機橋接、Pi 入口、模型路由與分段摘要 |
| `core/sandbox/` | 工作目錄偵測、權限與啟動前檢查 |
| `core/skill-history/` | 自動版本、回滾和測試 |
| `config/` | 安裝組合、模型參數與快捷鍵模板 |
| `addons/` | 終端、網路、圖像與靜態分析擴充 |
| `backends/`、`experiments/`、`patches/` | 分版本補丁及 llama.cpp 相容補丁 |
| `skills/`、`recipes/` | 技能初始內容、外部來源與 LoRA 配方 |
| `scripts/` | Windows 後端、模型建置、影像橋接 |
| `tests/`、`docs/` | 模擬服務、隔離檢查、安裝與維護指南 |

**工作區預設在倉庫旁的 `QwenWorkspace`。** 一般專案與 Pi 技能可以被修改、刪除。請勿把家目錄、整顆磁碟或私人備份當成工作區。Git 不追蹤工作副本和技能備份。
