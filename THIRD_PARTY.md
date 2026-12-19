# 第三方元件

[生圖模型與 LoRA 來源清單](docs/image-pack.md) 列出每個上游及成人向選配。安裝器按 [固定版本、大小與 SHA-256](config/image-pack.lock.json) 從原站取得檔案。權重與衍生作品的使用條件依各來源規定，本倉庫授權不涵蓋這些權重。

主倉沿用 [MIT 授權](LICENSE)。下列工具和資料的上游授權另計。安裝前檢視來源及使用限制，尤其是模型、資料與第三方節點。

- [Pi 1.8.0](https://www.npmjs.com/package/@earendil-works/pi-coding-agent/v/1.8.0)、[Node.js 22](https://nodejs.org/dist/latest-v22.x/)、[Bubblewrap](https://github.com/containers/bubblewrap)、[ripgrep](https://github.com/BurntSushi/ripgrep)、[fd](https://github.com/sharkdp/fd) 分別由安裝器、系統套件或使用者提供。
- [Basalt](https://github.com/jesdga95/basalt) 的變更檔分別以 v0.7.1、v0.7.3 和 [v0.9.0](backends/basalt/0.9.0/LICENSE.basalt.txt) 原始碼製作。上游 MIT 聲明隨附於 [0.7.1](backends/basalt/0.7.1/LICENSE.basalt.txt) 和 [0.7.3](experiments/basalt/0.7.3/LICENSE.basalt.txt)。[LangFix](https://github.com/yi-sudo/qwen4-langfix-basalt) 為獨立授權元件。
- [llama.cpp 與模型版本](patches/UPSTREAM_REFS.md) 及 [GGUF 清單](scripts/model/source.json) 供相容建置核對。各權重的來源與許可請看對應模型卡。
- Recommended 視需要從上游下載 [Rio 0.5.32](https://github.com/raphamorim/rio/releases/tag/v0.5.32)、[Sarasa Term TC 1.0.44](https://github.com/be5invis/Sarasa-Gothic/releases/tag/v1.0.44) 和合併設定用的 [tomlkit 0.13.3](https://pypi.org/project/tomlkit/0.13.3/)。[ComfyUI NVIDIA 免安裝版](https://github.com/Comfy-Org/ComfyUI/releases/tag/v0.49.0) 只在指定 `-InstallComfyUI` 時下載。來源與 SHA-256 見 [Recommended 鎖定檔](config/recommended.lock.json)，程式和字型不隨倉庫散布。
- [Playwright](https://playwright.dev/) 與 [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) 為選配。靜態分析工具包的來源與 SHA-256 記錄在 [static-tools.lock](addons/static-analysis/static-tools.lock)。
- 倉庫不包含模型、LoRA 權重、使用者圖片、私有 Skills 或下載快取。

## Recommended 發布包

- [Basalt v0.9.0](https://github.com/jesdga95/basalt/blob/e013a79b3a598630784c716f058a0db1185e9f2e/LICENSE) 採 MIT。引擎 ZIP 附 MIT 原文、第三方聲明、Apache 2.0 原文及 NOTICE。`basalt.exe` 為套用 LangFix 的社群建置，`basalt-vision.exe` 同樣以 v0.9.0 原始碼建置。LangFix V4 移植修改記錄見 [NOTICE](backends/basalt/0.9.0/NOTICE.txt)。
- [LangFix 補丁和探針](https://github.com/yi-sudo/qwen4-langfix-basalt/blob/bb2d735a5d9b596cdf27711c9502deed9de9c26d/LICENSE) 採 Apache 2.0。[原始探針專案](https://github.com/yi-sudo/qwen4-langfix)。獨立 ZIP 含未修改的 `langfix.bin`、授權原文和來源聲明。重新發布請保留相關聲明並依 [Apache 2.0 第四節](https://www.apache.org/licenses/LICENSE-2.0#redistribution) 標明修改。
- 發布包不含 [Qwen4 模型](https://huggingface.co/aurel92/Qwen4-35B-A3B-Uncensored-Basalt)、CUDA 工具包、驅動、cuBLAS DLL、Visual C++ 執行階段或 FFmpeg。從各上游取得並遵守各自條款。[版本、校驗值](config/recommended.lock.json) 與 [建置流程](docs/recommended.md) 可供核對。
