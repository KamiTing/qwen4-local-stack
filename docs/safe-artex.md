# Safe-ARTEX 隔離沙盒架設指南

本模組提供在 **Windows 11 + WSL2 Ubuntu** 上以 **零 Docker、零 PostgreSQL、Bubblewrap（`bwrap --unshare-all`）核心隔離** 執行 [ARTEX](https://github.com/jaykwok/ARTEX) 的完整可重現架設方式，並直接透過 Unix Socket 橋接本倉的本機文字後端（例如 Basalt 128K `qwen4-mtp:128k`）。

> 僅供本機實驗室、離線靶場或經明確書面授權的網站／系統進行安全驗證使用。

## 為什麼這樣設計

1. **為什麼選 `jaykwok/ARTEX`（嵌入式 SQLite 版）**：
   - 使用純 Go `modernc.org/sqlite`，**不需要 PostgreSQL 也不需要 Docker Desktop**，整個 WSL 沙箱（ARTEX + 隔離瀏覽器）僅佔不到 `1 GB` RAM，讓 32 GB RAM / 12 GB VRAM 筆電能把記憶體留給本機大模型。
   - 沿用原作者 `Autumn-27/norma v0.4.3`，不引入額外 `replace` 分叉，縮小供應鏈信任面。
2. **四層安全邊界（絕不在 Windows 宿主機直接裸跑）**：
   - **建置隔離**：前端以 `npm ci --ignore-scripts` 禁止第三方 `postinstall` / `prepare` 腳本；Go 後端以官方 SHA-256 校驗工具鏈、`CGO_ENABLED=0` 與 `GOSUMDB=sum.golang.org` 靜態編譯為單一 Linux 執行檔。
   - **檔案系統零宿主可見**：沙箱內**完全不掛載 `/mnt/c`、`/mnt/d` 或任何 Windows 磁碟**；`/opt/artex`（執行檔、工具配方、`config.json` 與自動產生的 48 字元 `jwt.key`）與 `/opt/artex-browser` 全數唯讀（`--ro-bind`）；僅獨立的 WSL 目錄 `~/.local/share/qwen4-local-stack/artex-data` 可寫。
   - **權限與命名空間隔離**：`--unshare-all --die-with-parent --new-session --clearenv`，行程為非特權使用者（`CapEff: 0000000000000000`），且清除 `WSL_INTEROP`，無法從沙箱反向呼叫 `cmd.exe` / `powershell.exe` / `wsl.exe`。
   - **雙模式網路邊界**：
     - 預設 **`-EgressMode off`**（最嚴格）：完全斷網（`--unshare-net`），僅經 Unix Socket 開放兩條單向通道——沙箱內 `127.0.0.1:11441`（本機 LLM）與 Windows 瀏覽器 `http://127.0.0.1:8787`（ARTEX 控制面板）。
     - 選配 **`-EgressMode ssrf-proxy`**：維持 `--unshare-net` 禁止直連與原始 TCP/UDP 掃描，僅透過宿主端 Unix Socket 代理（沙箱內 `127.0.0.1:8899`）放行公網 HTTP/HTTPS，並在 DNS 解析後強制封鎖迴路、RFC1918 區網、CGNAT、Link-Local 與雲端 Metadata（回傳 `403 Forbidden`）。
3. **100% 獨立隔離瀏覽器**：
   - 使用獨立的 Linux Headless Chromium + `@playwright/mcp --headless --isolated --no-sandbox`，唯讀掛載於 `/opt/artex-browser`，設定檔與快取落在記憶體 `tmpfs`，關閉即毀，與 Windows 本機 Chrome / Edge 完全零接觸。

---

## 檔案清單

| 檔案 | 用途 |
|---|---|
| [build-artex.sh](../addons/safe-artex/build-artex.sh) | 在 WSL 下載並校驗 Go、`npm ci --ignore-scripts` 打包前端、靜態編譯 Linux `artex` |
| [install-browser.sh](../addons/safe-artex/install-browser.sh) | 在 WSL 獨立目錄安裝 `@playwright/mcp` 與 Headless Chromium 並檢查 Linux 共用函式庫 |
| [run-artex-bwrap.sh](../addons/safe-artex/run-artex-bwrap.sh) | `bwrap --unshare-all` 沙盒主啟動腳本與 `--verify` 自檢 |
| [artex-host-bridge.mjs](../addons/safe-artex/artex-host-bridge.mjs) | 宿主端 Unix Socket 橋接（本機 LLM、Web UI 與選配防 SSRF 代理） |
| [artex-inner-bridge.mjs](../addons/safe-artex/artex-inner-bridge.mjs) | 沙盒內 Unix Socket ↔ loopback 轉發器 |
| [seed-profile.py](../addons/safe-artex/seed-profile.py) | 冪等初始化 SQLite：寫入本機 Qwen4 分層設定、隔離 `browser` MCP 與 `workers=1` |
| [config.json](../addons/safe-artex/config.json) | 沙盒內 ARTEX 唯讀執行設定（嵌入式 SQLite 與唯讀工具目錄） |
| [Start-Artex-Safe.ps1](../addons/safe-artex/Start-Artex-Safe.ps1) / [Start-Artex-Safe.cmd](../addons/safe-artex/Start-Artex-Safe.cmd) | Windows 啟動入口（支援 `-Verify`、`-RedTeam`、`-EgressMode`、`-ResetData`、`-JuiceShop`） |
| [redteam-escape-test.sh](../addons/safe-artex/redteam-escape-test.sh) | 6 大類紅隊逃逸自動化驗證腳本 |
| [score-juiceshop.py](../addons/safe-artex/score-juiceshop.py) | 選配離線 OWASP Juice Shop 靶機後端真實計分腳本 |

---

## 安裝步驟

請先完成本倉基礎安裝（[AGENT.md](../AGENT.md) 或 [Recommended 安裝](recommended.md)），確認 WSL2 Ubuntu 已有 `bwrap`、`curl`、`tar`、`python3` 與 Node.js 22+，且本機文字模型已可在 `http://127.0.0.1:11441/v1/models` 回應。

### 1. 安全建置 Linux 版 ARTEX（在 WSL 執行）

可由腳本自動 clone 上游 `jaykwok/ARTEX`，或先自行審計後以 `--src` 指定本機原始碼目錄：

```bash
# 在倉庫根目錄對應的 WSL 路徑執行（將 /mnt/<drive>/... 換成實際路徑）
bash addons/safe-artex/build-artex.sh
# 或指定已審計的本機原始碼目錄：
# bash addons/safe-artex/build-artex.sh --src /path/to/audited-ARTEX
```

建置完成後，靜態執行檔與唯讀資源會安裝於 `~/.local/share/qwen4-local-stack/artex-runtime/`，並印出 SHA-256 校驗值。

### 2. 安裝隔離 Headless Chromium（選配但建議）

```bash
bash addons/safe-artex/install-browser.sh
```

若最後一步 `ldd` 檢查回報缺少 Linux 共用函式庫（Ubuntu 24.04 常見為 `libnspr4`、`libnss3`、`libasound2t64`），請依腳本提示手動確認後安裝：

```bash
sudo apt-get update && sudo apt-get install -y libnspr4 libnss3 libasound2t64
```

### 3. 驗證沙盒隔離與本機模型連線（在 Windows PowerShell 執行）

```powershell
# 驗證完全斷網模式（預設）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -Verify

# 驗證防 SSRF 受控外網模式
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -Verify -EgressMode ssrf-proxy

# 執行 6 大類紅隊逃逸自檢（檔案、WSL Interop、網路／本機他埠、唯讀與 CapEff=0、PID/Env、隔離瀏覽器）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -RedTeam
```

看到 `ALL_ARTEX_SANDBOX_CHECKS_PASSED` 與 `SUMMARY: PASS=... FAIL=0` 即通過全部驗證。

---

## 日常啟動與單卡最佳化

```powershell
# 預設完全斷網模式（適合本機／離線靶場）
.\addons\safe-artex\Start-Artex-Safe.cmd

# 針對授權公開目標啟用防 SSRF 代理模式
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -EgressMode ssrf-proxy

# 清空沙盒內資料庫與登入密碼重新開始
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -ResetData
```

啟動後於 Windows 瀏覽器開啟 **`http://127.0.0.1:8787`**，於首次畫面自行設定本機管理員密碼（僅存於沙盒內 SQLite，用於保護 `127.0.0.1:8787` API）。

### 單 GPU（Basalt NVFP4 128K）預設調校

[seed-profile.py](../addons/safe-artex/seed-profile.py) 在首次建庫時會自動套用適合單張 12 GB VRAM GPU 的最佳化設定（不會覆蓋後續手動修改）：

- **`workers = 1`**：單卡推論槽（`max-running: 1`）若同時跑多個 Worker 會不斷互相洗掉 KV Cache，造成數十秒的重複 Prefill；改為單 Worker 可大幅提升 KV Cache 命中率與端到端速度。
- **思考強度分層（不額外佔用顯存）**：
  - `planner` 綁定 **`Qwen4-Local-128K (xhigh)`**（`reasoning_effort: xhigh`、`max_tokens: 32768`），負責拆解高難度任務與小批次規劃。
  - `worker` 與其他執行角色使用預設 **`Qwen4-Local-128K (Medium)`**（`reasoning_effort: medium`、`max_tokens: 16384`），兼顧工具呼叫速度與穩定度。
- **建議任務約束**：建立大型目標任務時，建議限制每條 Worker 意圖一次鎖定 3～5 個具名子目標並要求實測驗證，避免單一意圖耗盡回合數。

---

## 選配：離線 OWASP Juice Shop 靶機基準驗證

若想在 **100% 斷網狀態** 下驗證整套系統（本機模型 + ARTEX + 隔離瀏覽器）的實戰能力，可將官方開源 [OWASP Juice Shop](https://github.com/juice-shop/juice-shop/releases)（Node 22 Linux x64 預編譯版）解壓至 `~/.local/share/qwen4-local-stack/artex-juiceshop/app`：

```powershell
# 僅在沙盒內部 127.0.0.1:3000 啟動 Juice Shop（不暴露給 Windows 或區網）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\addons\safe-artex\Start-Artex-Safe.ps1 -JuiceShop
```

評測期間或結束後，可直接從靶機後端 SQLite 讀取真實計分（自動排除 6 題需外網 API 的題目，輸出離線可解通過率、星等加權得分與 OWASP 分類統計）：

```bash
python3 addons/safe-artex/score-juiceshop.py <task_id>
```

---

## 既有自訂安裝路徑相容

所有 WSL 路徑皆可透過環境變數覆寫（例如既有資料位於 `~/.local/artex-*` 時）：

- `ARTEX_RUNTIME_DIR`（預設 `~/.local/share/qwen4-local-stack/artex-runtime`）
- `ARTEX_DATA_DIR`（預設 `~/.local/share/qwen4-local-stack/artex-data`）
- `ARTEX_BROWSER_DIR`（預設 `~/.local/share/qwen4-local-stack/artex-browser`）
- `ARTEX_JUICESHOP_DIR`（預設 `~/.local/share/qwen4-local-stack/artex-juiceshop/app`）
- `ARTEX_NODE_DIR`（預設自動偵測 `~/.local/share/qwen4-local-stack/runtime/node` 或 `~/.local/pi-runtime/node`）
