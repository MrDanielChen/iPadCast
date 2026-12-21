# iPadCast

[English](README.md) · **繁體中文（香港）** · [简体中文](README.zh-Hans.md)

![iPadCast 將 iPad 上的藍色波浪圖案鏡像輸出至 MacBook](Docs/Images/iPadCast.png)

iPadCast 讓你將 iPad 畫面鏡像輸出至 Mac，方便教學、簡報或日常使用。Mac 會顯示 AirPlay 畫面，並播放支援的 iPad 音訊。錄製時，iPadCast 會透過 Syphon 傳送解碼後的完整畫面。你也可以直接在 iPadCast 控制 OBS。

## 下載 Mac 版

**[下載 iPadCast（Apple 晶片版，ZIP）](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)** · macOS 14 或以上版本 · [版本資訊及校驗碼](https://github.com/MrDanielChen/iPadCast/releases/latest)

在 Finder 按兩下 ZIP 檔案，然後將 **iPadCast.app** 拖到「應用程式」資料夾。只用鏡像輸出功能，毋須安裝 OBS 或開發工具。

此版本採用臨時簽署（ad hoc），尚未通過 Apple 公證。如 macOS 無法驗證開發者身份，請參閱 [Apple 的首次開啟指引](https://support.apple.com/en-us/102445)。請先確認來源可信，並核對下載檔案的校驗碼，才選擇「強制打開」（Open Anyway）。

## 開始鏡像輸出

1. 開啟 iPadCast。如 macOS 要求取用「本機網絡」，請允許。
2. 解鎖 iPad，用支援數據傳輸的 USB 線連接 Mac，並在 iPad 選擇信任這部 Mac。你也可以將兩部裝置連接至同一個 Wi-Fi 網絡。
3. 在 iPad 開啟「控制中心」→「螢幕鏡像輸出」，選擇 iPadCast 顯示的接收器名稱。預設名稱是 Mac 的電腦名稱。如有其他接收器同名，可在「設定」更改「接收器名稱」。
4. 首次配對時，在 iPad 輸入 Mac 顯示的代碼。重新啟動或切換連線方式後，接收器仍會記住已登記的裝置。如其中一部裝置遺失配對資料，請重新配對。

按兩下畫面即可隱藏或顯示控制項。如只想顯示簡報內容，請在 iPad 上的 App 選擇合適的演示模式。例如，Goodnotes 可輸出 16:9 的演示者頁面，編輯工具則留在 iPad 上。其他 App 可能會輸出整個 iPad 螢幕。iPadCast 會保留原有的畫面比例。

### 選擇連線方式

- **優先使用 USB**　AirPlay 會透過 iPad 的 USB 網絡介面傳送畫面。拔線後，iPadCast 會自動改用 Wi-Fi 等候連線，原有串流可能會中斷。如畫面停止更新，請在「螢幕鏡像輸出」再次選擇同一部 Mac。重新插線不會中斷正在進行的無線簡報。
- **只使用 Wi-Fi**　如需拿着 iPad 走動，建議在連線前選用此模式。
- **只使用 USB**　拔線後不會自動轉用 Wi-Fi。

## 用 iPadCast 上課

![iPadCast 左邊顯示切線斜率的示意圖，右邊是計時器和三個標記](Docs/Images/Lesson-zh-HK.png)

先按「開始標記計時」。講解例題時按 **⌥⌘1**，需要重講時按 **⌥⌘2**。即使未連接 OBS，標記計時器也會將時間記錄儲存為 CSV 檔案。如需影片，請另外在 OBS 開始錄製。

*圖為 macOS 上的 iPadCast 0.2，教材、串流數據及標記時間均為示例。最新發行版的介面可能與圖中有別。*

## 控制項

在 0.2 版，按一下接收器名稱即可開啟「設定」。按一下資訊按鈕可查看「串流資料」，或在未收到畫面時顯示測試圖。收到畫面後，工具列會顯示「靜音」、「視窗置頂」及「全螢幕」按鈕。

按一下工具列最右邊的按鈕即可開啟「錄製工具」。視窗較寬時，面板會從畫面旁邊滑出。視窗較窄時，面板會覆蓋部分畫面。關閉再開啟面板，今次使用期間已剔選的「錄製前檢查」項目仍會保留。

| 操作 | 快捷鍵 |
| --- | --- |
| 設定 | ⌘, |
| 全螢幕 | ⌃⌘F |
| 隱藏控制項 | ⇧⌘H |
| 視窗置頂 | ⇧⌘P |
| 將 iPad 音訊靜音 | ⇧⌘M |
| 未收到畫面時顯示測試圖 | ⇧⌘T |
| 錄製工具 | ⇧⌘R |
| 標記例題、重講、口誤 | ⌥⌘1、⌥⌘2、⌥⌘3 |

介面語言預設為「跟隨系統」。你也可在「設定」選擇英文、繁體中文（香港）或簡體中文。單獨更改語言不會中斷連線。

接收器預設要求 2560 × 1440、最高 30 fps，並允許使用 HEVC。你也可選用 1080p、4K、60 fps 或 H.264。實際串流規格由 iPad 決定。狀態列會顯示接收到的畫面尺寸、編解碼器、影格率、影片位元速率、解碼時丟失的影格數及 Syphon 用戶端的連線狀態。顯示靜態頁面時，iPad 可能只會傳送少量新影格。

## 錄製

在 OBS 加入「Syphon 用戶端」來源，然後選擇 **iPadCast**。OBS 會接收完整畫面並負責錄製，Mac 視窗邊框、控制項及警告均不會入鏡。請另行設定音訊，並在上課前試錄一小段，回看畫面及聆聽聲音。測試使用的組合為 OBS 33.0.3 及 OpenGL。

如需在 iPadCast 控制錄製，可透過 OBS WebSocket 連接同一部 Mac 上的 OBS。「錄製工具」提供錄製計時、咪高峰及磁碟空間警告、聲畫同步偏移量調校、錄製前檢查和章節標記。標記會另存為 CSV 檔案。即使沒有 OBS，仍可單獨使用「開始標記計時」。詳情請參閱 [OBS 設定](OBS.md) 及[音訊輸出與錄製](AUDIO.md)。

## 在 iPad 上繪畫

繪畫時，在 Mac 上按兩下鏡像畫面即可隱藏控制項。再按兩下即可重新顯示。

<p align="center">
  <a href="Docs/Images/Victoria-Harbour.png"><img src="Docs/Images/Victoria-Harbour.png" width="420" alt="在 iPad 畫出維港天際線和天星小輪，Mac 同步顯示畫作。"></a>
</p>

[維港插畫海報](Docs/Images/Victoria-Harbour.png) · [iPadCast 橫幅](Docs/Images/iPadCast.png)

## 在 macOS 編譯

請使用支援 Metal、運行 macOS 14 或以上版本的 Mac，並安裝包含 Swift 6 的 macOS 命令列工具，以及內含 Syphon.framework 的 OBS。首次編譯需要連接互聯網。腳本會下載指定版本的接收器原始碼，核對校驗碼，然後在 `.build/` 內編譯。編譯好的 App 已內置 Syphon，毋須啟動 OBS 即可使用鏡像輸出。

如要使用原生 Liquid Glass 效果及新版視窗圓角，請使用 macOS 26 SDK 及 Swift 6.2 或以上版本。執行 `xcrun --show-sdk-version` 可查看目前使用的 SDK。App 最低支援版本仍為 macOS 14。較舊系統上的錄製面板會使用標準材質。影片畫面和 Syphon 輸出均不會套用玻璃效果或圓角遮罩。

```sh
Scripts/build.sh
open .build/iPadCast.app
```

腳本會為本機編譯的 App 作臨時簽署，供你在同一部 Mac 上開發及測試。如要使用另一個框架目錄，請將 `OBS_FRAMEWORKS` 設為包含 Syphon.framework 的資料夾路徑。

## 驗證

登入 Mac 桌面後，執行 `Scripts/test.sh`。測試需要 Python 3.10 或以上版本、aiohttp、支援 libx264 和 libx265 的 FFmpeg、ffprobe，以及安裝在「應用程式」資料夾內的 OBS 33.0.3。

測試涵蓋連線方式切換、配對資料保存、介面語言、本機接收器的通訊端、音訊解碼、模擬 OBS 控制、VideoToolbox、Syphon、OBS 實際使用的 Syphon 外掛程式及 App 簽署。

如要由 iPad 發送測試圖，請先完成編譯，再執行 `swift Scripts/ColorChart.swift .build/iPadCast-sRGB.png`。將 iPad 橫放，在「相片」開啟 PNG 原圖。首三行色塊已標示 sRGB 數值。請先比對每個色塊中央的顏色，再另行檢查幼線。iPadCast 內置的測試圖只會測試 Mac 端的輸出。

另請參閱[交接及驗證記錄](HANDOFF.md)、[接收器依賴項目及本機儲存](THIRD-PARTY-receiver.md)和 [Syphon 聲明](THIRD-PARTY-video.md)。
