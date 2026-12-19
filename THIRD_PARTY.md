# 第三方專案與資料來源

## 隨 App 一起打包

| 專案 | 用途 | 授權 |
|---|---|---|
| [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) | 讀取並控制正在播放的媒體 | BSD-3-Clause |
| [whatsmyagentdoing](https://github.com/Charonyuu/whatsmyagentdoing) | 讀取 Codex 和 Claude Code 的本機狀態 | MIT |

`build.sh` 會下載固定版本並核對 Git 修訂，授權檔會一起放進 App。

## 資料來源

| 來源 | 用途 |
|---|---|
| [Apple 天氣](https://developer.apple.com/weatherkit/data-source-attribution/) | 天氣（建置時附上描述檔才會使用） |
| [中央氣象署](https://www.cwa.gov.tw/) | 台灣天氣 |
| [Open-Meteo](https://open-meteo.com/) | 其他地區天氣（CC BY 4.0） |

## 構想來源

[PhoneBox](https://github.com/ersinkoc/phonebox)（MIT）的頁面、版型和小工具，以及 [Vorssaint](https://vorssaint.com/) 的版面編輯與系統工具。沒有使用它們的程式碼。
