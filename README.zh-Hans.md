# iPadCast

[English](README.md) · [繁體中文（香港）](README.zh-HK.md) · **简体中文**

![iPadCast 将 iPad 上的蓝色波浪图案投到 MacBook](Docs/Images/iPadCast.png)

用 iPadCast 把 iPad 画面投到 Mac，适合演示、教学和日常使用。你可以直接录制 iPad 画面、声音和 Mac 麦克风，也可以在没有连接 iPad 时单独录音。

<details>
<summary><strong>观看 68 秒 iPadCast 介绍视频</strong></summary>

[![iPad 和 Mac 同步显示发光的维港天际线](Docs/Images/Film-zh-Hans.jpg)](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.13/iPadCast-0.2.13-zh-Hans-4K.mp4)

[下载 4K 介绍视频](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.13/iPadCast-0.2.13-zh-Hans-4K.mp4) (MP4, 180 MB)

视频介绍 iPadCast 0.2.13。片中的应用窗口根据源代码重新绘制，并非实际录屏，人名和文件均为示例。详见[视频源代码](Docs/Film/README.md)（英文）。

[课堂截图](Docs/Images/Lesson-zh-Hans.png)展示了如何在较早版本的 iPadCast 中配合 OBS 录制。视频流数据和标记时间均为示例。

</details>

## 下载 Mac 版

