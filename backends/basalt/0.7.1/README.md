# Basalt 0.7.1 選配補丁

[Recommended](../../../docs/recommended.md) 已自動套用此補丁。以下操作只適用於手動安裝。

Adaptive Reasoning Sampler V2 只在 Qwen4 的 xhigh 思考流程偵測重複並介入，含正文開頭的重試保護。它不保證答對、完整或一定跳出循環。其他思考層級仍可用。只在乾淨的 0.7.1 Windows 套件副本測試，先退出所在後端，保存原安裝與設定。

從本倉根目錄執行，將 `$target` 指向獨立副本，確認它直接包含 `serve/service.py` 等檔案。

```powershell
$target = (Resolve-Path .\third_party\basalt).Path
$patch = (Resolve-Path .\backends\basalt\0.7.1\sampler-v2.patch).Path
$env:GIT_CEILING_DIRECTORIES=Split-Path $target -Parent
git -C $target apply --no-index --check $patch
if ($LASTEXITCODE) { throw 'Different version or already patched' }
git -C $target apply --no-index $patch
if ($LASTEXITCODE -or !(Test-Path "$target\serve\reasoning_sampler.py")) { throw 'Patch failed' }
& "$target\.venv312\Scripts\python.exe" -m compileall -q "$target\serve"
```

若 `third_party` 在 Git 工作樹下且 Git 報告跳過檔案，請先在倉庫外的獨立解壓目錄操作。確認 `serve/reasoning_sampler.py` 出現後，才把 .env 的 `BASALT_DIR` 及 `BASALT_PY312_SCRIPTS` 指向這份副本。重啟後以相同輸入、相同生成預算比對 off 與 xhigh。保留未套用補丁的副本，復原時改回原路徑。不要把這份補丁套到 0.7.3。

[返回安裝指南](../../../AGENT.md) · [LangFix 選配](../../../docs/langfix.md)
