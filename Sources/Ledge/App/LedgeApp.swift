import SwiftUI

@main
struct LedgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Pref.showsMenuBarIcon) private var showsMenuBarIcon = true

    var body: some Scene {
        MenuBarExtra("Ledge", systemImage: "rectangle.topthird.inset.filled", isInserted: isInserted) {
            MenuBarContent(app: appDelegate)
                .environment(AppSettings.shared)
                .environment(Updater.shared)
        }
    }

    /// The first time the icon is switched off while Ledge runs, SwiftUI answers by writing `true`
    /// back, which would flip the switch in Settings right on again. Only its `false` means anything:
    /// someone dragged the icon out of the menu bar.
    private var isInserted: Binding<Bool> {
        Binding(get: { showsMenuBarIcon }, set: { if !$0 { showsMenuBarIcon = false } })
    }
}

private struct MenuBarContent: View {
    let app: AppDelegate
    @Environment(AppSettings.self) private var settings
    @Environment(Updater.self) private var updater
    @AppStorage(Pref.islandEnabled) private var islandEnabled = true

    var body: some View {
        Button(tr("展开 / 收起灵动岛", "Toggle Notch Island")) {
            app.island?.toggleExpanded()
        }
        .keyboardShortcut(settings.islandHotKey?.keyboardShortcut)
        .disabled(!islandEnabled)

        Toggle(tr("刘海灵动岛", "Notch Island"), isOn: $islandEnabled)
        Divider()

        Button(tr("设置…", "Settings…")) { app.showSettings() }
            .keyboardShortcut(",")

        if let release = updater.availableRelease {
            Button(tr("安装更新 \(release.version)…", "Install Update \(release.version)…")) {
                Task { await updater.install(release) }
            }
        } else {
            Button(tr("检查更新…", "Check for Updates…")) {
                app.showSettings(.general)
                Task { await updater.check(userInitiated: true) }
            }
        }

        Divider()
        Button(tr("退出 Ledge", "Quit Ledge")) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
