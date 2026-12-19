# llama.cpp 相容後端

在 Windows 安裝 Git、CMake、Ninja、對應顯示卡的 CUDA Toolkit 及 Visual Studio 2022 Build Tools 的 C++ 桌面工作負載。從倉庫根目錄執行。請先確認可用磁碟空間，並徵得使用者同意後才下載大型權重。`.env` 設 `QWEN4_BACKEND=llamacpp`，編譯用的 CUDA_ARCH 要在 PowerShell 指定。

執行建置腳本（會自動 clone `ggml-org/llama.cpp@2ed8d09`、套用 `patches/llama-cpp-qwen4-loop.patch` 並編譯 `llama-server`、`llama-quantize`、`llama-cli`）：

```powershell
# 若非 RTX 50 系列，先指定 CUDA_ARCH（例如 RTX 40 系列為 89）
$env:CUDA_ARCH='89'
.\scripts\build-llama-cpp.cmd
```

完成後會在 `third_party\llama.cpp\build\bin\` 產生 `llama-server.exe` 與 `llama-quantize.exe`。

---

## 下載主模型 GGUF（與選用視覺 mmproj）

```powershell
# 下載主模型 Q4_K_M (~36 GB，含斷點續傳與 SHA-256 校驗) 與 BF16 mmproj (~900 MB)
python .\scripts\model\download_qwen4.py --out .\models --with-mmproj
```

- 模型來源：`OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF`（revision `81a0b3d826fcfb27cdc3a04ee91df94218a451d7`，完整 metadata 與 SHA-256 見 `scripts/model/source.json`）。

---

## 取得或自建 MTP 128K Draft 模型（Q4_K_M，僅 `llama.cpp` 後端需要）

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


確認主模型、draft 及選用 mmproj 的相對路徑與 `.env` 相符。回到 [安裝指南](../AGENT.md) 完成驗證。啟動用 `Start-Pi.cmd`，只需測試後端則執行 `.\scripts\Start-Llama-128K.ps1`。先離開所有用戶端，再以相同指令加 `-Stop` 停止本倉啟動的服務。
