# iPadCast

[English](README.md) · **繁體中文（香港）** · [简体中文](README.zh-Hans.md)

![iPad 和 MacBook 同步顯示藍色波浪圖案](Docs/Images/iPadCast.png)

iPadCast 讓你在 Mac 上同步顯示 iPad 畫面。無論是寫筆記、畫圖，還是示範如何使用某個 app，觀眾都可以在大螢幕上看得更清楚。Mac 亦可播放 AirPlay 支援的音訊。

如要錄製課堂或簡報，可透過 Syphon 將完整畫面傳送至 OBS，並直接在 iPadCast 控制錄影。

<details>
<summary><strong>觀看 48 秒 iPadCast 示範影片</strong></summary>

https://github.com/user-attachments/assets/eb4056cf-c373-4408-88a6-b563c51a5fdb

[下載 4K 示範影片](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.2/iPadCast-zh-HK.mp4) (MP4, 151 MB)

影片中的教材和標記時間均為示例。錄影檔案由 OBS 儲存。

</details>

## 下載及安裝

**[下載 Mac 版安裝程式（PKG）](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.pkg)** · [下載 ZIP 壓縮檔](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip) · [版本說明及 SHA-256 校驗碼](https://github.com/MrDanielChen/iPadCast/releases/latest)

適用於配備 Apple 晶片、使用 macOS 14 或以上版本的 Mac。請選用以下其中一種安裝方式。如要更新，請先退出 iPadCast。

- **安裝程式（PKG）**　按兩下安裝套件，按畫面指示將 iPadCast 安裝到「應用程式」資料夾。更新時，原有的設定和配對資料會保留。
- **壓縮檔（ZIP）**　在 Finder 中按兩下 ZIP 檔案，將解壓後的 **iPadCast.app** 拖至「應用程式」資料夾。

iPadCast 每次啟動時都會在 GitHub 檢查有沒有新的正式版本。你亦可選擇「iPadCast」→「檢查更新…」。如有新版本，可在等候連線時按一下「更新…」，或開啟「設定」。先按「版本說明」查看更新內容和校驗碼，再按「下載更新」，透過瀏覽器下載安裝程式。安裝前請先退出 iPadCast。

如只需鏡像輸出 iPad 畫面，毋須安裝 OBS 或開發工具。

**首次開啟**　安裝套件未經簽署，兩個下載版本內的 app 均採用臨時簽署（ad hoc）。兩者尚未獲 Apple 公證，macOS 可能會阻止安裝或開啟。請先確認檔案來源可靠，核對版本說明所列的 SHA-256 校驗碼，並參閱 [Apple 香港的指引](https://support.apple.com/zh-hk/102445)。

## 如何在 Mac 上顯示 iPad 畫面

1. 在 Mac 上開啟 iPadCast。如系統詢問是否允許 iPadCast 取用「本機網絡」，請選擇「允許」。
2. 解鎖 iPad，用可傳輸數據的 USB 線接駁 Mac。如 iPad 詢問是否信任這部電腦，請點一下「信任」。如要無線連接，則將兩部裝置連接至同一個 Wi-Fi 網絡。
3. 從 iPad 螢幕右上角向下輕掃，開啟「控制中心」。點一下「螢幕鏡像輸出」，再選擇 iPadCast 視窗顯示的名稱。
4. 首次配對時，在 iPad 上輸入 Mac 顯示的配對碼。日後即使重新啟動 iPadCast，或改用另一種方式連線，一般也毋須再輸入配對碼。若其中一部裝置的配對資料已清除，便須重新配對。

接收器預設會沿用 Mac 的電腦名稱。如果清單上有兩部同名的裝置，可在 iPadCast 的「設定」中更改「接收器名稱」。

### 用 USB 還是 Wi-Fi？

- **優先使用 USB**　接上 USB 線後，AirPlay 會優先經 USB 網絡介面傳送畫面。拔掉 USB 線後，iPadCast 會自動轉用 Wi-Fi 等候連線。**如畫面中斷，請在 iPad 的「螢幕鏡像輸出」中再次選擇同一部 Mac。** 用 Wi-Fi 連線期間，即使重新接上 USB 線，畫面仍會經 Wi-Fi 傳送。
- **只使用 Wi-Fi**　如要拿着 iPad 在課室裏走動，可在連線前選用這個模式。
- **只使用 USB**　拔掉 USB 線後，iPadCast 不會轉用 Wi-Fi。

## 上課時只顯示教材

使用 Goodnotes 上課時，可在 iPad 上選用簡報模式，讓 Mac 只顯示 16:9 的教材頁面。你可以一邊講解、一邊寫筆記。筆和擦膠等工具會留在 iPad 上，學生只會看到教材和筆跡。

其他 app 可能會顯示整個 iPad 畫面。iPadCast 會保留原有的畫面比例。

![左邊是講解切線斜率的教材，右邊是計時器和三個課堂標記](Docs/Images/Lesson-zh-HK.png)

*上圖為 iPadCast 0.2.1 的課堂示範，串流數據和標記時間只供參考。*

### 記下例題和需要重講的段落

在「錄影工具」中按一下「開始計時」。開始講解每道例題時，按 **⌥⌘1**。需要重講某一段時，按 **⌥⌘2**。遇到口誤，則按 **⌥⌘3**。剪片時，便可按標記的時間找回相關片段。

即使未連接 OBS，iPadCast 也會把每個標記的時間記錄在 CSV 檔案中。按一下「在 Finder 中顯示 CSV 檔案」即可找到檔案。**啟動計時器並不會開始錄影。** 如要錄影，請在 OBS 另行啟動錄影。

## 工具列及快捷鍵

等候連線時，按一下接收器名稱即可開啟「設定」。按一下工具列的資訊按鈕，可查看「串流資料」。未連線時，亦可在這裏選擇「顯示測試圖」。

收到 iPad 畫面後，工具列會顯示「靜音」、「視窗置頂」和「全螢幕」按鈕。按兩下畫面或按 **⇧⌘H** 隱藏控制項，視窗就會按鏡像畫面的比例調整大小。轉動 iPad 或 iPhone 時，視窗亦會隨之調整。再次顯示控制項即可回復原來的視窗大小。在全螢幕模式下，畫面會保持原有比例並置中顯示。

按一下工具列最右方的按鈕，即可開啟「錄影工具」。視窗較寬時，工具面板會在畫面右邊滑出，兩者並排顯示。視窗較窄時，面板會遮蓋部分畫面。只要未退出 iPadCast，關閉面板再開啟時，「錄影前檢查」中已剔選的項目仍會保留。

| 操作 | 快捷鍵 |
| --- | --- |
| 開啟設定 | ⌘, |
| 切換全螢幕顯示 | ⌃⌘F |
| 隱藏或顯示控制項 | ⇧⌘H |
| 將視窗置頂或取消置頂 | ⇧⌘P |
| 將 iPad 靜音或取消靜音 | ⇧⌘M |
| 未連線時顯示或關閉測試圖 | ⇧⌘T |
| 開啟或關閉錄影工具 | ⇧⌘R |
| 標記例題 | ⌥⌘1 |
| 標記需要重講的段落 | ⌥⌘2 |
| 標記口誤 | ⌥⌘3 |

### 語言及畫質

介面語言預設為「跟隨系統」。你亦可在「設定」中選擇英文、繁體中文（香港）或簡體中文。單獨更改語言不會令連線中斷。

預設解像度為 2560 × 1440，影格率最高為每秒 30 格（30 fps），並可使用 HEVC。你亦可選擇 1080p、4K、60 fps 或 H.264。實際傳送的解像度和影格率由 iPad 決定。

視窗底部的狀態列會顯示實際解像度、編解碼器、影格率、影片位元速率、解碼時遺失的影格數目，以及 Syphon 的連線狀態。畫面靜止時，iPad 可能只會間中傳送新的影格，因此顯示的影格率會較低。

## 將鏡像畫面用作虛擬攝影機

使用[支援虛擬攝影機的 Mac 版本](CAMERA.md)，即可在視像通話中選擇 **iPadCast Camera**，毋須安裝 OBS。上方提供的臨時簽署版本未包含已簽署的攝影機延伸功能。

從「應用程式」開啟 iPadCast，選擇「鏡像輸出」→「虛擬攝影機…」→「啟用攝影機」，然後在「系統設定」允許延伸功能。看到鏡像畫面或測試圖後，按「啟動虛擬攝影機」。在通話中選擇 **iPadCast Camera**，並另選咪高峰。攝影機會以 1080p、每秒 30 格顯示完整畫面。要停止分享，請選擇「鏡像輸出」→「停止虛擬攝影機」。鏡像輸出中斷後，須手動重新開始分享。

## 用 OBS 錄影

在 OBS 加入「Syphon 用戶端」來源，然後選擇 **iPadCast**。這樣錄下來的影片會保留完整的 iPad 畫面，Mac 的視窗邊框、控制項和警告訊息都不會入鏡。

測試影像時，我們使用 OBS 33.0.3，並選用 OpenGL。

**使用目前源碼編譯的版本設定聲音**

1. 在 OBS 使用「音訊輸入擷取」收錄咪高峰的聲音，並以「macOS 音訊擷取」選擇 iPadCast。請戴上耳機，並確保 iPadCast 沒有靜音。
2. 按 **⇧⌘R** 開啟「錄影工具」，透過 OBS WebSocket 連接同一部 Mac 上的 OBS。在「聲音」按「設定咪高峰…」，選擇 OBS 來源和輸入裝置。你可使用「講解預設」，或自行調校降噪、三段均衡器和壓縮器。
3. 按「套用並測試」，先保持安靜 2 秒，再說話 5 秒。另按「測試 iPad」檢查 iPad 聲音。試錄一小段後，按「檢查錄影檔案…」分析每條音軌的首 30 秒，再播放片段確認收音清晰和聲畫同步。

- **錄影前**　展開「錄影前檢查」，逐項核對設定和磁碟空間。你可分別調校咪高峰和 iPad 的聲畫同步。選擇「不檢查」只會停止監察該來源，OBS 的靜音設定及濾鏡均會保留。
- **錄影期間**　你可以查看錄影時間及加入章節標記。若所選的咪高峰長時間沒有收音，或磁碟空間不足，iPadCast 會發出提示。
- **剪片時**　如錄影檔案沒有章節，仍可按 CSV 檔案內的標記找回相關片段。

詳情請參閱 [OBS 設定](OBS.md) 及[音訊設定與錄影](AUDIO.md)。

## 在 iPad 上繪畫

在 iPad 上用 Apple Pencil 勾畫維港的天際線，觀眾便可在 Mac 上看到整個繪畫過程。示範時，按兩下 Mac 上的畫面即可隱藏控制項。

<p align="center">
  <a href="Docs/Images/Victoria-Harbour.png"><img src="Docs/Images/Victoria-Harbour.png" width="420" alt="在 iPad 上畫出維港的天際線和天星小輪，Mac 同步顯示畫作。"></a>
</p>

[維港插畫海報](Docs/Images/Victoria-Harbour.png) · [iPadCast 橫額](Docs/Images/iPadCast.png)

## 自行編譯

如要自行編譯 iPadCast，請準備一部支援 Metal 並已安裝 macOS 14 或以上版本的 Mac，另行安裝以下軟件。

- 包含 Swift 6 的 macOS 指令列工具
- 內附 `Syphon.framework` 的 OBS

在項目目錄執行以下指令，即可編譯並開啟 iPadCast。

```sh
Scripts/build.sh
open .build/iPadCast.app
```

首次編譯時須連接互聯網。`Scripts/build.sh` 會下載指定版本的接收器源碼，核對校驗碼，然後在 `.build/` 目錄內編譯。編譯完成的 app 已內置 Syphon，使用鏡像輸出時毋須啟動 OBS。

如要使用原生 Liquid Glass 效果及新版視窗的圓角設計，請用 macOS 26 SDK 及 Swift 6.2 或以上版本編譯。執行 `xcrun --show-sdk-version` 即可查看現時使用的 SDK 版本。編譯後的 app 仍可在 macOS 14 或以上版本使用。較早版本的 macOS 會以標準材質顯示錄影工具面板。玻璃效果和圓角均不會套用於鏡像畫面或 Syphon 輸出。

編譯時，系統會為 app 加上臨時簽署，方便在同一部 Mac 上開發及測試。如要從其他位置載入框架，請將 `OBS_FRAMEWORKS` 設為存放 `Syphon.framework` 的資料夾路徑。

## 測試

登入 Mac 後，執行 `Scripts/test.sh`。測試需要 Python 3.10 或以上版本、aiohttp、支援 libx264 和 libx265 的 FFmpeg、ffprobe，以及安裝在「應用程式」資料夾內的 OBS 33.0.3。

測試範圍包括連線方式的切換、配對資料的儲存、三種介面語言、本機接收器的網絡連線、音訊解碼、以模擬伺服器測試 OBS 控制功能、VideoToolbox、Syphon、OBS 的 Syphon 外掛模組，以及 app 的簽署。

如要測試從 iPad 傳送至 Mac 的畫質，請在編譯後執行以下指令。

```sh
swift Scripts/ColorChart.swift .build/iPadCast-sRGB.png
```

將 PNG 原圖傳送至 iPad，然後把 iPad 橫放，用「相片」開啟原圖。首三行色塊已標明 sRGB 數值。先比較各個色塊中央的顏色，再檢查幼線是否清晰。iPadCast 內置的測試圖只用來測試 Mac 的輸出。

另請參閱[開發及測試紀錄](HANDOFF.md)、[接收器所需的程式庫及本機儲存資料](THIRD-PARTY-receiver.md)和 [Syphon 版權聲明](THIRD-PARTY-video.md)。
