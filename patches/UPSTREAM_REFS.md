# Upstream References

本倉庫不包含大型上游原始碼或編譯產物，而是以固定 commit 與 patch 的方式供使用者重現建置：

1. **llama.cpp（必要，提供 Qwen4 MTP 128K + Loop 推論）**
   - Upstream: `https://github.com/ggml-org/llama.cpp.git`
   - Base Commit: `2ed8d09`
   - Patch: `patches/llama-cpp-qwen4-loop.patch`
     - 修改：`src/models/models.h`、`src/models/qwen4exp.cpp`、`tools/perplexity/perplexity.cpp`
   - 建置腳本：`scripts/build-llama-cpp.cmd`（會自動 clone、checkout、套用 patch 並編譯）。

2. **stable-diffusion.cpp（選用，提供本機生圖橋接）**
   - Upstream: `https://github.com/leejet/stable-diffusion.cpp.git`
   - Base Commit: `825c96f`
   - 建置腳本：`scripts/image/build-sd-cpp.cmd`。
