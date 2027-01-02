# iPadCast

[English](README.md) · **繁體中文（香港）** · [简体中文](README.zh-Hans.md)

![iPad 和 MacBook 同步顯示藍色波浪圖案](Docs/Images/iPadCast.png)

iPadCast 讓你在 Mac 上同步顯示 iPad 畫面。無論是寫筆記、畫圖，還是示範如何使用某個 app，觀眾都可以在大螢幕上看得更清楚。Mac 亦可播放 AirPlay 支援的音訊。

你可以直接在 iPadCast 錄製 iPad 畫面、聲音和 Mac 咪高峰，也可在未連接 iPad 時單獨錄音。

## 觀看 68 秒 iPadCast 介紹影片

https://github.com/user-attachments/assets/919e118c-4cd6-4397-8b1a-446848291f96

[下載 4K 介紹影片](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.13/iPadCast-0.2.13-zh-HK-4K.mp4) (MP4, 181 MB)

影片介紹 iPadCast 0.2.13。片中的 app 視窗按原始碼重新繪製，並非實際錄影，人名和檔案均為示例。詳情請參閱[影片原始碼](Docs/Film/README.md)（英文）。

[課堂截圖](Docs/Images/Lesson-zh-HK.png)使用較早版本的 iPadCast，展示如何配合 OBS 錄影。串流資料和標記時間均為示例。

## 下載及安裝

