# Ledge 设计文档

> 克制、跟手、媲美苹果原生质感的 macOS 刘海灵动岛（SwiftUI + AppKit，零第三方依赖）。

## 1. 设计原则

- **单一材质隐喻**：屏幕顶部仅保留「纯黑硬件光学延伸」这一种材质语言，展开与横幅态通过 `0.5pt` 极微弱内高光描边在深色背景下保持锐利硬件轮廓。
- **物理惯性而非线性过渡**：采用基于质量、刚度与阻尼的 `interpolatingSpring`（展开 `mass: 0.9 / stiffness: 360 / damping: 27`、收起 `mass: 0.85 / stiffness: 420 / damping: 35`），配合零延迟 `3.2pt` 光学微模糊与零销毁持久视图树，实现有机微过冲与高速打断零闪烁。
- **唯一英雄封面（Zero-Ghosting Hero Layer）**：全岛只存在一个 `HeroArtworkLayer`，在常驻左翼（22×22 / r=6）、切歌横幅（32×32 / r=8）与展开播放器（64×64 / r=14）之间以精确锁定坐标连续飞渡缩放，杜绝重影与错位。
- **物理跟手操纵**：触控板双指上下拖拽直接按位移插值宽高、圆角与内容显隐，松手继承手指初速度；左右滑跟手切歌；音量/亮度推至 0% / 100% 边界时提供弹性拉伸与分级轻触感反馈；点击岛外自动收起。
- **不挡、不断、不重复**：物理刘海会盖住它后面的一切，所以横幅的两翼由内容自己量宽度，岛再长到合适的尺寸；放不下的名字让位给图标，不显示半截。菜单栏里已有的日期和电量，岛里不再重复。
- **指针过来是有目的的**：带按钮的横幅不会因悬停而展开；拖动进度条或音量条时，指针离开岛也不收起；悬停展开后，麦克风按钮仍在指针底下。

## 2. 技术结构

```
Sources/Ledge
├─ App/        LedgeApp（菜单栏）· AppDelegate · AppSettings · Preferences · HotKey · DebugHooks
├─ Island/     IslandController（状态机 / 速度门控悬停 / 连续双指手势 / 边界弹性）
│              BannerQueue（横幅优先级与排队）· SwipeGesture（双指手势判定，纯计算）
│              IslandModel（布局插值 / PointerVelocity）· IslandPanel（NSPanel + 分级 Haptics）
│              NotchSpace（SkyLight 私有顶层空间）· AirDrop · TrayStore（持久化暂存区 + 清空撤销）
│              Views/（IslandView + HeroArtworkLayer / ExpandedIslandView / BannerViews / AirDropViews /
│                      IslandComponents / Wings（两翼布局与自适应宽度）/ AirDropGlyph / IslandStyle）
├─ System/     SystemVolume · DisplayBrightness · KeyboardBacklight · MediaKeyTap
│              NowPlayingService · BluetoothMonitor · PowerMonitor
│              MicrophoneMonitor（真实物理麦克风监听 + 全局硬静音）
│              AudioSpectrumTap（CoreAudio Global Process Tap + 1024 点 AGC FFT）
│              LyricsService（LRCLIB LRC 解析与缓存）· FullScreenMonitor（全屏视频自动避让）
├─ Services/   Updater（GitHub Releases Ed25519 签名校验自动更新）
└─ Views/      SettingsView（通用 / 灵动岛 / 帮助）· OnboardingView（首次启动引导，直接在真的岛上试手势）
               Permissions（权限状态与入口）· HostingContainer
Sources/LedgeMediaHelper   加载于 /usr/bin/perl 的 MediaRemote 桥接动态库
```

## 3. 设计系统

岛内视图只从 `Island/Views/IslandStyle.swift` 取值，不再各写各的数字：

- **字号**：`IslandType` 三级（small 11 / body 13 / title 15），每级差 2pt；title 只给歌名。SF Symbol 图标尺寸属于图形决策，可以另取。
- **尺寸**：`IslandMetrics` 统一边距与播放器各部分的大小。展开后的两翼、播放器、暂存区和投放区共用 18pt 边距，封面与右侧的歌名、按钮等高。
- **播放器**：两翼左边是声音从哪来（App），右边是到哪去（输出设备）。画面里只有进度条一根长条，音量平时是图标，悬停才展开。没有时长的直播不留空行。
- **文字强调**：`.ink(.primary / .secondary / .tertiary / .quaternary)`。最低一级在黑底上也有 4.5:1 以上的对比度；系统开启「增强对比度」时，后三级会各提一档。
- **动效**：`IslandMotion` 的命名预设（open / close / hover / stretch / kick / press / settle / swap / highlight / tracking / meter / ambient / exit / release）。「减弱动态效果」在这里把弹簧换成短缓动；会自己一直动的内容（波形、滚动标题、投送波纹）在各自的视图里停住。
- **横幅**：由 `BannerQueue` 决定先后。用户刚触发的操作和低电量会立即显示；其余横幅排队，过时自动丢弃；被打断的重要横幅会补回剩余时长。

- **App 图标**：黑、白、一个形状。波形与岛上一样是 6 根；岛上的颜色来自专辑封面，不来自 Ledge。

视觉改动可以离屏渲染成 PNG 检查（中英文各一套，红色是物理刘海的位置，任何内容都不该落在下面）：`LEDGE_SNAP_DIR=/tmp/ledge-snaps swift test --filter SnapshotRenders`。
