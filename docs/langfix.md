# （選用）啟用 `qwen4-langfix` 修正繁中混簡／多語混字

Qwen4-35B-A3B 在繁體中文或日／韓／歐語回覆時偶爾會夾雜簡體字。要嘗試改善這個情況，可套用 [yi-sudo/qwen4-langfix-basalt](https://github.com/yi-sudo/qwen4-langfix-basalt)（v4，30 語言＋信心閘門）自行編譯 `basalt.exe`：

1. 下載 `jesdga95/basalt`（`v0.7.1`）與 `yi-sudo/qwen4-langfix-basalt`，套用 `langfix.patch`並以 VS 2022 + CUDA 13 僅編譯 `qwen4exp`：
   ```cmd
   git clone --depth 1 --branch v0.7.1 https://github.com/jesdga95/basalt.git third_party\basalt-src
   git clone --depth 1 https://github.com/yi-sudo/qwen4-langfix-basalt.git third_party\qwen4-langfix-basalt
   cd third_party\basalt-src
   git apply ..\qwen4-langfix-basalt\langfix.patch
   cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF -DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_MODELS=qwen4exp
   cmake --build build --target basalt --parallel
   ```
2. 將編好的 `third_party\basalt-src\bin\basalt.exe` 先在獨立副本試用，再放到 `.\third_party\basalt\bin\basalt.exe`（請先備份原版為 `basalt.official.exe`），並複製 `langfix.bin` 至 `.\third_party\basalt\langfix.bin`。
3. 在 `.env` 取消下列設定的註解。
   ```ini
   BASALT_LANGFIX=./third_party/basalt/langfix.bin
   ```
   `Start-Basalt-128K.ps1` 會自動載入該檔案。

---
