# AGENT.md — Qwen4 MTP 128K Stack 協作指南

本文件供接手或協助本專案的 AI Agent 快速理解架構、不可破壞的隔離規則與標準建置／驗證流程。

## 1. 專案目標與架構

本倉庫維護 **Qwen4-35B-A3B-Uncensored MTP 128K** 推論架構與 **Pi 1.8.0 零 Docker 輕量沙盒（WSL2 + `bwrap`）**：

- **推理後端（主力）**：`Basalt v0.7.1` NVFP4（Blackwell `sm_120`），由 `scripts/Start-Basalt-128K.ps1` 啟動於 `127.0.0.1:${LLAMA_PORT:-11441}`，模型別名為 `qwen4-mtp:128k`（`131,072` context、`kv: int8`、`resident-budget-gib: 9`、`checkpoint-pool-mib: 256`、`drafter: mtp`、`vision: dynamic`）。
- **推理後端（相容備援）**：自編 `llama-server`（`ggml-org/llama.cpp@2ed8d09` + `patches/llama-cpp-qwen4-loop.patch`），由 `scripts/Start-Llama-128K.ps1` 啟動於同埠同別名 `qwen4-mtp:128k`。
- **Pi Lite 沙盒**：`pi-lite/run-pi-bwrap.sh` 透過 `bwrap --unshare-net --unshare-pid` 隔離 Pi（無直連外網、根檔案系統唯讀、僅掛載目標 workspace），並經由 Unix Domain Socket 連接 `pi-lite/gateway-unix.mjs`。
- **受控工具**：`pi-lite/web-tools.mjs` 透過 `gateway-unix.mjs` 提供 `web_search`（Bing RSS + Wikipedia 備援）、`web_fetch`（含嚴格 SSRF 過濾）、`git_clone`（僅限 HTTPS、禁用 hooks、鎖定 workspace 內）與本機生圖轉發（`scripts/image/image_bridge.py`，埠 `11445`）。

## 2. 不可違反的硬性規則（Invariants）

1. **通用性與可移植性**
   - **禁止**在任何腳本或設定檔寫死個人絕對路徑（例如 `C:\Users\...` 或固定磁碟目錄）；所有路徑一律透過 `.env` / 環境變數或相對於 repo 根目錄解析。
   - **禁止**把大型權重（`*.basalt`、`*.gguf`、`*.safetensors`）、編譯產物、`.env`、個人對話紀錄（`.pi-lite/sessions/`）、生成圖片或任何 API Token 提交至 Git。
2. **維持 Pi 沙盒安全隔離**
   - `bwrap` 必須維持 `--unshare-net`、`--unshare-pid` 與唯讀系統掛載，**禁止**改為直連外網或暴露宿主機個資目錄。
   - 修改 `pi-lite/gateway-unix.mjs` 時，必須保留 `/web/fetch` 與 `/git/clone` 的 **SSRF 防護**（拒絕非 HTTP(S)、`localhost`、RFC 1918 私網、link-local、loopback 及每個 redirect 目標）。
3. **檔案格式**
   - 所有 `.sh` 檔（特別是 `pi-lite/run-pi-bwrap.sh` 與 `pi-lite/setup-wsl-runtime.sh`）必須保持 **LF** 換行（已由 `.gitattributes` 約束）。
4. **顯存管理**
   - `scripts/image/image_bridge.py` 生圖前會依 `QWEN4_BACKEND` 呼叫 `Start-Basalt-128K.ps1 -Stop`（或 `Start-Llama-128K.ps1 -Stop`）釋放 VRAM，完成後自動恢復；勿同時常駐兩個大型模型於 GPU。

## 3. 關鍵檔案一覽

| 檔案 | 職責 |
|---|---|
| `.env.example` | 所有路徑、後端切換、VRAM/RAM 預算與選用生圖設定範本 |
| `scripts/Start-Basalt-128K.ps1` | 啟停 Basalt NVFP4 128K + MTP 推論服務（`qwen4-mtp:128k`） |
| `scripts/Start-Llama-128K.ps1` | 啟停 `llama-server` MTP 128K 相容推論服務（`qwen4-mtp:128k`） |
| `patches/llama-cpp-qwen4-loop.patch` | 套用於 `llama.cpp@2ed8d09` 的 Qwen4 Loop/PPL 修改 |
| `scripts/image/image_bridge.py` | 本機生圖橋接服務（埠 `11445`，自動暫停／恢復 LLM） |
| `pi-lite/Start-Pi-Lite.ps1`、`run-pi-bwrap.sh` | 啟動背景服務並進入 `bwrap` 隔離沙盒 |
| `pi-lite/gateway-unix.mjs`、`web-tools.mjs` | 模型轉發、防 SSRF 上網／`git_clone` 代理與 Pi 工具擴充 |
| `pi-lite/verify-lite-isolation.mjs` | 沙盒隔離、SSRF 封鎖與工具自動化測試 |

## 4. 標準驗證流程

修改 `pi-lite/` 或啟動腳本後，請執行以下驗證並確認輸出 `ALL_LITE_SANDBOX_CHECKS_PASSED`：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\pi-lite\Start-Pi-Lite.ps1 -Verify
```
