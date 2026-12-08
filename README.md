# Qwen4-35B-A3B MTP 128K + Pi Lite 隔離沙盒（WSL2 + bwrap，免 Docker）

一套可從零重現的本機 **Qwen4-35B-A3B-Uncensored 128K** 推論與代理環境，支援雙後端切換：

- **推薦主力（RTX 50 系列 Blackwell）：Basalt 128K + MTP（NVFP4）**：支援 **131,072 tokens（128K）** 上下文、`--kv int8`、`--vision dynamic`（平時 0 VRAM）、內建 MTP 與 DFlash2 草稿頭；在 12 GB RTX 5070 Ti 筆電＋32 GB RAM 上實測繁中 `thinking high` 達 **`127–133 tok/s`**（比 `llama.cpp` 快約 3 倍）。
- **相容後端（RTX 30/40 系列）：自訂 `llama.cpp` Patch（MTP + Loop 推論）**：支援 128K `q8_0` KV、Flash Attention、MTP Draft 加速（繁中 `thinking high` 約 `44 tok/s`）與視覺輸入（`mmproj`）。
- **Pi Lite 輕量安全沙盒（WSL2 + `bwrap`，免 Docker）**：不需安裝 Docker Desktop；透過 `bwrap --unshare-net --unshare-pid` 完全斷直連外網、根目錄唯讀、隱藏宿主個人目錄，並經由 Unix Socket 橋接 `gateway-unix.mjs` 提供受控模型轉發、防 SSRF 的 `web_search` / `web_fetch`、`git_clone`（限 HTTPS、禁用 hooks、鎖定 workspace）與本機生圖工具，0.5 秒啟動且大幅節省 RAM。

> 本倉庫不含任何大型權重檔（`*.basalt`、`*.gguf`、`*.safetensors`）或編譯產物，所有檔案均可透過下列步驟從公開來源下載與建置。

---

## 系統需求

- **作業系統**：Windows 10/11（PowerShell 5.1+）
- **硬體建議**：NVIDIA GPU（CUDA）、建議 12 GB+ VRAM 與 32 GB+ 系統 RAM（可透過 `.env` 調整 `BASALT_RESIDENT_BUDGET_GIB` 或 `QWEN4_N_CPU_MOE`）
- **工具**：
  - WSL2（Ubuntu）與 `bubblewrap`（`sudo apt install -y bubblewrap`）
  - Node.js（Windows 端，供 WSL→Windows loopback 橋接 `win-tcp-pipe.cjs` 使用）
  - Python 3.12+（Basalt 前端；可用 `uv venv --python 3.12` 建立）
  - *(僅編譯 `llama.cpp` / `stable-diffusion.cpp` 時需要)* Git、CMake、Ninja、Visual Studio 2022 Build Tools（C++ 桌面開發）、CUDA Toolkit

---

## 從零開始建置步驟

### 步驟 1：Clone 並建立設定檔

```powershell
git clone <your-repo-url> qwen4-local-stack
cd qwen4-local-stack
copy .env.example .env
```

打開 `.env`，依你的環境調整：
- `CUDA_ARCH`：改成你的 GPU Compute Capability（例如 RTX 4090 填 `89`，RTX 5090 填 `120`）。
- `WORKSPACE_DIR`：要掛載給 Pi 作為 `/workspace` 的宿主目錄（預設 `.` 即本倉庫根目錄）。
- `QWEN4_N_CPU_MOE`：放在 CPU 的 MoE 層數（VRAM 越大可調越小以加速；12 GB VRAM 實測穩跑預設值 `32`，若顯存更緊可調高至 `34`）。
- 投機解碼預設採 `--spec-type draft-mtp --spec-draft-n-max 1` 搭配 `q8_0` KV Cache（實測在繁中 `thinking high` 場景達 `44+ tok/s`，明顯優於 `n_max=2/3` 與 DFlash2）。

---

### 步驟 2A（推薦：RTX 50 系列 Blackwell）：安裝 Basalt 128K + MTP（免編譯）

