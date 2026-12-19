<p align="center"><img src="Docs/images/icon.png" width="128" alt="Daydeck 圖示"></p>
<h1 align="center">Daydeck</h1>
<p align="center">放在 Mac 旁邊那塊小螢幕上的工作面板。<br>任務、番茄鐘、行事曆、電腦狀態、音樂和影片，一眼看完。</p>
<p align="center"><b>繁體中文</b> · <a href="README.en.md">English</a></p>

![主頁](Docs/images/home.png)

<sub>介面有繁體中文和英文，跟著 macOS 的語言切換。截圖使用示範資料。實際執行時，卡片是 macOS 26 的 Liquid Glass。</sub>

## 可以做什麼

- **任務**：Notion 資料庫和 Apple 提醒事項排在一起，過期的在最上面。可直接新增、改日期、換狀態。
- **番茄鐘**：在任務上按一下就開始專注，結束後把日期和分鐘數寫回那一頁 Notion。時間到時畫面邊緣會柔和閃動。
- **多頁面**：主頁、專注、AI 工作、今日、控制台、影音，也可以自己新增。每頁有自己的排法。
- **像控制中心一樣排版**：長按卡片移動，拖角落改大小。每種卡片組合的排法都會記住。
- **影片**：播放本機檔案，或把 Dia 等 App 的視窗即時顯示在面板上。
- **21 張卡片**：行事曆、七天天氣預報、電腦狀態、裝置電量、媒體遙控、音量、世界時鐘、便條、每日清單、捷徑鍵、計時器、剪貼簿、相機鏡像、Codex 和 Claude Code 的用量與狀態等。
- **Claude Code 權限請求**：在面板上看完整內容，再決定允許或拒絕。
- **待機時變成大時鐘**，旁邊是天氣、重要日期倒數和下一個行程。

| 待機 | 今日 |
|---|---|
| ![待機](Docs/images/idle.png) | ![今日](Docs/images/today.png) |
| **專注** | **AI 工作** |
| ![專注](Docs/images/focus.png) | ![AI 工作](Docs/images/coding.png) |
| **權限請求** | **螢幕布局** |
| ![權限請求](Docs/images/permission.png) | ![螢幕布局](Docs/images/layout.png) |

## 安裝

