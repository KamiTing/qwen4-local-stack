# Basalt 0.7.3 實驗後端

獨立解壓 [Basalt 0.7.3 Windows x64](https://github.com/jesdga95/basalt/releases/tag/v0.7.3)，依 [後端安裝步驟](../../../AGENT.md#4-選擇文字後端) 在該目錄建立 `.venv312` 及安裝版本相符的 requirements。若需要 V2，照 [套用方式](../../../backends/basalt/0.7.1/README.md) 改用本目錄的 `sampler-v2.patch` 與 0.7.3 副本。不要套用 0.7.1 的檔案。

準備支援所選草稿模式的模型包。尤其 DMTP 需要相容的草稿資料，請勿只改檔名。確認日常後端已釋放 GPU。以下以使用者自備的模型路徑為例。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\experiments\basalt\0.7.3\Start-Lab.ps1 -BasaltDir .\third_party\basalt-073 -Model .\models\experiment.basalt -Mode mtp -Plan
```

確認輸出設定後移除 `-Plan`，保留前景視窗。`-Mode` 可選 `mtp`、`dflash2` 或 `dmtp`。`-Context` 可設 65536 或 131072。另一個終端在 .env 使用 `PROFILE=lab`、`QWEN4_BACKEND=external`、`LLAMA_PORT=11443`，讓 `QWEN4_CTX_SIZE` 與實驗後端一致。避免直接修改原本的日常設定，先保留 .env 副本於倉庫外。

依序跑 `-CheckModel`、`-CheckBridge`。比較時固定同一組輸入與評分條件，分開記錄首字延遲、生成速率、顯存、RAM 和答案正確性。離開 Pi 後再用 Ctrl+C 停止該前景程序，確認埠釋放才切換模式。
