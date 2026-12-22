import SwiftUI

/// What has been tried on the real island while the guide is open.
@Observable
final class OnboardingCoach {
    private(set) var tried: Set<IslandInteraction> = []

    func record(_ interaction: IslandInteraction) {
        guard !tried.contains(interaction) else { return }
        withAnimation(IslandMotion.open) { _ = tried.insert(interaction) }
    }
}

/// First launch: what the island does, its gestures tried out on the island itself, which is already
/// up there, and the permissions, each asked for with its reason instead of a system prompt out of
/// nowhere.
struct OnboardingView: View {
    /// Makes the notch swell, to show where to look.
    let beckon: () -> Void
    let finish: () -> Void
    @Environment(AppSettings.self) private var settings
    @Environment(OnboardingCoach.self) private var coach
    @State private var page: Page

    init(startingAt page: Page = .welcome, beckon: @escaping () -> Void = {}, finish: @escaping () -> Void) {
        _page = State(initialValue: page)
        self.beckon = beckon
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
            Text(tr("音乐、音量、耳机电量、麦克风，还有随手要传的文件，都收进刘海里。",
                    "Music, volume, headphone batteries, your microphone and the files you're about to send, all in the notch."))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(tr("抬头试试", "Look up and try it"), systemImage: "arrow.up")
                .font(.title.weight(.semibold))
            Text(tr("灵动岛已经在屏幕顶部了。做到一项，这里就打一个勾。",
                    "The island is already at the top of your screen. Each one you do gets a check mark here."))
                .foregroundStyle(.secondary)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 18) {
                TryRow(step: .opened, symbol: "cursorarrow.motionlines",
                       title: tr("把指针停在刘海上", "Rest the pointer on the notch"),
                       detail: tr("展开。移开，或点别处，就收起", "Opens it. Move away or click elsewhere to close"))
                TryRow(step: .pulled, symbol: "hand.draw",
                       title: tr("在刘海上双指下拉、上推", "Two fingers down or up on the notch"),
                       detail: tr("跟着手指展开、收起", "Opens and closes it under your fingers"))
                TryRow(step: .skipped, symbol: "arrow.left.arrow.right",
                       title: tr("放着音乐时，双指左右滑", "With music on, two fingers left or right"),
                       detail: tr("上一首、下一首", "Previous and next track"))
                TryRow(step: .dropped, symbol: "tray.and.arrow.down",
                       title: tr("把右边这张卡片拖到刘海", "Drag this card to the notch"),
                       detail: tr("左半边暂存，右半边隔空投送", "Left half keeps it, right half AirDrops it")) {
                    SampleCard()
                }
                TryRow(step: .shortcut, symbol: "keyboard",
                       title: tr("按下", "Press") + " " + (settings.islandHotKey?.displayString ?? tr("快捷键", "the shortcut")),
                       detail: tr("随时展开、收起，可在设置里更改", "Opens and closes it anytime. Change it in Settings"))
            }
            .padding(.top, 24)
        }
        .task {
            // Once the page has settled, so the movement up there is the only one.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            beckon()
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

/// One thing to try on the island; its symbol turns into a check mark once it has been done.
private struct TryRow<Accessory: View>: View {
    let step: IslandInteraction
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var accessory: Accessory
    @Environment(OnboardingCoach.self) private var coach

    var body: some View {
        let isDone = coach.tried.contains(step)
        HStack(spacing: 14) {
            Image(systemName: isDone ? "checkmark.circle.fill" : symbol)
                .font(.title2)
                .foregroundStyle(isDone ? Color.green : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            accessory
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone ? tr("已完成", "Done") : "")
    }
}

extension TryRow where Accessory == EmptyView {
    init(step: IslandInteraction, symbol: String, title: String, detail: String) {
        self.init(step: step, symbol: symbol, title: title, detail: detail) { EmptyView() }
    }
}

/// Something harmless to drag to the notch: a link to Ledge's own page.
private struct SampleCard: View {
    private static let link = URL(string: "https://github.com/fancyecho/Ledge")!

    var body: some View {
        Label(tr("拖我", "Drag me"), systemImage: "link")
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
            .onDrag { NSItemProvider(object: Self.link as NSURL) }
            .accessibilityHint(tr("拖到屏幕顶部的刘海", "Drag to the notch at the top of the screen"))
    }
}
