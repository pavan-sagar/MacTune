import AppKit
import SwiftUI

@main
final class MacTuneApplication: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private let model = AppModel.shared

    static func main() {
        let application = NSApplication.shared
        let delegate = MacTuneApplication()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        buildMenu()

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacTune"
        window.subtitle = "MacBook Air (2017)"
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(T.bg)
        window.minSize = NSSize(width: 1000, height: 768)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.standardWindowButton(.zoomButton)?.isEnabled = true

        let hostingView = NSHostingView(rootView: RootView().environmentObject(model))
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView

        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window

        model.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    // MARK: - Menu

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(
            withTitle: "About MacTune",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide MacTune", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(
            withTitle: "Hide others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(
            withTitle: "Show all",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MacTune", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileItem.submenu = fileMenu
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select all", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let diagnosticsItem = NSMenuItem()
        mainMenu.addItem(diagnosticsItem)
        let diagnostics = NSMenu(title: "Diagnostics")
        diagnosticsItem.submenu = diagnostics

        addDiagnostic(to: diagnostics, title: "Refresh telemetry", key: "r", action: #selector(refreshTelemetry))
        addDiagnostic(to: diagnostics, title: "Close selected item", key: "k", action: #selector(stopSelectedFinding))
        diagnostics.addItem(.separator())
        addDiagnostic(to: diagnostics, title: "Free up memory", key: "p", action: #selector(purgeMemory))
        addDiagnostic(to: diagnostics, title: "Refresh network lookup", key: "d", action: #selector(flushDNS))
        addDiagnostic(to: diagnostics, title: "Pause or resume Spotlight", key: "l", action: #selector(toggleIndexing))
        addDiagnostic(to: diagnostics, title: "Cool down", key: "", action: #selector(coolDown))
        diagnostics.addItem(.separator())
        addDiagnostic(
            to: diagnostics,
            title: "Show details",
            key: "a",
            action: #selector(showAllProcesses),
            modifiers: [.command, .shift]
        )
        diagnostics.addItem(.separator())
        addDiagnostic(to: diagnostics, title: "Grant admin access", key: "", action: #selector(grantAccess))

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(
            withTitle: "Minimize",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func addDiagnostic(
        to menu: NSMenu,
        title: String,
        key: String,
        action: Selector,
        modifiers: NSEvent.ModifierFlags = [.command]
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if !key.isEmpty {
            item.keyEquivalentModifierMask = modifiers
        }
        menu.addItem(item)
    }

    @objc private func refreshTelemetry() { model.refreshNow() }
    @objc private func stopSelectedFinding() { model.requestTerminateSelected() }
    @objc private func purgeMemory() { model.purgeMemory() }
    @objc private func flushDNS() { model.flushDNS() }
    @objc private func toggleIndexing() { model.toggleSpotlight() }
    @objc private func coolDown() { model.coolDown() }
    @objc private func showAllProcesses() { model.isShowingAllProcesses = true }
    @objc private func grantAccess() { model.connectPrivileged() }
}
