import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// For views (Help's "show the guide again") that need the app; set once launching finishes.
    private(set) static weak var shared: AppDelegate?

    let settings = AppSettings.shared
    private(set) var island: IslandController?
    private var islandHotKey: GlobalHotKey?
    private var settingsWindow: NSWindow?
    private var settingsTabs: NSTabViewController?
    private var settingsPages: [(tab: SettingsTab, hosting: NSHostingController<AnyView>)] = []
    private var onboardingWindow: NSWindow?
    private var onboardingCoach: OnboardingCoach?
    private var defaultsObserver: NSObjectProtocol?
    private var debugObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Pref.register()
        Self.shared = self
        let showsGuide = settings.isFirstLaunch && !UserDefaults.standard.bool(forKey: Pref.onboardingShown)
        if showsGuide {
            // The guide explains Accessibility before macOS asks for it.
            UserDefaults.standard.set(true, forKey: Pref.islandAskedAccessibility)
        }

        let islandHotKey = GlobalHotKey(id: 3) { [weak self] in self?.island?.toggleExpanded(fromKeyboard: true) }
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

        Updater.shared.onUpdateFound = { [weak self] release in self?.island?.announceUpdate(release) }
        Updater.shared.start()

        if showsGuide { showOnboarding() }
    }

    /// The welcome guide: gestures and permissions, each explained before anything is asked.
    func showOnboarding() {
        UserDefaults.standard.set(true, forKey: Pref.onboardingShown)
        // A fresh guide each time, starting over with nothing tried yet.
        if onboardingWindow?.isVisible != true {
            let coach = OnboardingCoach()
            onboardingCoach = coach
            let guide = OnboardingView(beckon: { [weak self] in self?.island?.beckon() },
                                       finish: { [weak self] in self?.onboardingWindow?.close() })
                .environment(settings)
                .environment(coach)
                .environment(island?.spectrum)
            let window = NSWindow(contentViewController: NSHostingController(rootView: guide))
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            onboardingWindow = window
        }
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    /// Opening Ledge again while it runs. With the menu bar icon hidden this is the way in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if onboardingWindow?.isVisible != true { showSettings() }
        return false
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
                let hosting = NSHostingController(rootView: settingsPane(page))
                settingsPages.append((page, hosting))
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

    /// A settings page, with the island's live services when it's running (for status lines).
    private func settingsPane(_ tab: SettingsTab) -> AnyView {
        AnyView(SettingsPane(tab: tab)
            .environment(settings)
            .environment(Updater.shared)
            .environment(island?.spectrum)
            .environment(island?.media))
    }

    private func applyIslandPreference() {
        let enabled = UserDefaults.standard.bool(forKey: Pref.islandEnabled)
        if enabled, island == nil {
            let island = IslandController()
            island.onOpenSettings = { [weak self] tab in self?.showSettings(tab) }
            island.onInteraction = { [weak self] interaction in
                guard self?.onboardingWindow?.isVisible == true else { return }
                self?.onboardingCoach?.record(interaction)
            }
            self.island = island
        } else if !enabled, let island {
            island.shutdown()
            self.island = nil
        } else {
            return
        }
        for page in settingsPages { page.hosting.rootView = settingsPane(page.tab) }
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
