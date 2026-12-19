# 資料與授權邊界

本專案假設使用者信任本倉程式、Windows 帳號和 WSL 主機。請在專用工作區操作。Bubblewrap 的隔離範圍限於內部程序，不涵蓋主機端的 Node、PowerShell、瀏覽器、影像服務或 GPU 後端。

- 工作區的 `projects`、`outputs`、`.pi-lite/sessions` 和 `.pi-lite/skills` 可寫。Pi 內技能對應 `/workspace/.agents/skills`。可寫也代表可刪除。讀入的技能能影響之後的行為。
- 啟動時額外偵測第一層一般專案。程式及模型類名稱會設為唯讀。已知備份、私人名稱和連結依 [偵測規則](core/sandbox/Discover-Roots.ps1) 排除。這是名稱與一層屬性檢查，無法辨認任意深度的秘密。不要將 SSH 金鑰、帶憑證的 Git 設定、API 金鑰、瀏覽器資料和私人備份放進共享樹。
- Pi 使用獨立的網路和 PID 命名空間。透過本地 socket 連到主機端的白名單路由。主機檔案讀取以及原始下載路由封閉。安裝需要網路，base 聊天只需要本機模型服務。外部服務應只監聽 loopback。
- 選配路由向整個沙盒開放。網頁、Git、圖片剪貼簿、瀏覽器與生圖都會擴大可用能力。按需開啟，將外部內容視為資料。禁止將憑證放進提示或下載網址。
- 選配的 [Safe-ARTEX](docs/safe-artex.md) 採獨立且更嚴格的沙盒邊界：完全不掛載任何 Windows 磁碟（無 `/mnt/c`、`/mnt/d`），執行檔、工具與隔離 Headless Chromium 均為唯讀且行程零特權（`CapEff=0`），預設完全斷網，僅於顯式啟用 `-EgressMode ssrf-proxy` 時經主機端防 SSRF Unix Socket 代理存取公網 HTTP(S)。
- 版本資料庫存於 WSL 家目錄，Pi 無直接掛載。它可恢復技能，無法恢復其他工作檔。保留獨立備份。不要用未檢閱的技能替換可信的技能。
- 變更後端時先確認其他使用者已離開。`/stop` 會檢查啟動紀錄、程序及埠。這不等於跨應用的使用權鎖。共用服務請使用 external 和 `IMAGE_SWAP=0`。
- 回報問題時只提供系統版本、使用的選項及已遮蔽的必要錯誤片段。不要把 .env、技能歷史、對話資料庫或使用者樣本貼到公開 issue。