**[下载 Mac 版 iPadCast（ZIP）](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)** · [发行说明](https://github.com/MrDanielChen/iPadCast/releases/latest) · [SHA256SUMS](https://github.com/MrDanielChen/iPadCast/releases/latest/download/SHA256SUMS)

iPadCast 0.2.13（构建版本 30）适用于搭载 Apple 芯片、运行 macOS 14 或更高版本的 Mac。在“访达”中双击 ZIP，将 **iPadCast.app** 拖入“应用程序”。投屏和录制无需安装 OBS 或开发工具。

如需在视频通话中共享画面，可下载 [DMG 磁盘映像](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.13/iPadCast-VirtualCamera-macOS-arm64.dmg)。将 **iPadCast** 和 **VirtualCamera4Mac** 拖入“应用程序”，然后在每台 Mac 上[启用摄像头](CAMERA.md)。

### 更新 iPadCast

**标准版 0.2.10 及以上版本**启动时会在 GitHub 上检查更新。有新版本时，请先结束录制、投屏和摄像头共享，然后在工具栏或“设置”中点按一次“**更新并重启**”。

Sparkle 会先验证更新清单和 ZIP 的签名，再解压、安装并重新打开 iPadCast。macOS 可能会请求授权。原有设置和配对信息会保留。

**从旧版升级**还需在“访达”中手动替换一次应用。

- **0.2.9**　在“设置”中点按“准备更新”，再点按“在访达中显示”。
- **0.2.8 或更早版本**　下载 [Mac 版 ZIP](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)，在“访达”中双击解压。如果仍显示旧的 PKG 安装包，请重新选择“iPadCast”→“检查更新…”。

结束录制并退出 iPadCast。将新版 **iPadCast.app** 拖入“应用程序”，选择“替换”，然后重新打开。

如果使用[内置 iPadCast Camera 的版本](CAMERA.md#embedded-ipadcast-camera)，请只用对应的摄像头专用 ZIP 更新。使用 VirtualCamera4Mac 时，直接更新标准版即可，无需重新安装 VirtualCamera4Mac。

iPadCast 采用临时签名（ad hoc），尚未通过 Apple 公证，macOS 仍可能阻止打开。请先确认来源可信，核对 SHA-256 校验值，并参阅 [Apple 的首次打开指南](https://support.apple.com/zh-cn/102445)。

## 开始投屏

1. 打开 iPadCast。如果 macOS 请求访问“本地网络”，请选择允许。
2. 解锁 iPad，用数据线连接 Mac 并选择信任这台电脑。也可以让两台设备接入同一个 Wi-Fi 网络。
3. 在 iPad 的“控制中心”打开“屏幕镜像”，选择 iPadCast 显示的接收器名称。默认名称是 Mac 的电脑名称。如果与其他接收器重名，可以在“设置”中修改“接收器名称”。
4. 首次配对时，在 iPad 上输入 Mac 显示的代码。代码会在 90 秒后失效；如果输错三次，请按 Mac 上显示的时间等待后再试。重启应用或切换连接方式后，接收器仍会记住已配对的设备。如果任一设备丢失配对信息，请重新配对。

双击画面或按 **⇧⌘H** 隐藏控件，窗口会按投屏画面的比例调整大小。旋转 iPad 或 iPhone 时，窗口也会随之调整。再次显示控件即可恢复原来的窗口大小。全屏时，画面会保持原有比例并居中显示。

要让观众只看到演示内容，请在 iPad 上的应用中选择演示模式。例如，Goodnotes 可以输出 16:9 的演示者页面，同时将编辑工具留在 iPad 上。其他应用可能会投送整个 iPad 屏幕。iPadCast 会保留原始画面比例。

**优先使用 USB** 时，AirPlay 通过 iPad 的 USB 网络接口传输。拔线后，iPadCast 会自动切换到 Wi-Fi 等待连接，当前投屏可能中断。如果画面停止更新，请在“屏幕镜像”中重新选择这台 Mac。无线投屏期间插回数据线，演示会继续使用 Wi-Fi。

如果需要拿着 iPad 走动，可以在连接前选择 **仅使用 Wi-Fi**。选择 **仅使用 USB** 后，拔线时不会自动切换到 Wi-Fi。

## 用 iPadCast 讲课

点按左侧窄栏的红圈，即可按当前设置开始录制，首次使用时也可以直接录制。将指针移到红圈上可查看已选的来源。录制视频前需先收到投屏画面或显示测试图。如只需录制麦克风的声音，请选择麦克风，并关闭画面和 iPad 音频。如果圆圈呈灰色，按 **⇧⌘R** 展开侧边栏，检查输入设备和录制设置。

讲到例题时按 **⌥⌘1**，需要重讲时按 **⌥⌘2**，口误时按 **⌥⌘3**。iPadCast 会将标记另存为 CSV 文件，保存在录制文件所在的文件夹中。

只需要时间码时，点按计时器图标，选择“开始标记计时”。配合其他录制软件时，请手动同步开始、暂停和停止。点按时间码可复制，点按数字可查看先前的标记，点按文件夹可找到 CSV。

## 界面与快捷键

在等待投屏时点按接收器名称，或随时按 **⌘,**，即可打开“设置”。点按左侧的来源图标或按 **⌘I** 可查看“视频流详情”，也可以在未投屏时选择“显示测试图”。收到画面后，点按扬声器按钮可将 iPad 音频静音。按 **⇧⌘P** 将窗口置顶，按 **⌃⌘F** 切换全屏。

点按左侧边栏顶部的箭头或按 **⇧⌘R**，即可展开或收起录制工具。收起后仍可暂停、继续和添加标记。点按红色方块会停止并保存录制文件，侧边栏随即显示结果。

在“设置”→“侧栏音量计”中选择“关闭”、“仅录制时”或“始终开启”（默认），再点按“应用更改”。窄栏里的水位会随 iPad 的播放音量升降。录制时，水位反映录音音量。如果同时录制两个声源，则显示较高的音量。录制途中更改显示方式不会影响收音或连接。

画面区域保持不透明。只有侧边栏透出桌面。开启“降低透明度”时，侧边栏会使用不透明背景。

| 操作 | 快捷键 |
| --- | --- |
| 设置 | ⌘, |
| 视频流详情 | ⌘I |
| 全屏 | ⌃⌘F |
| 隐藏或显示控件 | ⇧⌘H |
| 窗口置顶 | ⇧⌘P |
| 将 iPad 音频静音 | ⇧⌘M |
| 未投屏时显示测试图 | ⇧⌘T |
| 展开或收起录制工具 | ⇧⌘R |
| 暂停或继续录制 | ⌥⌘P |
| 停止并保存 | ⇧⌘S |
| 分别标记例题、重讲、口误 | ⌥⌘1、⌥⌘2、⌥⌘3 |

界面语言默认跟随系统。你也可以在“设置”中选择 English、繁體中文（香港）或简体中文。单独切换语言不会中断投屏。接收器开启时，更改“接收器名称”“连接方式”或“视频质量”后，点按“应用并重启接收器”会断开当前投屏。

在“设置”→“视频质量”中选择分辨率、帧率和是否允许 HEVC。默认请求 2560 × 1440、最高 30 fps，并允许使用 HEVC。还可选择 1080p、4K、60 fps，或关闭 HEVC 以使用 H.264。实际传输规格由 iPad 决定。

投屏时，点按左侧的 USB 或 Wi-Fi 图标或按 **⌘I**，即可查看分辨率、帧率、编解码器、码率和 Syphon 连接状态。如有丢帧，“视频流详情”也会显示丢帧数。画面静止时，iPad 发送的新帧较少，显示的帧率可能较低。

## 将投屏画面用作虚拟摄像头

iPadCast 支持第三方应用 [VirtualCamera4Mac v0.0.7](https://github.com/m96-chan/VirtualCamera4Mac/releases/tag/v0.0.7)。如果使用 ZIP 安装了 iPadCast，请单独下载 VirtualCamera4Mac 并移到“应用程序”。DMG 已包含这两个应用。使用虚拟摄像头无需安装 OBS，也无需付费加入 Apple 开发者计划。

1. 打开 VirtualCamera4Mac，点按菜单栏中的图标，选择“Install / Activate”。每台 Mac 都需要在“系统设置”中允许摄像头扩展。
2. 打开 iPadCast。如果已经打开，请选择“投屏”→“虚拟摄像头…”，再点按圆形箭头按钮重新检查。如果仍然显示设置步骤，请先完成录制，再退出并重新打开 iPadCast。
3. 开始投屏，或在等待投屏时按 **⇧⌘T** 显示测试图。选择“投屏”→“虚拟摄像头…”→“启动虚拟摄像头”。
4. 在通话中选择 **VirtualCamera4Mac**，另选麦克风，并在加入通话前查看预览。结束通话后，请选择“投屏”→“停止虚拟摄像头”。仅结束通话可能不会停止共享。

有关授权及移除扩展的步骤，请参阅[摄像头设置](CAMERA.md)。

### 单独签名的内置扩展版

[单独签名的版本](CAMERA.md#embedded-ipadcast-camera)内置 **iPadCast Camera**。标准版 ZIP 和 DMG 均使用 VirtualCamera4Mac。

## 在 iPadCast 中录制

1. 如需先调整设置，按 **⇧⌘R** 展开录制工具，或在等待投屏时选择“仅录音…”。如果未显示“录制默认设置”，点按齿轮打开。摄像机开关控制画面，开启时录制 MOV，关闭时仅录制 WAV。扬声器开关控制 iPad 音频。图标移到右边代表开启，移到左边并加上斜线代表关闭。
2. 选择输入设备和“均衡”或“高保真”。均衡会减少噪声并稳定音量，高保真默认为 0 dB，仅调整增益。点按滑块图标，选择“测试并调校”并允许访问麦克风。先安静 2 秒，再正常发声 5 秒。可以用同一片段比较两种模式。两者会分别保留设置。
3. 如需录制 iPad 的声音，打开“iPad 音频”，展开“iPad 音量”，再点按波形按钮“测试 iPad”，并在 iPad 上播放片段。将扬声器静音后仍会录制 iPad 音频。如只需 iPad 的声音，请在麦克风菜单中选择“关闭”。
   选择“iPad 画面”并开启麦克风和“iPad 音频”后，可以在“录制选项”开启“人声与 iPad 分轨”。点击 MOV 旁的 ⓘ 可查看格式、容量和音轨顺序。同一个 MOV 默认播放第 1 轨混音。Resolve 等剪辑软件导入时可能会同时启用三轨，造成声音叠加。使用混音时只启用第 1 轨。剪辑时将第 1 轨静音，再启用第 2 轨人声和第 3 轨 iPad 音频，即可分别调整音量。
   使用 Resolve 时，也可以在录制后的声音检查完成时点按“剪辑副本”。只导入文件名以“- Resolve.mov”结尾的副本，即可获得人声和 iPad 两轨，原文件会保留。
4. 确认“保存到”的文件夹。如需保留应用效果前的原声，请在“录制选项”开启“另存原声 WAV”。默认文件夹为 `~/Movies/iPadCast`。
5. 点按“完成”保存默认设置，以后可以点按齿轮或前往“设置 → 录制 → 录制默认设置”更改。点按“开始录制”或“开始录音”。如果侧边栏已收起，点按红圈即可开始。按 **⌥⌘P** 暂停或继续，点按方形停止按钮或按 **⇧⌘S** 停止并保存。iPadCast 会检查前 30 秒的声音，展开收音结果可查看其他提醒和峰值。

MOV 只包含 iPad 画面，使用 H.264 编码。MOV 和 WAV 均使用 48 kHz、24 位 PCM 立体声混音。详见[音频说明](AUDIO.md)。

录制中遇到可恢复的 MOV 写入错误时，iPadCast 会尝试续录一次，文件名以 **Part 2.mov** 结尾。点按“在访达中显示”可找到可播放的片段，请检查衔接处是否有定格或缺帧。设备断开或存储空间不足时，录制仍会停止。

排查中断时，选择**帮助 → 导出录制诊断日志…**。本机保留最近 20 条异常和恢复记录，包括发生时间、录制时长、版本、错误码和处理结果。日志不含音视频、文件路径或设备标识，也不会自动上传。在 GitHub 反馈问题前，请先检查要分享的内容。

## 配合 OBS 录制

在 OBS 添加 Syphon Client 并选择 iPadCast。直接在 OBS 切换场景、调整音频和录制。独立计时器只在本机保存 CSV。详见 [Syphon 设置](OBS.md)。

## 在 iPad 上绘画

绘画时，在 Mac 上双击投屏画面即可隐藏控件。再次双击即可恢复。

<p align="center">
  <a href="Docs/Images/Victoria-Harbour.png"><img src="Docs/Images/Victoria-Harbour.png" width="420" alt="在 iPad 上画出维多利亚港的天际线和天星小轮，Mac 同步显示画作。"></a>
</p>

[维港插画海报](Docs/Images/Victoria-Harbour.png) · [iPadCast 横幅](Docs/Images/iPadCast.png)

## 在 macOS 上构建

需要一台支持 Metal、运行 macOS 14 或更高版本的 Mac。请安装包含 Swift 6 的 macOS 命令行工具，以及包含 `Syphon.framework` 的 OBS。

首次构建需要联网。脚本会下载指定版本的接收器和 RNNoise 源代码，核对校验值，再在 `.build/` 下编译。生成的应用已内嵌 Syphon，无需安装 OBS 即可投屏或录制。

如需原生 Liquid Glass 效果和新版窗口圆角，请使用 macOS 26 SDK 及 Swift 6.2 或更高版本。运行 `xcrun --show-sdk-version` 可查看当前 SDK 版本。最低部署版本仍为 macOS 14。在较早的系统上，录制工具面板使用标准系统材质。视频画面和 Syphon 输出均不添加玻璃效果或圆角遮罩。

```sh
Scripts/build.sh
open .build/iPadCast.app
```

脚本使用临时签名，适合在构建应用的 Mac 上开发和测试。如需使用其他框架目录，请将 `OBS_FRAMEWORKS` 设为包含 `Syphon.framework` 的文件夹路径。

`Scripts/build.sh` 会调用 `Scripts/build-sparkle.sh` 校验并嵌入 Sparkle 2.11.1。日常构建无需使用发布密钥。

### 发布标准版

测试通过后，在发布用的 Mac 上依次执行以下脚本。

```sh
Scripts/package.sh
Scripts/package-virtual-camera.sh
Scripts/sign-release.sh
```

`Scripts/sign-release.sh [dist-dir]` 使用发布维护者“登录”钥匙串中 `com.mrdanielchen.iPadCast` 账户的密钥，为最终的 ZIP 和更新清单签名。私钥应保留在钥匙串中，切勿提交到仓库或随版本发布。

只将 `iPadCast-macOS-arm64.zip`、`iPadCast-VirtualCamera-macOS-arm64.dmg`、`appcast.xml` 和 `SHA256SUMS` 上传到对应的 GitHub 版本，标记为 **Latest**，以便应用获取更新清单。签名后请勿修改 ZIP。上传 PKG 会让旧版再次提供被系统拦截的安装包。

## 验证

请登录 Mac 的图形桌面，在“应用程序”文件夹中安装 OBS 33.0.3，并准备 Python 3.10 或更高版本、aiohttp、包含 libx264 和 libx265 的 FFmpeg，以及 ffprobe。然后运行 `Scripts/test.sh`。

测试涵盖连接方式切换、配对信息保存、界面语言、本地接收器套接字、音频解码、模拟 OBS 控制、VideoToolbox、Syphon、实际的 OBS Syphon 插件和应用签名。

要从 iPad 发送端开始检查画质，请在构建后运行 `swift Scripts/ColorChart.swift .build/iPadCast-sRGB.png`。将生成的 PNG 原图传到 iPad，在“照片”中横屏打开。前三行色块标注了 sRGB 数值。先比较色块中心的颜色，再单独检查细线。应用内的测试图只检查 Mac 端的输出。

另请参阅[开发交接与验证记录](HANDOFF.md)、[接收器依赖与本地存储](THIRD-PARTY-receiver.md)和 [Syphon 许可声明](THIRD-PARTY-video.md)。