從 [Releases](https://github.com/xujk0217/Daydeck/releases/latest) 下載 `Daydeck-*.zip`，解壓縮後把 `Daydeck.app` 放進「應用程式」，打開即可。下載版經過 Apple 公證，需要 Apple 晶片的 Mac 和 macOS 15 以上，Liquid Glass 需要 macOS 26。Agent 狀態卡片另外需要 Node.js 18 以上。

接了小於 1280 × 800 的副螢幕時，Daydeck 會自動在那裡全螢幕開啟。設計以 960 × 540 為準，其他尺寸可在「設定 → 螢幕布局」調整。

### 從原始碼建置

需要：

- macOS 15 以上（Liquid Glass 需要 macOS 26）
- 含 macOS 26 SDK 的 Xcode
- CMake（`brew install cmake`）
- Node.js 18 以上，只有 Agent 狀態卡片會用到

```sh
git clone https://github.com/xujk0217/Daydeck.git
cd Daydeck
bash Tools/setup-signing.sh
DAYDECK_SIGN_IDENTITY="Daydeck Local Signing" bash build.sh dist/Daydeck.zip
mkdir -p ~/Applications && ditto -x -k dist/Daydeck.zip ~/Applications
open ~/Applications/Daydeck.app
```

`setup-signing.sh` 會在登入鑰匙圈建立一張本機簽章憑證，讓 macOS 把每次更新都當成同一個 App，不會一直重新詢問行事曆和提醒事項的權限。跳過這一步也能建置，把第四行的 `DAYDECK_SIGN_IDENTITY=…` 拿掉即可。第一次簽章時，macOS 可能會要求輸入登入密碼。

**用 Xcode**：打開 `Daydeck.xcodeproj`，按 ▶ 就能執行，第一次會下載相依元件。有 Apple 開發者帳號的話，把 `Config/Local.example.xcconfig` 複製成 `Config/Local.xcconfig` 並填入 Team ID，就會用你的憑證簽署。這個檔案不會進 Git。

## 設定

右上角有三個地方：**頁面名稱**切換頁面，**＋** 把影片或卡片放到畫面上，**齒輪**是所有設定。

**Notion**　資料庫需要一個日期欄位，和一個狀態（或選項）欄位。

1. 在 [Notion 連線設定](https://www.notion.so/my-integrations)建立內部連線，開啟讀取、更新和新增內容的權限，複製權杖。
2. 打開任務資料庫，從「⋯ → 連線」加入該連線，再複製資料庫連結。
3. 在 Daydeck「設定 → Notion 連線」貼上兩者。欄位會自動對應，可以再改。

**Apple 提醒事項與行事曆**　在卡片上按「連接」。要顯示哪些提醒事項列表，在「螢幕布局 → 任務 → 選擇任務來源」選擇。

**天氣**　點左上角的天氣選地點。台灣使用中央氣象署，其他地點使用 Open-Meteo。每小時自動更新一次，手動更新最快每半小時一次。建置時附上允許 WeatherKit 的描述檔，就會優先使用 Apple 天氣（見[架構說明](Docs/Architecture.md)）。

**更新**　每天檢查一次 GitHub 上的新版，有新版時左上角會出現「有新版」，按下去可以看內容並安裝。安裝前會確認新版經過 Apple 公證，而且和目前的 App 來自同一位開發者。自己建置的版本只會提供下載連結。

**Claude Code**　在「設定 → Claude Code 權限請求」按「連接」。會在 `~/.claude/settings.json` 加入一個 hook，保留其他設定並留下備份，可隨時移除。

## 操作

| 動作 | 方法 |
|---|---|
| 切換頁面 | 觸控板左右滑、⌘1 到 ⌘9、⌘[ 和 ⌘] |
| 移動卡片 | 長按約半秒再拖 |
| 改大小 | 拖任一角落；按兩下恢復自動布局 |
| 加入或移除卡片 | 「＋」；在卡片上按右鍵 |
| 全螢幕 | ⌃⌘F |

## 隱私

Daydeck 沒有帳號、伺服器或使用統計。

- Notion 權杖存在 macOS 鑰匙圈，只會送到 Notion。
- 行事曆、提醒事項、便條、清單和版面設定都留在這台 Mac。
- 用量卡片只讀取 `~/.codex` 和 `~/.claude` 、`~/.claude.json` 裡本機紀錄的數字，不使用登入憑證。
- 會連線的服務：Notion、Apple 地圖（查地名）、Apple 天氣、中央氣象署、Open-Meteo。沒設定就不會連線。
- 每天向 GitHub 查詢一次最新版本，不附帶任何個人資料。可以在齒輪選單的「檢查更新…」關閉。

權限請求面板的「允許」會拒絕由其他程式送出的模擬點擊。風險提示只是提醒，沒有提示不代表安全。

## 已知限制

- 下載版只支援 Apple 晶片。Intel Mac 可以從原始碼建置，但沒有測試過。
- 媒體遙控使用 macOS 的私有 API，系統更新後可能失效。
- 中央氣象署的資料來自其網站的公開檔案，網站改版時可能需要更新。

## 參與

歡迎回報問題和送 PR，請先看 [CONTRIBUTING.md](CONTRIBUTING.md)。程式的組成在[架構說明](Docs/Architecture.md)。

## 授權與致謝

[MIT](LICENSE)。使用的第三方專案與資料來源列在 [THIRD_PARTY.md](THIRD_PARTY.md)。頁面、版型和部分小工具的構想參考自 [PhoneBox](https://github.com/ersinkoc/phonebox)，版面編輯與系統工具參考自 [Vorssaint](https://vorssaint.com/)。

Daydeck 與 Notion、Apple、Anthropic、OpenAI 沒有關係，也未獲其背書。