**[下載 Mac 版 iPadCast（ZIP）](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)** · [版本說明](https://github.com/MrDanielChen/iPadCast/releases/latest) · [SHA256SUMS](https://github.com/MrDanielChen/iPadCast/releases/latest/download/SHA256SUMS)

iPadCast 0.2.14（版本編號 31）適用於配備 Apple 晶片、使用 macOS 14 或以上版本的 Mac。在 Finder 按兩下 ZIP 檔案，將 **iPadCast.app** 拖至「應用程式」。鏡像輸出和錄影均毋須安裝 OBS 或開發工具。

如要在視像通話中分享畫面，可下載 [DMG 磁碟映像檔](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.14/iPadCast-VirtualCamera-macOS-arm64.dmg)。將 **iPadCast** 和 **VirtualCamera4Mac** 拖至「應用程式」，然後在每部 Mac 上[啟用攝影機](CAMERA.md)。

### 更新 iPadCast

**標準版 0.2.10 或以上版本**預設在啟動時透過 GitHub 檢查更新。由 0.2.14 起，如有新版本，「設定」會顯示更新摘要。按一下「版本說明」即可查看詳情。

你可以隨時選擇「iPadCast」→「檢查更新…」手動檢查。如只想手動檢查，請在 0.2.14 或以上版本的「設定」關閉「啟動時檢查更新」，然後按一下「套用更改」。

安裝前，請先結束錄影、鏡像輸出及攝影機分享，然後在工具列或「設定」按一下「**更新並重新啟動**」。

Sparkle 會先核實更新清單和 ZIP 檔案的簽署，然後解壓縮、安裝並重新開啟 iPadCast。macOS 可能會要求授權。原有設定和配對資料會保留。

**從舊版升級**仍須在 Finder 手動取代 app 一次。

- **0.2.9**　在「設定」按一下「準備更新」，再按「在 Finder 顯示」。
- **0.2.8 或更早版本**　下載 [Mac 版 ZIP](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)，在 Finder 按兩下解壓縮。如仍顯示舊的 PKG 安裝套件，請重新選擇「iPadCast」→「檢查更新…」。

完成錄影並退出 iPadCast。將新版 **iPadCast.app** 拖至「應用程式」，選擇「取代」，然後重新開啟。

如使用[內置 iPadCast Camera 的版本](CAMERA.md#embedded-ipadcast-camera)，請只用相應的攝影機專用 ZIP 更新。使用 VirtualCamera4Mac 時，直接更新標準版即可，毋須重新安裝 VirtualCamera4Mac。

iPadCast 採用臨時簽署（ad hoc），尚未獲 Apple 公證，macOS 仍可能阻止開啟。請先確認來源可靠，核對 SHA-256 校驗碼，並參閱 [Apple 香港的指引](https://support.apple.com/zh-hk/102445)。

## 如何在 Mac 上顯示 iPad 畫面

1. 在 Mac 上開啟 iPadCast。如系統詢問是否允許 iPadCast 取用「本機網絡」，請選擇「允許」。
2. 解鎖 iPad，用可傳輸數據的 USB 線接駁 Mac。如 iPad 詢問是否信任這部電腦，請點一下「信任」。如要無線連接，則將兩部裝置連接至同一個 Wi-Fi 網絡。
3. 從 iPad 螢幕右上角向下輕掃，開啟「控制中心」。點一下「螢幕鏡像輸出」，再選擇 iPadCast 視窗顯示的名稱。
4. 首次配對時，在 iPad 上輸入 Mac 顯示的配對碼。配對碼會在 90 秒後失效；如輸錯三次，請按 Mac 顯示的時間等候再試。日後即使重新啟動 iPadCast，或改用另一種方式連線，一般也毋須再輸入配對碼。若其中一部裝置的配對資料已清除，便須重新配對。

接收器預設會沿用 Mac 的電腦名稱。如果清單上有兩部同名的裝置，可在 iPadCast 的「設定」中更改「接收器名稱」。

### 用 USB 還是 Wi-Fi？

- **優先使用 USB**　接上 USB 線後，AirPlay 會優先經 USB 網絡介面傳送畫面。拔掉 USB 線後，iPadCast 會自動轉用 Wi-Fi 等候連線。**如畫面中斷，請在 iPad 的「螢幕鏡像輸出」中再次選擇同一部 Mac。** 用 Wi-Fi 連線期間，即使重新接上 USB 線，畫面仍會經 Wi-Fi 傳送。
- **只使用 Wi-Fi**　如要拿着 iPad 在課室裏走動，可在連線前選用這個模式。
- **只使用 USB**　拔掉 USB 線後，iPadCast 不會轉用 Wi-Fi。

## 上課時只顯示教材

使用 Goodnotes 上課時，可在 iPad 上選用簡報模式，讓 Mac 只顯示 16:9 的教材頁面。你可以一邊講解、一邊寫筆記。筆和擦膠等工具會留在 iPad 上，學生只會看到教材和筆跡。

其他 app 可能會顯示整個 iPad 畫面。iPadCast 會保留原有的畫面比例。

### 記下例題和需要重講的段落

按左邊窄欄的紅圈，即可按目前設定開始錄製，首次使用亦一樣。將指標移到紅圈上可查看已選的來源。錄影前須先收到鏡像畫面或顯示測試圖。如只想錄下咪高峰的聲音，請選擇咪高峰，並關閉畫面和 iPad 聲音。如圓圈呈灰色，按 **⇧⌘R** 展開側欄，檢查輸入裝置和錄製設定。

講解例題時按 **⌥⌘1**，需要重講時按 **⌥⌘2**，口誤時按 **⌥⌘3**。iPadCast 會把標記另存為 CSV 檔案，放在錄影檔案所在的資料夾。

只需時間碼時，按計時器圖示，再按「開始計時」。配合其他錄影軟件時，請手動同步開始、暫停和停止。按時間碼可複製，按數字可查看先前的標記，按資料夾可找到 CSV。

## 工具列及快捷鍵

等候連線時，按一下接收器名稱即可開啟「設定」。你亦可隨時按 **⌘,**。按左邊的來源圖示或按 **⌘I** 可查看「串流資料」。未連線時，亦可在這裏選擇「顯示測試圖」。

收到 iPad 畫面後，按一下揚聲器按鈕即可將 iPad 靜音。按 **⇧⌘P** 可將視窗置頂，按 **⌃⌘F** 可切換全螢幕顯示。按兩下畫面或按 **⇧⌘H** 隱藏控制項，視窗就會按鏡像畫面的比例調整大小。轉動 iPad 或 iPhone 時，視窗亦會隨之調整。再次顯示控制項即可回復原來的視窗大小。在全螢幕模式下，畫面會保持原有比例並置中顯示。

按左邊側欄頂部的箭嘴或按 **⇧⌘R**，即可展開或收窄錄影工具。收窄後仍可暫停、繼續及加入標記。按紅色方塊會停止並儲存錄製檔案，側欄隨即顯示結果。

在「設定」→「側欄音量計」選擇「關閉」、「只限錄影時」或「一直開啟」（預設），再按「套用更改」。窄欄的水位會隨 iPad 的播放音量升降。錄製期間，水位反映錄音音量。如同時錄下兩個聲源，則顯示較高的音量。錄製途中更改顯示方式不會影響收音或連線。

影像區保持不透明。只有側欄透出桌面。開啟「減少透明度」時，側欄會改用實色背景。

| 操作 | 快捷鍵 |
| --- | --- |
| 開啟設定 | ⌘, |
| 查看串流資料 | ⌘I |
| 切換全螢幕顯示 | ⌃⌘F |
| 隱藏或顯示控制項 | ⇧⌘H |
| 將視窗置頂或取消置頂 | ⇧⌘P |
| 將 iPad 靜音或取消靜音 | ⇧⌘M |
| 未連線時顯示或關閉測試圖 | ⇧⌘T |
| 展開或收窄錄影工具 | ⇧⌘R |
| 暫停或繼續錄製 | ⌥⌘P |
| 停止並儲存 | ⇧⌘S |
| 標記例題 | ⌥⌘1 |
| 標記需要重講的段落 | ⌥⌘2 |
| 標記口誤 | ⌥⌘3 |

### 語言及畫質

介面語言預設為「跟隨系統」。你亦可在「設定」中選擇英文、繁體中文（香港）或簡體中文。單獨更改語言不會令連線中斷。接收器啟動後，如更改「接收器名稱」、「連線方式」或「畫質」，按「套用並重新啟動接收器」便會中斷目前的鏡像輸出。

在「設定」→「畫質」選擇解像度、影格率及是否允許使用 HEVC。預設解像度為 2560 × 1440，影格率最高為每秒 30 格（30 fps），並可使用 HEVC。你亦可選擇 1080p、4K、60 fps，或關閉 HEVC 以使用 H.264。實際傳送的解像度和影格率由 iPad 決定。

鏡像輸出期間，按左邊的 USB 或 Wi-Fi 圖示或按 **⌘I**，即可查看解像度、影格率、編解碼器、位元速率及 Syphon 連線狀態。如有影格遺失，「串流資料」亦會顯示數目。畫面靜止時，iPad 可能只會間中傳送新的影格，因此顯示的影格率會較低。

## 將鏡像畫面用作虛擬攝影機

iPadCast 支援第三方 app [VirtualCamera4Mac v0.0.7](https://github.com/m96-chan/VirtualCamera4Mac/releases/tag/v0.0.7)。如使用 ZIP 安裝 iPadCast，請另行下載 VirtualCamera4Mac，並將它移至「應用程式」。DMG 已包含兩個 app。使用虛擬攝影機毋須安裝 OBS 或付費加入 Apple 開發者計劃。

1. 開啟 VirtualCamera4Mac，按一下選單列的圖像，選擇「Install / Activate」。每部 Mac 均須在「系統設定」中允許攝影機延伸功能。
2. 開啟 iPadCast。如已開啟，請選擇「鏡像輸出」→「虛擬攝影機…」，再按圓形箭嘴按鈕重新檢查。如仍然顯示設定步驟，請先完成錄影，再退出並重新開啟 iPadCast。
3. 開始鏡像輸出，或在等候連線時按 **⇧⌘T** 顯示測試圖。選擇「鏡像輸出」→「虛擬攝影機…」→「啟動虛擬攝影機」。
4. 在通話中選擇 **VirtualCamera4Mac**，另選咪高峰，並在加入通話前查看預覽。結束通話後，請選擇「鏡像輸出」→「停止虛擬攝影機」。只結束通話未必會停止分享。

有關授權及移除延伸功能的步驟，請參閱[攝影機設定](CAMERA.md)。

### 獨立簽署的內置延伸功能版本

[獨立簽署的版本](CAMERA.md#embedded-ipadcast-camera)內置 **iPadCast Camera**。標準版 ZIP 及 DMG 均使用 VirtualCamera4Mac。

## 在 iPadCast 錄影

1. 如要先調整設定，按 **⇧⌘R** 展開錄影工具，或在等候連線時選擇「只錄音⋯」。如未顯示「錄製預設」，按齒輪開啟。攝影機開關控制畫面，開啟會錄製 MOV，關閉則只錄製 WAV。喇叭開關控制 iPad 聲音。圖示移到右邊代表開啟，移到左邊並加上斜線代表關閉。
2. 選擇輸入裝置和「均衡」或「高保真」。均衡會減少雜音和穩定音量，高保真預設為 0 dB，只調整增益。按滑桿圖示，選擇「測試及調校」並允許取用咪高峰。先安靜 2 秒，再如常發聲 5 秒。可以用同一片段比較兩種模式。兩者會分別保留設定。
3. 如要錄製 iPad 聲音，請開啟「iPad 聲音」，展開「iPad 音量」，再按波形按鈕「測試 iPad」，並在 iPad 上播放片段。揚聲器靜音後仍會錄下 iPad 聲音。如只需 iPad 聲音，請在咪高峰選單選擇「關閉」。
   選擇「iPad 畫面」並開啟咪高峰和「iPad 聲音」後，可在「錄製選項」開啟「人聲與 iPad 分軌」。按 MOV 旁的 ⓘ 可查看格式、容量和音軌次序。同一個 MOV 會預設播放第 1 軌混音。Resolve 等剪輯軟件匯入時可能會同時開啟三軌，造成疊聲。沿用混音時只開第 1 軌。剪片時將第 1 軌靜音，再啟用第 2 軌人聲和第 3 軌 iPad 聲音，便可分別調整音量。
   如用 Resolve，亦可在錄製後的聲音檢查完成時按「剪輯副本」。只匯入檔名以「- Resolve.mov」結尾的副本，便會有人聲及 iPad 兩軌，原檔會保留。
4. 確認「儲存至」的資料夾。如需保留套用音效前的原音，請在「錄製選項」開啟「另存原音 WAV」。預設資料夾為 `~/Movies/iPadCast`。
5. 按「完成」儲存預設，之後可按齒輪或前往「設定 → 錄影 → 錄製預設」更改。按「開始錄影」或「開始錄音」。如側欄已收窄，按紅圈即可開始。按 **⌥⌘P** 暫停或繼續，按方形停止按鈕或 **⇧⌘S** 停止並儲存。iPadCast 會檢查首 30 秒的聲音，展開收音結果可查看其他提示和峰值。

MOV 只包含 iPad 畫面，使用 H.264 編碼。MOV 和 WAV 均使用 48 kHz、24 位元 PCM 立體聲混音。詳情請參閱[音訊說明](AUDIO.md)。

錄影期間如遇可復原的 MOV 寫入錯誤，iPadCast 會嘗試繼續錄影一次，檔案名稱以 **Part 2.mov** 結尾。按一下「在 Finder 顯示」即可找到可播放的片段。請檢查接駁位置有沒有定格或遺漏畫面。裝置中斷連線或儲存空間不足時，錄影仍會停止。

如要查明中斷原因，請選擇「輔助說明」→「匯出錄影診斷記錄…」。本機會保留最近 20 項異常和復原記錄，包括發生時間、錄影時長、版本、錯誤碼和處理結果。記錄不含影音、檔案路徑或裝置識別碼，亦不會自動上載。在 GitHub 回報問題前，請先檢查打算分享的內容。

## 配合 OBS 錄影

在 OBS 新增「Syphon Client」並選擇 iPadCast。直接在 OBS 切換場景、調整聲音和錄影。獨立計時器只在本機儲存 CSV。詳見 [Syphon 設定](OBS.md)。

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

首次編譯時須連接互聯網。`Scripts/build.sh` 會下載指定版本的接收器和 RNNoise 源碼，核對校驗碼，然後在 `.build/` 目錄內編譯。編譯完成的 app 已內置 Syphon，鏡像輸出及錄影時均毋須安裝 OBS。

如要使用原生 Liquid Glass 效果及新版視窗的圓角設計，請用 macOS 26 SDK 及 Swift 6.2 或以上版本編譯。執行 `xcrun --show-sdk-version` 即可查看現時使用的 SDK 版本。編譯後的 app 仍可在 macOS 14 或以上版本使用。較早版本的 macOS 會以標準材質顯示錄影工具面板。玻璃效果和圓角均不會套用於鏡像畫面或 Syphon 輸出。

編譯時，系統會為 app 加上臨時簽署，方便在同一部 Mac 上開發及測試。如要從其他位置載入框架，請將 `OBS_FRAMEWORKS` 設為存放 `Syphon.framework` 的資料夾路徑。

`Scripts/build.sh` 會執行 `Scripts/build-sparkle.sh`，核實並內置 Sparkle 2.11.1。一般編譯毋須使用發佈密鑰。

### 發佈標準版

測試完成後，在發佈用的 Mac 上依次執行以下指令。

```sh
Scripts/package.sh
Scripts/package-virtual-camera.sh
Scripts/sign-release.sh
```

`Scripts/sign-release.sh [dist-dir]` 使用發佈維護者「登入」鑰匙圈內 `com.mrdanielchen.iPadCast` 帳戶的密鑰，為最終的 ZIP 檔案和更新清單加上簽署。私鑰應保留在鑰匙圈內，切勿提交至儲存庫或隨版本發佈。

只將 `iPadCast-macOS-arm64.zip`、`iPadCast-VirtualCamera-macOS-arm64.dmg`、`appcast.xml` 和 `SHA256SUMS` 上載至相應的 GitHub 版本，標記為 **Latest**，讓 app 取得更新清單。簽署後請勿修改 ZIP 檔案。上載 PKG 會令舊版再次提供被系統阻擋的安裝套件。

## 測試

登入 Mac 後，執行 `Scripts/test.sh`。測試需要 Python 3.10 或以上版本、aiohttp、支援 libx264 和 libx265 的 FFmpeg、ffprobe，以及安裝在「應用程式」資料夾內的 OBS 33.0.3。

測試範圍包括連線方式的切換、配對資料的儲存、三種介面語言、本機接收器的網絡連線、音訊解碼、以模擬伺服器測試 OBS 控制功能、VideoToolbox、Syphon、OBS 的 Syphon 外掛模組，以及 app 的簽署。

如要測試從 iPad 傳送至 Mac 的畫質，請在編譯後執行以下指令。

```sh
swift Scripts/ColorChart.swift .build/iPadCast-sRGB.png
```

將 PNG 原圖傳送至 iPad，然後把 iPad 橫放，用「相片」開啟原圖。首三行色塊已標明 sRGB 數值。先比較各個色塊中央的顏色，再檢查幼線是否清晰。iPadCast 內置的測試圖只用來測試 Mac 的輸出。

另請參閱[開發及測試紀錄](HANDOFF.md)、[接收器所需的程式庫及本機儲存資料](THIRD-PARTY-receiver.md)和 [Syphon 版權聲明](THIRD-PARTY-video.md)。
