# 參與 Daydeck

問題回報請附上 macOS 版本、螢幕尺寸和重現步驟。截圖前請先遮住任務和行程內容。

## 開發

```sh
Tests/run.sh                                        # 全部測試，不連網，也不讀取你的帳號
bash build.sh dist/Daydeck.zip                      # 建置
python3 Tools/screenshots/render.py Docs/images     # 重新產生中文截圖
python3 Tools/screenshots/render.py Docs/images/en en   # 重新產生英文截圖
Tools/make-icon.sh                                  # 重新產生圖示
```

送 PR 前請確認 `Tests/run.sh` 通過。改到版面時，請一併確認 960 × 540 沒有內容被切掉。

也可以直接用 Xcode 打開 `Daydeck.xcodeproj`。資料夾會自動同步，新增程式檔不用改專案檔。簽章設定請放在 `Config/Local.xcconfig`，不要在 Xcode 的 Signing 頁面選團隊，否則 Team ID 會寫進專案檔。

## 文字與翻譯

介面文字直接用繁體中文寫在程式裡，英文放在 `Resources/en.lproj/Localizable.strings`。`Text`、`Button` 會自動翻譯；變成 `String` 的文字要包在 `L("…")`。漏了翻譯，`Tests/run.sh` 會列出是哪一句。

## 原則

- 介面文字直接、簡短，按鈕寫清楚會發生什麼。
- 權杖、行程和任務內容不寫進紀錄、測試或截圖。
- 會連到新服務的功能要由使用者自己開啟，並寫進 README 的隱私段落。唯一的例外是每天一次的更新檢查，可以關閉。
- 權限請求的「允許」只能來自使用者的實體點按，不接受自動核准。

## 發布

`Tools/release.sh` 會用 Developer ID 簽署並送 Apple 公證，前置步驟寫在檔案開頭。
