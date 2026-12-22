<p align="center"><img src="docs/icon.png" width="128" alt="Ledge icon"></p>

<h1 align="center">Ledge</h1>

<p align="center">克制、跟手、媲美苹果原生质感的 macOS 刘海灵动岛（SwiftUI + AppKit，零第三方依赖）。</p>

## 功能亮点

- **原生级物理动效与零重影形变**：基于质量/刚度/阻尼调校的 `interpolatingSpring` 弹簧、零延迟 `3.2pt` 光学微模糊与唯一 `HeroArtworkLayer`，封面在常驻翼、切歌横幅与展开播放器之间丝滑飞渡，零重影、零闪烁；开启系统「减弱动态效果」后，波形、滚动标题和波纹都会停下来。
- **双指实时跟手操纵**：在刘海上双指上下拉实时跟手展开/收起（松手继承手指初速度），双指左右拖跟手切歌；点击岛外自然收起，拖动进度条或音量条时不会中途收起；全链路配克制的分级触控板反馈。
- **速度门控悬停 + 全屏视频自动避让**：快速划过菜单栏不误触，指针减速停靠刘海迅速展开；全屏看视频或游戏时自动隐藏常驻态与悬停展开（仍响应音量/亮度 HUD 与快捷键）。
- **正在播放、真实 FFT 律动与单行实时歌词**：
  - 6 柱 Retina 像素对齐波形，默认 0% CPU Core Animation 运行；
  - 可在设置开启 **CoreAudio Process Tap 1024 点自适应增益（AGC）真实音频 FFT 律动**，鼓点起伏精准、静音时自然回落为安静圆点；
  - 可在设置开启 **单行实时歌词**（通过 LRCLIB 同步，通用支持 Apple Music / Spotify / 网易云等），克制贴合刘海下沿。
- **会议麦克风指示与一键全局硬静音**：通话或录音时自动亮起橙色麦克风（精准过滤虚拟/聚合音频设备），点一下即可全局硬件静音/开启。
- **双落点暂存区与隔空投送**：拖文件、图片或链接向刘海靠近时展开双落点——**左侧松手暂存**进刘海暂存区（展开后随时拖出到其他 App 或点按复制），**右侧松手立刻隔空投送**。
- **没在播放时也有用**：展开后可以回到上次播放的 App，或直接选文件、用剪贴板里的内容暂存和投送。
- **纯净系统 HUD 与锁屏常驻**：音量 / 亮度 / 键盘背光默认纯净单色进度条（可选随音量变色），支持拖动微调与 0% / 100% 边界弹性拉伸；蓝牙 AirPods 电量、音频输出快速切换、插拔电源提示；锁屏常驻并自动隐藏隐私内容。
- **不占菜单栏**：菜单栏图标可以隐藏，右键点刘海或再次打开 Ledge 就能回到设置。
- **中文 / English** 实时切换，支持 GitHub Releases Ed25519 签名校验自动更新。

## 安装

1. 从 [Releases](https://github.com/fancyecho/Ledge/releases/latest) 下载 `Ledge-x.y.z.zip`，解压后将 `Ledge.app` 拖入「应用程序」。
2. 首次打开若被 macOS 拦截（未经 Apple 公证），任选其一放行：
   - 前往「系统设置 → 隐私与安全性」底部点击「仍要打开」；或
   - 终端执行：
     ```bash
     xattr -dr com.apple.quarantine /Applications/Ledge.app
     ```
3. 后续版本支持应用内一键检查并安装更新（经 Ed25519 签名校验）。

需要 macOS 26 或更高版本。

## 从源码构建

需要 Xcode 26+（Swift 6.2）。

```bash
scripts/build.sh release --run
```

```bash
swift test
```

把关键界面渲染成 PNG，用于检查视觉改动（红色区域是物理刘海，内容不该落在下面）：

```bash
LEDGE_SNAP_DIR=/tmp/ledge-snaps swift test --filter SnapshotRenders
```
