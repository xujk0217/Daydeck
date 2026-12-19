# 架構

原生 SwiftUI 與 AppKit。可以用 `Daydeck.xcodeproj` 或 `build.sh` 建置，兩者編譯同一個 `Sources`，並共用 `Tools/embed-dependencies.sh` 下載和放入相依元件。

| 位置 | 內容 |
|---|---|
| `Sources/App` | 程式進入點、視窗、選單列，以及找出小螢幕 |
| `Sources/Models` | 任務、番茄鐘、Notion 欄位對應、頁面與格線布局 |
| `Sources/Services` | Notion、鑰匙圈、EventKit、天氣、系統資訊、音量、視窗分享、用量、權限請求、更新 |
| `Sources/Views` | 主畫面與各張卡片。`DashboardView` 負責組合，其餘 `Dashboard*.swift` 是它的延伸 |
| `Tests` | 不需要 Xcode 專案的測試程式，由 `Tests/run.sh` 編譯並執行 |
| `Tools` | 圖示、截圖、簽章和發布 |

## 布局

每一頁是一個 `DashboardGrid`，單位是格。完整布局中，所有已加入的卡片互不重疊，這個尺寸也是每張卡片的最小尺寸。執行時只取目前出現的卡片，再讓它們填滿空位。

使用者在主畫面調整過的排法，以卡片組合為鍵另外存下來。沒調整過的組合會從最接近的一種推算，所以卡片出現又消失後，畫面會回到原樣。拖角落只修改被蓋到的卡片：先裁掉重疊的部分，太小才另找位置。

## Notion

`NotionDatabase` 記錄資料庫和欄位對應。`Notion.inspect` 讀取資料庫結構並猜出合適的欄位，狀態欄位依 Notion 自己的分組對應。App 內部只認得未完成、進行中、已完成三種狀態，其他選項保留原名。

番茄鐘紀錄先寫入本機佇列，Notion 接受後才移除。重試前會先比對既有內容，避免重複寫入。

## Claude Code 權限請求

1. Claude Code 執行 `Daydeck --claude-permission`，從標準輸入收到請求。
2. 這個程序透過 `~/Library/Application Support/Daydeck/claude.sock` 交給執行中的 App。socket 只限目前使用者，App 會再核對對方的使用者 ID。
3. 使用者決定後，答案從同一條連線傳回，再以 Claude Code 規定的 JSON 輸出。

任何不明確的情況都不輸出決定，由 Claude Code 照常詢問。看不見的字元會顯示成 `\u{…}`，超過 20,000 字的內容不能在面板上允許。

## Apple 天氣

WeatherKit 需要付費開發者帳號。在 [Apple Developer](https://developer.apple.com/account/resources/identifiers/list) 替 App 的識別碼開啟 WeatherKit（Capabilities 和 App Services 都要勾），再建立一份 Developer ID 描述檔，存成 `Config/Daydeck.provisionprofile`（已列入 `.gitignore`）。`build.sh` 用 Developer ID 簽章時會把它放進 App 並加上權限。沒有描述檔時，App 直接使用中央氣象署和 Open-Meteo。

## 更新

`Updater` 讀取 GitHub 最新的 Release，下載 `Daydeck-<版本>.zip`，所以發布時檔名和標籤（`v<版本>`）要一致。`AppReplacement` 先解壓縮並檢查簽章、公證、開發者、識別碼和版本，全部通過才取代目前的 App。
