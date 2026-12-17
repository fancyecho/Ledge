# Ledge 设计文档

> 克制、跟手、媲美苹果原生质感的 macOS 刘海灵动岛（SwiftUI + AppKit，零第三方依赖）。

## 1. 设计原则

- **单一材质隐喻**：屏幕顶部仅保留「纯黑硬件光学延伸」这一种材质语言，展开与横幅态通过 `0.5pt` 极微弱内高光描边在深色背景下保持锐利硬件轮廓。
- **物理惯性而非线性过渡**：采用基于质量、刚度与阻尼的 `interpolatingSpring`（展开 `mass: 0.9 / stiffness: 360 / damping: 27`、收起 `mass: 0.85 / stiffness: 420 / damping: 35`），配合零延迟 `3.2pt` 光学微模糊与零销毁持久视图树，实现有机微过冲与高速打断零闪烁，并尊重系统「减弱动态效果」。
- **唯一英雄封面（Zero-Ghosting Hero Layer）**：全岛只存在一个 `HeroArtworkLayer`，在常驻左翼（22×22 / r=6）、切歌横幅（32×32 / r=8）与展开播放器（56×56 / r=12）之间以精确锁定坐标连续飞渡缩放，杜绝重影与错位。
- **物理跟手操纵**：触控板双指上下拖拽直接按位移插值宽高、圆角与内容显隐，松手继承手指初速度；左右滑跟手切歌；音量/亮度推至 0% / 100% 边界时提供弹性拉伸与分级轻触感反馈；点击岛外自动收起。

## 2. 技术结构

```
Sources/Ledge
├─ App/        LedgeApp（菜单栏）· AppDelegate · AppSettings · Preferences · HotKey · DebugHooks
├─ Island/     IslandController（状态机 / 速度门控悬停 / 连续双指手势 / 边界弹性）
│              BannerQueue（横幅优先级与排队）· SwipeGesture（双指手势判定，纯计算）
│              IslandModel（布局插值 / PointerVelocity）· IslandPanel（NSPanel + 分级 Haptics）
│              NotchSpace（SkyLight 私有顶层空间）· AirDrop · TrayStore（持久化暂存区 + 清空撤销）
│              Views/（IslandView + HeroArtworkLayer / ExpandedIslandView / BannerViews / AirDropViews /
│                      IslandComponents / IslandStyle）
├─ System/     SystemVolume · DisplayBrightness · KeyboardBacklight · MediaKeyTap
│              NowPlayingService · BluetoothMonitor · PowerMonitor
│              MicrophoneMonitor（真实物理麦克风监听 + 全局硬静音）
│              AudioSpectrumTap（CoreAudio Global Process Tap + 1024 点 AGC FFT）
│              LyricsService（LRCLIB LRC 解析与缓存）· FullScreenMonitor（全屏视频自动避让）
├─ Services/   Updater（GitHub Releases Ed25519 签名校验自动更新）
└─ Views/      SettingsView（通用 / 灵动岛 / 帮助）· OnboardingView（首次启动引导）
               Permissions（权限状态与入口）· HostingContainer
Sources/LedgeMediaHelper   加载于 /usr/bin/perl 的 MediaRemote 桥接动态库
```

## 3. 设计系统

岛内视图只从 `Island/Views/IslandStyle.swift` 取值，不再各写各的数字：

- **字号**：`IslandType` 四级（caption 10 / footnote 11 / body 12.5 / headline 13.5），层级主要靠字重区分。SF Symbol 图标尺寸属于图形决策，可以另取。
- **文字强调**：`.ink(.primary / .secondary / .tertiary / .quaternary)`。最低一级在黑底上也有 4.5:1 以上的对比度；系统开启「增强对比度」时，后三级会各提一档。
- **动效**：`IslandMotion` 的命名预设（open / close / hover / stretch / kick / press / settle / swap / highlight / tracking / meter / ambient / exit / release）。「减弱动态效果」只在这一处统一处理。
- **横幅**：由 `BannerQueue` 决定先后。用户刚触发的操作和低电量会立即显示；其余横幅排队，过时自动丢弃；被打断的重要横幅会补回剩余时长。

视觉改动可以离屏渲染成 PNG 检查：`LEDGE_SNAP_DIR=/tmp/ledge-snaps swift test --filter SnapshotRenders`。
