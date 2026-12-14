import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private lazy var services = Services.make(settings: settings, demo: RunMode.isDemo)

    private var notch: NotchWindowController?
    private var stage: StageBackdrop?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController(settings: settings, services: services)
        controller.onOpenSettings = { [weak self] in self?.openSettings() }
        notch = controller
        if RunMode.isStage {
            let backdrop = StageBackdrop()
            backdrop.show()
            stage = backdrop
        }
        controller.show()

        services.media.start()
        services.clipboard.start()
        services.calendar.reload()
        services.hud.start()
        if !RunMode.isDemo {
            // Demo mode must not show the name of a real device.
            services.headphones.start()
        }
        // Calendar and Reminders are connected when the user asks for them (the button on Home,
        // the cloud icon on Notes, or Settings); here we only pick up access granted earlier.
        // The one prompt at first launch is Location, for the weather, and only while weather is on.
        services.notes.connectReminders(prompt: false)
        services.weather.start()
        setupStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        services.media.stop()
        services.notes.flush()
        DiskStore.finish()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "capsule.portrait.tophalf.filled", accessibilityDescription: "Lappet")
                ?? NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Lappet")
            image?.isTemplate = true
            button.image = image
        }
        let menu = NSMenu()
        for (index, tab) in NotchTab.allCases.enumerated() {
            let entry = NSMenuItem(title: L("Open %@", tab.title), action: #selector(openTab(_:)), keyEquivalent: "\(index + 1)")
            entry.keyEquivalentModifierMask = [.control, .command]
            entry.tag = index
            entry.target = self
            entry.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
            menu.addItem(entry)
        }
        if RunMode.isDemo {
            menu.addItem(.separator())
            let note = NSMenuItem(title: L("Demo mode: sample data"), action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: L("Settings…"), action: #selector(openSettingsAction), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("Quit Lappet"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    @objc private func openTab(_ sender: NSMenuItem) {
        guard NotchTab.allCases.indices.contains(sender.tag) else { return }
        notch?.vm.show(tab: NotchTab.allCases[sender.tag], toggle: false)
    }

    @objc private func openSettingsAction() {
        openSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(settings: settings, calendar: services.calendar,
                                    clipboard: services.clipboard, hud: services.hud, notes: services.notes,
                                    weather: services.weather)
            let host = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: host)
            window.title = L("Lappet Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
