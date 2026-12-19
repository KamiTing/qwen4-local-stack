# Qwen Image 2.1 模型與工作流選配

**預覽功能**　這版安裝整合與四套工作流尚未進行端到端生圖驗證。首次使用建議先加 `-Plan` 查看下載範圍，保留原本可用的環境。

使用 [main 安裝包](https://github.com/KamiTing/qwen4-local-stack/archive/refs/heads/main.zip) 的 `Install-Recommended.cmd`。基礎 Recommended 仍只開啟終端顯圖與看圖推理。生圖、剪貼簿及成人向 LoRA 各自選用。下列命令從倉庫根目錄的 PowerShell 執行。

## 選擇安裝方式

| 目標 | 命令 |
|---|---|
| 已有 Recommended，補裝 ComfyUI、模型及四套工作流 | `.\Install-Recommended.cmd -UseSettings -WithImagePack` |
| 沿用現有 ComfyUI | `.\Install-Recommended.cmd -UseSettings -WithImagePack -ComfyUIDir 'D:\AI\ComfyUI'` |
| 全新安裝文字與生圖環境 | `.\Install-Recommended.cmd -WithImagePack` |
| 既有環境加裝全部 7 個 LoRA | `.\Install-Recommended.cmd -UseSettings -WithImagePack -WithAdultLoras` |
| 只下載另一套 sd-cli 的權重 | `.\Install-Recommended.cmd -UseSettings -WithSdWeights` |

先看計畫可在命令最後加 `-Plan`。全新安裝若已有 Basalt 模型，另加 `-ModelPath 'D:\Models\Qwen4-35B-A3B-Uncensored-NVFP4.basalt'`，避免另下載約 43 GiB。已有文字環境請保留 `-UseSettings`。如使用外部 ComfyUI，每次安裝模型包都要給相同的 `-ComfyUIDir`，指到有 `main.py` 和 `models` 的目錄，勿指到 `models` 本身。未指定時會安裝或沿用倉庫管理的 NVIDIA 免安裝版。只想接 API 且不處理模型檔，仍可使用 `-WithComfyUI`。

- 模型包約 **17.94 GB**。另外預留免安裝版約 2.06 GB 下載與 12 GiB 解壓空間。成人向加裝約 0.89 GB。相同檔案先核對 SHA-256，已符合者沿用，內容不同時停止。下載斷線可保留 `.part` 後重試。雜湊錯誤請另存有問題的檔案再重試。
- 來源、固定修訂、位元組數與 SHA-256 記在 [image-pack.lock.json](../config/image-pack.lock.json)。模型與 LoRA 由各自上游提供，請先確認授權及使用條件。倉庫不散布權重、私人圖片、帳號或生成紀錄。
- `IMAGE_PACK_OK` 會列出產生的配方目錄。設定檔有改動先備份 `config/recommended.local.env`，再啟用 `image`、設 `IMAGE_ENGINE=comfy` 與 `IMAGE_RECIPE`。首次切換到 ComfyUI 預設 `IMAGE_SWAP=0`。僅在獨佔兩個後端時依 [顯存切換說明](recommended.md#recommended-與-comfyui) 啟用。安裝器不會啟動模型、生圖或調整現有 GPU 工作。

## 模型和 LoRA

基礎檔案取自 [Comfy-Org/Qwen-Image-2.1](https://huggingface.co/Comfy-Org/Qwen-Image-2.1/tree/aacf31a6d48e707f352ecba714cee0680da3479b)。相對位置從 ComfyUI 的 `models` 計算。

| 功能 | 檔案 |
|---|---|
| INT8 ConvRot 主模型 | `diffusion_models/qwen_image_2.1_int8_convrot.safetensors` |
| Qwen3-VL 8B 文字編碼器 | `text_encoders/qwen3vl_8b_int8_convrot.safetensors` |
| BF16 VAE | `vae/qwen_image_2.1_vae_bf16.safetensors` |

所有 LoRA 放在 `models/loras`。前 3 個包含於模型包。後 4 個只在明確加上 `-WithAdultLoras` 時下載並加入可用清單，任何預設工作流都不會自動套用它們。

| 選項 | 別名 | 本機檔名 | 來源 |
|---|---|---|---|
| 一般 | `turbo` | `p_q_image_2.1_5_steps_v0.1_comfyui_bf16.safetensors` | [Comfy-Org](https://huggingface.co/Comfy-Org/Qwen-Image-2.1/tree/main/loras) |
| 一般 | `pose11` | `VNCCS_QI2_PoseStudioV1.1.safetensors` | [MIUProject](https://huggingface.co/MIUProject/VNCCS_PoseStudio_QI2.1) |
| 一般 | `pose3` | `VNCCS_QI2_PoseStudioV3.safetensors` | [MIUProject](https://huggingface.co/MIUProject/VNCCS_PoseStudio_QI2.1) |
| 成人向 | `posture` | `nsfw-posture-v3.safetensors` | [Civitai 3388118](https://civitai.com/models/2988215?modelVersionId=3388118) |
| 成人向 | `fine` | `qwen2_1-femaledVaginus-nsfw-v1_3-fine_L22-31.safetensors` | [Civitai 3388157](https://civitai.com/models/2986844?modelVersionId=3388157) |
| 成人向 | `edit-addon` | `qwen21-nsfw-image-edit.safetensors` | [RunningHubAI](https://huggingface.co/RunningHubAI/rh-qwen-image-2.1-aio-nsfw-lora) |
| 成人向 | `alpacas` | `thesealpacas-nsfw-v2.safetensors` | [Civitai 3357315](https://civitai.com/models/2958918?modelVersionId=3357315) |

若上游要求登入、同意條款或限制下載，請自行在上表的原站取得相同版本，依表中本機檔名存放後重跑。安裝器不讀取瀏覽器登入狀態，也不將金鑰寫進設定檔。若只想移除成人向別名，使用原安裝目錄重跑 `-WithImagePack` 並省略 `-WithAdultLoras`，現有檔案會保留。要完全移除請另行管理 ComfyUI 的模型目錄。

## 啟動與使用

1. 先開自己的 ComfyUI 或在 `third_party\recommended-v3\comfy-0.49.0\ComfyUI_windows_portable` 開啟 `run_nvidia_gpu.bat`。若安裝時已在運作，重新整理模型清單或重開 ComfyUI。服務使用本機 `127.0.0.1:8188`。
2. 開 `Start-Recommended.cmd`。例如「請用 generate_image 的 turbo 工作流，生成一張日光下的青瓷茶壺，背景是木桌，512 × 512，seed 42」。在工作區 `outputs/images` 找 PNG。ComfyUI 的 output 也會留一份。
3. Pi 可按下表指定 `workflow`。未選時，純文字用 turbo，給一張圖用 edit，兩張圖用 pose。可透過 `negative_prompt`、`steps`（4–50）、`loras`（別名陣列，依序取代預設，空陣列停用）、`lora_strength`（共用 0–2，預設 1）調整。採用 Euler、simple、CFG 1 與 denoise 1。

| 工作流 | 預設 | 輸入 |
|---|---|---|
| `standard` | 28 步，不套 LoRA | 文字 |
| `turbo` | 5 步，Turbo | 文字 |
| `edit` | 28 步，INT8 快取 | `input_image` |
| `pose` | 28 步，PoseStudio V3、INT8 快取 | `input_image` 主圖及 `pose_image` 姿勢參考 |

編輯時只選有權使用的素材。Pi 僅從 `/workspace/projects`、`/workspace/outputs/images` 讀取 PNG、JPEG 或 WebP，每張最多 12 MiB。傳送圖片內容給本機 ComfyUI 後，**ComfyUI 的 input 目錄也會保存隨機檔名的副本**。這不需要剪貼簿權限。編輯解析度會受參考圖比例影響。

`third_party/recommended-v3/image-pack/<識別碼>/` 含 `recipe.json` 與四個 `*.api.json`。這些是 ComfyUI API 節點圖。若自行向 `/prompt` 提交，請將節點圖放入請求的 `prompt` 欄位，先替換示例文字及 `input.png`、`pose.png`。Pi 透過同一份 [工作流程式](../scripts/image/comfy.py) 動態產生請求。需要 `TextEncodeQwenImage21`，編輯另需 `QwenImage21Cache`。缺少節點或權重會在卸載文字模型前回報。

## 另一套 sd-cli 權重

`-WithSdWeights` 約 13.60 GB，下載 [Unsloth Q8_0](https://huggingface.co/unsloth/Qwen-Image-2.1-Turbo-GGUF)、[AtomicChat AD-Q4_K](https://huggingface.co/AtomicChat/Qwen-Image-2.1-Turbo-Uncensored-GGUF) 與共用 VAE 到倉庫的 `models/image/qwen-image-2.1`。可與模型包一起指定。這是獨立的權重選項，不會更改 ComfyUI 的模型、啟用圖片權限或切換引擎。需另備 [sd-cli](addons.md)。
