import SwiftUI

/// First launch: what the island does, the gestures nobody would find on their own, and the
/// permissions, each asked for with its reason instead of a system prompt out of nowhere.
struct OnboardingView: View {
    let finish: () -> Void
    @Environment(AppSettings.self) private var settings
    @State private var page: Page

    init(startingAt page: Page = .welcome, finish: @escaping () -> Void) {
        _page = State(initialValue: page)
        self.finish = finish
    }

    enum Page: Int, CaseIterable {
        case welcome, gestures, permissions
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case .welcome: welcome
                case .gestures: gestures
                case .permissions: permissions
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 36)
            .padding(.top, 40)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)),
                                    removal: .opacity.combined(with: .offset(x: -24))))
            .id(page)

            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
        }
        .frame(width: 540, height: 500)
        .animation(.smooth(duration: 0.3), value: page)
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text(tr("欢迎使用 Ledge", "Welcome to Ledge"))
                .font(.largeTitle.weight(.semibold))
            Text(tr("刘海变成一座灵动岛：正在播放、音量与亮度、设备电量、麦克风和隔空投送，都在它里面。",
                    "Your notch becomes an island: what's playing, volume and brightness, device batteries, your microphone and AirDrop all live in it."))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("几个手势", "A few gestures"))
                .font(.title.weight(.semibold))
            GestureRow(symbol: "cursorarrow.motionlines",
                       title: tr("指针停在刘海上，或点击它", "Rest the pointer on the notch, or click it"),
                       detail: tr("展开灵动岛；移开指针或点击别处就收起", "Opens the island; move away or click elsewhere to close"))
            GestureRow(symbol: "hand.draw",
                       title: tr("在刘海上双指下拉 / 上推", "Two fingers down / up on the notch"),
                       detail: tr("跟着手指展开或收起", "Opens or closes it under your fingers"))
            GestureRow(symbol: "arrow.left.arrow.right",
                       title: tr("双指左右滑", "Two fingers left or right"),
                       detail: tr("切到上一首 / 下一首", "Previous / next track"))
            GestureRow(symbol: "tray.and.arrow.down",
                       title: tr("把文件、图片或链接拖向刘海", "Drag files, images or links to the notch"),
                       detail: tr("左边松手放进暂存区，右边松手隔空投送", "Drop left to keep it in the Tray, right to AirDrop it"))
            GestureRow(symbol: "keyboard",
                       title: settings.islandHotKey?.displayString ?? tr("快捷键", "Shortcut"),
                       detail: tr("随时展开 / 收起；可在设置里更改", "Opens and closes it anytime; change it in Settings"))
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("权限", "Permissions"))
                .font(.title.weight(.semibold))
            Text(tr("都可以稍后在「设置 › 通用」里更改。缺少某项时，只有对应的功能会停用。",
                    "You can change these later in Settings › General. Without one, only its feature stops."))
                .foregroundStyle(.secondary)
            Form {
                ForEach(Permission.allCases) { PermissionRow(permission: $0) }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .padding(.horizontal, -20)
        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(Page.allCases, id: \.self) { item in
                    Circle()
                        .fill(item == page ? Color.primary : Color.secondary.opacity(0.35))
                        .frame(width: 6, height: 6)
                }
            }
            Spacer()
            if page != .welcome {
                Button(tr("返回", "Back")) { page = Page(rawValue: page.rawValue - 1) ?? .welcome }
                    .controlSize(.large)
            }
            Button(page == .permissions ? tr("开始使用", "Get Started") : tr("继续", "Continue")) {
                if let next = Page(rawValue: page.rawValue + 1) { page = next } else { finish() }
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}

private struct GestureRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }
}
