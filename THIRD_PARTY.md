# 第三方元件

主倉沿用 [MIT 授權](LICENSE)。下列工具和資料的上游授權另計。安裝前檢視來源及使用限制，尤其是模型、資料與第三方節點。

- [Pi 1.8.0](https://www.npmjs.com/package/@earendil-works/pi-coding-agent/v/1.8.0)、[Node.js 22](https://nodejs.org/dist/latest-v22.x/)、[Bubblewrap](https://github.com/containers/bubblewrap)、[ripgrep](https://github.com/BurntSushi/ripgrep)、[fd](https://github.com/sharkdp/fd) 分別由安裝器、系統套件或使用者提供。
- [Basalt](https://github.com/jesdga95/basalt) 的兩份變更檔分別以 v0.7.1 與 v0.7.3 原始碼製作。上游 MIT 聲明隨附於 [0.7.1](backends/basalt/0.7.1/LICENSE.basalt.txt) 和 [0.7.3](experiments/basalt/0.7.3/LICENSE.basalt.txt)。[LangFix](https://github.com/yi-sudo/qwen4-langfix-basalt) 另行取得。
- [llama.cpp 與模型版本](patches/UPSTREAM_REFS.md) 及 [GGUF 清單](scripts/model/source.json) 供相容建置核對。各權重的來源與許可請看對應模型卡。
- [Rio](https://github.com/raphamorim/rio)、[Playwright](https://playwright.dev/)、[ComfyUI](https://github.com/Comfy-Org/ComfyUI) 與 [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) 為選配。外部工具包的來源與 SHA-256 記錄在 [static-tools.lock](addons/static-analysis/static-tools.lock)。
- 倉庫不包含模型、LoRA 權重、使用者圖片、私有 Skills 或下載快取。
