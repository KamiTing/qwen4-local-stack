# AGENT.md — Qwen4 MTP 192K Stack 協作指南

本文件供接手或協助本專案的 AI Agent 快速理解架構、不可破壞的隔離規則與標準建置／驗證流程。

## 1. 專案目標與架構

本倉庫僅保留並維護 **Qwen4-35B-A3B-Uncensored MTP 192K** 單一推論架構與 **Pi 1.8.0 Docker 隔離沙盒**：

- **推理後端**：自編 `llama-server`（`ggml-org/llama.cpp@2ed8d09` + `patches/llama-cpp-qwen4-loop.patch`），由 `scripts/Start-Llama-192K.ps1` 啟動於 `127.0.0.1:${LLAMA_PORT:-11441}`，模型別名為 `qwen4-mtp:192k`（`196,608` context、`KV cache q8_0`、`QWEN4_LOOP_K=1`、MTP draft + 選用 `mmproj`）。
- **Pi 沙盒**：`pi-docker/compose.yaml` 啟動 `gateway`（雙網卡：`isolated` + `model-access`）與 `pi`（僅 `isolated` 內部網路，無直連外網、根檔案系統唯讀、UID 1000、`cap_drop: ALL`）。
- **受控工具**：`pi-docker/web-tools.mjs` 透過 `gateway.mjs` 提供 `web_search`（Bing RSS + Wikipedia 備援）、`web_fetch`（含嚴格 SSRF 過濾）與選用的本機生圖轉發（`scripts/image/image_bridge.py`，埠 `11445`）。

## 2. 不可違反的硬性規則（Invariants）

1. **通用性與可移植性**
   - **禁止**在任何腳本或設定檔寫死個人絕對路徑（例如 `C:\Users\...` 或固定磁碟目錄）；所有路徑一律透過 `.env` / 環境變數或相對於 repo 根目錄解析。
   - **禁止**把大型權重（`*.gguf`、`*.safetensors`）、編譯產物、`.env`、個人對話紀錄（`.pi-docker/sessions/`）、生成圖片或任何 API Token 提交至 Git。
2. **維持 Pi 沙盒安全隔離**
   - `pi` 容器必須保持在 `isolated`（`internal: true`）網路，**禁止**改為直連外網或掛載 `/var/run/docker.sock`。
   - 修改 `pi-docker/gateway.mjs` 時，必須保留 `/web/fetch` 的 **SSRF 防護**（拒絕非 HTTP(S)、`localhost`、`host.docker.internal`、`gateway`、RFC 1918 私網、link-local、loopback 及每個 redirect 目標）。
3. **檔案格式與 Docker 白名單**
   - 所有 `.sh` 檔（特別是 `pi-docker/entrypoint.sh`）必須保持 **LF** 換行（已由 `.gitattributes` 約束）。
   - 新增檔案至 `pi-docker/` 且需打包進映像時，必須同步加入 `pi-docker/Dockerfile` 與 `pi-docker/.dockerignore`（白名單模式）。
4. **顯存管理**
   - `scripts/image/image_bridge.py` 生圖前會先呼叫 `Start-Llama-192K.ps1 -Stop` 釋放 VRAM，完成後自動恢復 `llama-server`；勿同時常駐兩個大型模型於 GPU。

## 3. 關鍵檔案一覽

| 檔案 | 職責 |
|---|---|
| `.env.example` | 所有路徑、`CUDA_ARCH`、GPU offload 與選用生圖設定範本 |
| `patches/llama-cpp-qwen4-loop.patch` | 套用於 `llama.cpp@2ed8d09` 的 Qwen4 Loop/PPL 修改 |
| `scripts/build-llama-cpp.cmd` | 自動 clone、套用 patch 並編譯 `llama-server` / `llama-quantize` |
| `scripts/Start-Llama-192K.ps1` | 啟停 `qwen4-mtp:192k` 推論服務 |
| `scripts/model/download_qwen4.py` | 斷點續傳下載主模型 GGUF（含 SHA-256 校驗）與 mmproj |
| `scripts/mtp/fetch_mtp.py`、`build_mtp_gguf.py` | 擷取並組裝 MTP draft GGUF |
| `pi-docker/gateway.mjs`、`web-tools.mjs` | 模型轉發、受控上網代理與 Pi 工具擴充 |
| `pi-docker/verify-isolation.mjs` | 沙盒隔離、SSRF 封鎖與上網工具自動化測試 |

## 4. 標準驗證流程

修改 `pi-docker/` 或啟動腳本後，請執行以下驗證並確認全數通過：

```powershell
docker compose -f .\pi-docker\compose.yaml build
docker compose -f .\pi-docker\compose.yaml up -d --force-recreate --wait gateway
docker compose -f .\pi-docker\compose.yaml run --rm --no-deps -T --entrypoint node pi /workspace/pi-docker/verify-isolation.mjs
```
