# LangFix V4

[yi-sudo 的 LangFix](https://github.com/yi-sudo/qwen4-langfix-basalt/tree/bb2d735a5d9b596cdf27711c9502deed9de9c26d) 使用語言探針和信心閘門，目標是減少繁簡或跨語言混字。效果會隨輸入變動。

- [Recommended](recommended.md) 已包含支援 LangFix 的引擎與固定版本 `langfix.bin`。
- 要自行編譯或檢閱 CUDA 變更，依 [完整步驟](recommended.md#從原始碼編譯) 取得固定的原始碼，套用 [0.9.0 專用補丁](../backends/basalt/0.9.0/langfix-v4-090.patch)。如只需要 LangFix，可在手動流程中略過 Sampler 補丁。
- 手動安裝時在 `.env` 將 `BASALT_DIR`、`BASALT_PY312_SCRIPTS` 指向這份建置，並設 `BASALT_LANGFIX=./third_party/manual-basalt/langfix.bin`。保留原本安裝。未套用原生補丁的 Basalt 無法單靠環境變數新增此功能。

[第三方來源](../THIRD_PARTY.md) · [驗收](recommended.md#驗證和回復)

手動使用 0.7.1 時請用該版原有補丁。兩版的輸出層和記憶體配置不同，不能混用。
