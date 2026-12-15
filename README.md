# 智能提词器 (SmartTeleprompter for iOS)

一款面向 iPhone 视频口播拍摄的原生 SwiftUI 智能提词器 App，内置高清相机与顶部悬浮提词框，支持 **AI 语音跟随自动滚动** 与 **字幕大小实时调节**。

## 核心功能

- **顶部悬浮提词框**：默认紧贴 iPhone 前置镜头 / 灵动岛下方，拍摄时视线自然直视镜头；支持自由拖拽移动与底部把手拖拽调整高度。
- **AI 语音跟随滚动**：
  - 使用单条 `AVCaptureSession` 同时驱动高清录像（`AVCaptureMovieFileOutput`）和实时音频采集（`AVCaptureAudioDataOutput`），将麦克风采样直接送入 `SFSpeechAudioBufferRecognitionRequest`，避免录像与语音识别争夺麦克风。
  - 内置前向滑动窗口 + 编辑距离模糊对齐引擎（`VoiceAlignmentEngine`），容忍口语停顿与同音识别误差，已读文字自动变暗、当前句高亮推进。
  - 优先使用端侧离线语音识别，每 50 秒自动无感续连，突破苹果单次识别 60 秒时长限制。
  - 点击任意句子即可手动跳转；也支持切换为「匀速自动滚动」模式。
- **字幕大小与外观调节**：
  - 提词框顶部提供 `A-` / `A+` 一键微调。
  - 支持在提词框上直接**双指捏合缩放**字号（14pt ~ 52pt）。
  - 设置面板支持调节字号、背景透明度、框高、行间距、识别语言（中/英）、开拍倒计时（0/3/5 秒）以及镜像翻转模式。
- **高清拍摄与自动存相册**：支持 1080p 录像、前后摄像头切换、视频防抖、录制完毕自动写入 iPhone 系统相册。

---

## Windows + iPhone 安装指南（无需 Mac）

本项目已配置 GitHub Actions 云端自动编译脚本（`.github/workflows/build-ios-ipa.yml`），按以下 3 步即可免费编出安装包并装到你的 iPhone：

### 第 1 步：上传代码到 GitHub 并触发云端编译
1. 在 GitHub 上新建一个仓库（推荐 **Public 公开仓库**，GitHub Actions 免费额度不限次数；Private 私有仓库每月也自带 2000 分钟额度）。
2. 在 Windows 上将本文件夹推送到你的 GitHub 仓库（确保分支名为 `main` 或 `master`）：
   ```powershell
   git init
   git add .
   git commit -m "Initial SmartTeleprompter iOS app"
   git branch -M main
   git remote add origin https://github.com/你的用户名/你的仓库名.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库页面，点击顶部的 **Actions** 标签页，可以看到 **Build iOS Unsigned IPA** 正在自动运行（约 1~2 分钟）。
   - 如果需要手动重新触发，点击左侧 `Build iOS Unsigned IPA` -> 右侧 `Run workflow`。
4. 运行变绿后，点进去在底部 **Artifacts** 区域下载 `SmartTeleprompter-unsigned-ipa`，解压得到 `SmartTeleprompter-unsigned.ipa`。

### 第 2 步：在 Windows 上用 Sideloadly 安装到 iPhone
1. 在 Windows 电脑上安装以下两个免费官方组件（注意选择网页版安装包，不要用微软商店版）：
   - **iTunes（非 Microsoft Store 版）** + **iCloud（非 Microsoft Store 版）**
   - **Sideloadly**（官网 `sideloadly.io` 下载 Windows 64-bit 版）
2. 用数据线将 iPhone 连接到 Windows 电脑，在手机上点击「信任此电脑」。
3. 打开 **Sideloadly**：
   - 将解压出的 `SmartTeleprompter-unsigned.ipa` 拖入左侧 IPA 图标框。
   - 确认 `iDevice` 已识别出你的 iPhone。
   - 在 `Apple ID` 处输入你的 Apple ID，点击 **Start**（首次会要求输入密码及双重认证验证码）。
4. 等待进度条显示 `Done`，手机桌面就会出现 **智能提词器** 图标。

### 第 3 步：在 iPhone 上信任证书并开启权限
1. 打开 iPhone **设置 -> 通用 -> VPN与设备管理**，找到你的 Apple ID 开发者证书并点击 **信任**。
2. 如果是 iOS 16 及以上首次自签安装，还需要进入 **设置 -> 隐私与安全性 -> 开发者模式** 开启并按提示重启手机。
3. 打开 **智能提词器**，依次允许 **相机、麦克风、语音识别、相册** 权限即可开始拍摄！

> **关于 7 天续签提示**：使用免费个人 Apple ID 签名安装的 App 有效期为 7 天；Sideloadly 支持开启 Wi-Fi 自动续签，只需电脑和手机在同一 Wi-Fi 下即可自动续期，无需重新配置。

---

## 如果后续有 Mac（Xcode 本地运行）
直接双击 `SmartTeleprompter.xcodeproj`，在 `Signing & Capabilities` 中选择你的 Apple ID Team 并修改 `Bundle Identifier`，连接 iPhone 后按 `Cmd + R` 即可运行。