需求：NVIDIA RTX 50 系列（`sm_120`）、CUDA 13 驅動與工具包、32 GB+ 系統 RAM。

1. 下載官方預編譯 Windows 版 `basalt-v0.7.1-windows-x64.zip`（[jesdga95/basalt releases](https://github.com/jesdga95/basalt/releases)）並解壓至 `.\third_party\basalt\`。
2. 建立獨立 Python 3.12 虛擬環境（Basalt 前端要求 Python 3.12+）：
   ```powershell
   uv venv --python 3.12 .\third_party\basalt\.venv312 --seed
   .\third_party\basalt\.venv312\Scripts\pip.exe install -r .\third_party\basalt\requirements.txt
   ```
3. 下載 `Qwen4-35B-A3B-Uncensored-NVFP4.basalt`（43.0 GiB，內建無審查 NVFP4 主模型＋MTP＋DFlash2＋Vision；LFS SHA-256：`262909db6ae9f1208f942e2c5342b33df2d0e342db55619a126bbf47b1d2165c`）：
   ```powershell
   hf download aurel92/Qwen4-35B-A3B-Uncensored-Basalt Qwen4-35B-A3B-Uncensored-NVFP4.basalt --local-dir .\models
   ```
4. 確認 `.env` 為 `QWEN4_BACKEND=basalt`、`QWEN4_CTX_SIZE=131072`、`BASALT_DRAFTER=mtp`、`BASALT_RESIDENT_BUDGET_GIB=9`（12 GB VRAM＋32 GB RAM 實測黃金設定：`checkpoint-pool-mib: 256`、`ram-reserve-mib: 256`、`conversation-cache-mib: 0`，繁中 `thinking high` 達 **`127–133 tok/s`**、114K 滿載＋1080p 讀圖 **`107.8 tok/s`**、常態剩 `8 GB` RAM），單獨啟停指令：
   ```powershell
   .\scripts\Start-Basalt-128K.ps1          # 啟動
   .\scripts\Start-Basalt-128K.ps1 -Stop    # 停止
   ```
   完成後可直接跳到 **步驟 5** 啟動 Pi Lite 輕量沙盒！

#### （選用）啟用 `qwen4-langfix` 修正繁中混簡／多語混字

Qwen4-35B-A3B 在繁體中文或日／韓／歐語回覆時偶爾會夾雜簡體字。若想根治此問題（不改動 `.basalt` 權重、僅佔 **`28.7 MiB` VRAM**、MTP 實測維持 **`117–129 tok/s`** 幾乎無降速），可套用 [yi-sudo/qwen4-langfix-basalt](https://github.com/yi-sudo/qwen4-langfix-basalt)（v4，30 語言＋信心閘門）自行編譯 `basalt.exe`：

1. 下載 `jesdga95/basalt`（`v0.7.1`）與 `yi-sudo/qwen4-langfix-basalt`，套用 `langfix.patch`（0 衝突）並以 VS 2022 + CUDA 13 僅編譯 `qwen4exp`：
   ```cmd
   git clone --depth 1 --branch v0.7.1 https://github.com/jesdga95/basalt.git third_party\basalt-src
   git clone --depth 1 https://github.com/yi-sudo/qwen4-langfix-basalt.git third_party\qwen4-langfix-basalt
   cd third_party\basalt-src
   git apply ..\qwen4-langfix-basalt\langfix.patch
   cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF -DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_MODELS=qwen4exp
   cmake --build build --target basalt --parallel
   ```
2. 將編好的 `third_party\basalt-src\bin\basalt.exe` 覆蓋至 `.\third_party\basalt\bin\basalt.exe`（建議先備份原版為 `basalt.official.exe`），並複製 `langfix.bin` 至 `.\third_party\basalt\langfix.bin`。
3. 在 `.env` 取消註解：
   ```ini
   BASALT_LANGFIX=./third_party/basalt/langfix.bin
   ```
   `Start-Basalt-128K.ps1` 會自動載入該檔案（未設定時與官方版位元組級一致）。

---

### 步驟 2B（備用：RTX 30/40 系列）：編譯已套用 Patch 的 `llama.cpp`（`.env` 設 `QWEN4_BACKEND=llamacpp`）

執行建置腳本（會自動 clone `ggml-org/llama.cpp@2ed8d09`、套用 `patches/llama-cpp-qwen4-loop.patch` 並編譯 `llama-server`、`llama-quantize`、`llama-cli`）：

```powershell
# 若非 RTX 50 系列，先指定 CUDA_ARCH（例如 RTX 40 系列為 89）
set CUDA_ARCH=89
.\scripts\build-llama-cpp.cmd
```

完成後會在 `third_party\llama.cpp\build\bin\` 產生 `llama-server.exe` 與 `llama-quantize.exe`。

---

### 步驟 3：下載主模型 GGUF（與選用視覺 mmproj）

```powershell
# 下載主模型 Q4_K_M (~36 GB，含斷點續傳與 SHA-256 校驗) 與 BF16 mmproj (~900 MB)
python .\scripts\model\download_qwen4.py --out .\models --with-mmproj
```

- 模型來源：`OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF`（revision `81a0b3d826fcfb27cdc3a04ee91df94218a451d7`，完整 metadata 與 SHA-256 見 `scripts/model/source.json`）。

---

### 步驟 4：取得或自建 MTP 128K Draft 模型（Q4_K_M，僅 `llama.cpp` 後端需要）

> **快速選項**：同一個上游倉庫 `OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF`（revision `81a0b3d826fcfb27cdc3a04ee91df94218a451d7`）已提供預先封裝的 MTP GGUF，可直接下載並在 `.env` 設 `QWEN4_MTP_DRAFT_GGUF=./models/mtp-Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf`：
> ```powershell
> hf download OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF mtp-Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf --revision 81a0b3d826fcfb27cdc3a04ee91df94218a451d7 --local-dir .\models
> ```
> 若希望完全自行從權重分片重現，請執行以下三步：

1. 從 Hugging Face 分片僅下載 MTP 所需張量（約數 GB，不需下載完整 70GB BF16）：
   ```powershell
   python .\scripts\mtp\fetch_mtp.py --download --out .\models\mtp-raw
   ```
2. 組裝為獨立 BF16 MTP GGUF（需 `pip install numpy`）：
   ```powershell
   python .\scripts\mtp\build_mtp_gguf.py `
     --src-gguf .\models\Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf `
     --raw-dir .\models\mtp-raw `
     --dst-gguf .\models\Qwen4-35B-A3B-Uncensored-MTP-BF16.gguf
   ```
3. 使用剛剛編好的 `llama-quantize` 量化為 `Q4_K_M`（約 1.27 GB）：
   ```powershell
   .\third_party\llama.cpp\build\bin\llama-quantize.exe `
     .\models\Qwen4-35B-A3B-Uncensored-MTP-BF16.gguf `
     .\models\Qwen4-35B-A3B-Uncensored-MTP-Q4_K_M.gguf `
     Q4_K_M
   ```
   量化完成後可刪除暫存的 `.\models\mtp-raw` 與 `Qwen4-35B-A3B-Uncensored-MTP-BF16.gguf`。

---

### 步驟 5：安裝並啟動 Pi Lite 輕量沙盒（免 Docker，WSL2 + `bwrap`）

1. 在 WSL2 Ubuntu 中安裝 `bubblewrap`（一次 `sudo`），並於使用者空間安裝 Node `v22.23.5`、Pi `1.8.0`、`rg` 與 `fd`：
   ```powershell
   wsl -d Ubuntu -- sudo apt update && sudo apt install -y bubblewrap
   wsl -d Ubuntu -- bash ./pi-lite/setup-wsl-runtime.sh
   ```
   > **Ubuntu 24.04+ 注意事項**：若 AppArmor 限制了非特權 user namespace（`bwrap --unshare-net` 報權限錯誤），請為 `/usr/bin/bwrap` 建立 AppArmor profile，或在 WSL 中設定 `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`。
2. 啟動 128K 模型伺服器並進入 Pi Lite：
   ```powershell
   .\Start-Pi.cmd
   ```
3. **驗證 6 項隔離與上網工具**：
   ```powershell
   .\Start-Pi.cmd -Verify
   ```
   預期輸出 `ALL_LITE_SANDBOX_CHECKS_PASSED`（確認直連外網阻斷、`/mnt/c/Users` 不可見、`/usr` 唯讀、SSRF 阻斷 403、`web_search` 正常、Basalt 128K 回覆正常）。

---

### （選用）步驟 6：啟用本機生圖橋接

如果想讓 Pi 透過工具呼叫本機生圖（`Qwen-Image-2.1` 或 `Chroma1-HD`），生圖時會自動暫停 Basalt / `llama-server` 釋放顯存並在完成後恢復：

```powershell
# 1. 編譯 stable-diffusion.cpp
.\scripts\image\build-sd-cpp.cmd

# 2. 下載生圖模型（擇一或全下載）
python .\scripts\image\download_qwen_image21.py --out .\models\image\qwen-image-2.1
python .\scripts\image\download_chroma.py --out .\models\image\chroma

# 3. 在 .env 設定 ENABLE_IMAGE_BRIDGE=1，再啟動 Start-Pi.cmd
```

---

## 目錄結構

```text
.
├── .env.example                    # 本機路徑、CUDA_ARCH、GPU offload 參數範本
├── Start-Pi.cmd                    # Windows 雙擊入口
├── AGENT.md                        # AI Agent 協作與維護指南
├── patches/
│   ├── llama-cpp-qwen4-loop.patch  # llama.cpp (2ed8d09) Qwen4 Loop/PPL patch
│   └── UPSTREAM_REFS.md            # 上游倉庫與 commit 紀錄
├── pi-lite/
│   ├── setup-wsl-runtime.sh        # 在 WSL 安裝 Node 22、Pi 1.8.0、rg 與 fd
│   ├── Start-Pi-Lite.ps1           # 隱藏啟動背景推論／生圖服務並進入 bwrap 沙盒
│   ├── run-pi-bwrap.sh             # bwrap --unshare-net 隔離啟動腳本
│   ├── gateway-unix.mjs            # 128K 模型代理 + 防 SSRF 上網 / git_clone / 生圖轉發
│   ├── sock-bridge.mjs             # 沙盒內 Unix Socket 橋接器
│   ├── wsl-to-win-11441.mjs        # WSL→Windows 本機埠轉發（11441 / 11445）
│   ├── win-tcp-pipe.cjs            # Windows 端 TCP 管道
│   ├── web-tools.mjs               # Pi 擴充工具（web_search / web_fetch / git_clone / generate_image）
│   ├── models.json / settings.json # 128K 模型（5 檔 /think）與自動壓縮設定
│   └── verify-lite-isolation.mjs   # 6 項隔離與安全自動化驗證
└── scripts/
    ├── Start-Basalt-128K.ps1       # 啟停 Basalt NVFP4 128K + MTP（Blackwell 主力）
    ├── Start-Llama-128K.ps1        # 啟停 llama-server MTP 128K（RTX 30/40 相容備援）
    ├── build-llama-cpp.cmd         # 自動 clone + patch + 編譯 llama.cpp
    ├── model/
    │   ├── source.json             # 主模型 HF 來源與 SHA-256
    │   └── download_qwen4.py       # 斷點續傳下載主模型與 mmproj
    ├── mtp/
    │   ├── fetch_mtp.py            # 下載 MTP 張量
    │   └── build_mtp_gguf.py       # 組裝獨立 MTP GGUF
    └── image/
        ├── build-sd-cpp.cmd        # 編譯 stable-diffusion.cpp
        ├── download_qwen_image21.py
        ├── download_chroma.py
        └── image_bridge.py         # 本機生圖 HTTP 橋接服務
```
