import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings.shared
    private(set) var island: IslandController?
    private var islandHotKey: GlobalHotKey?
    private var settingsWindow: NSWindow?
    private var settingsTabs: NSTabViewController?
    private var defaultsObserver: NSObjectProtocol?
    private var debugObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Pref.register()

        let islandHotKey = GlobalHotKey(id: 3) { [weak self] in self?.island?.toggleExpanded() }
        self.islandHotKey = islandHotKey
        settings.islandHotKeyRegistrar = { [weak islandHotKey] combo in islandHotKey?.register(combo) ?? .unavailable }

        applyIslandPreference()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyIslandPreference() }
        }

        syncSettingsTabTitlesOnLocaleChange()

        #if DEBUG
        debugObserver = installDebugHooks()
        #endif

        Updater.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        island?.shutdown()
    }

    /// Settings is a window of pages under a toolbar of tabs.
    func showSettings(_ tab: SettingsTab = .general) {
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            for page in SettingsTab.allCases {
                let hosting = NSHostingController(rootView: SettingsPane(tab: page)
                    .environment(settings)
                    .environment(Updater.shared))
                hosting.sizingOptions = .preferredContentSize
                hosting.title = page.title
                let item = NSTabViewItem(viewController: hosting)
                item.label = page.title
                item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.title)
                tabs.addTabViewItem(item)
            }
            tabs.selectedTabViewItemIndex = tab.rawValue
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.center()
            settingsTabs = tabs
            settingsWindow = window
        }
        settingsTabs?.selectedTabViewItemIndex = tab.rawValue
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func applyIslandPreference() {
        let enabled = UserDefaults.standard.bool(forKey: Pref.islandEnabled)
        if enabled, island == nil {
            let island = IslandController()
            island.onOpenSettings = { [weak self] tab in self?.showSettings(tab) }
            self.island = island
        } else if !enabled, let island {
            island.shutdown()
            self.island = nil
        }
    }

    private func syncSettingsTabTitlesOnLocaleChange() {
        withObservationTracking {
            _ = settings.isChinese
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                for (index, item) in (self.settingsTabs?.tabViewItems ?? []).enumerated() {
                    item.label = SettingsTab(rawValue: index)?.title ?? item.label
                    item.viewController?.title = item.label
                }
                self.syncSettingsTabTitlesOnLocaleChange()
            }
        }
    }
}
