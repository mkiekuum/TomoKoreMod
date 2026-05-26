import AppKit
import SwiftUI

@main
struct TomoKoreModApplication {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let appDelegate = TomoKoreModAppDelegate()
        application.setActivationPolicy(.regular)
        application.delegate = appDelegate
        withExtendedLifetime(appDelegate) {
            application.run()
        }
    }
}

@MainActor
final class TomoKoreModAppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: NSWindow?
    private var mainHostingController: NSViewController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchLog.recordLaunchStart()
        LaunchLog.append("applicationDidFinishLaunching")
        AppSettings.shared.applyAppearance()
        configureMenu()
        createMainWindowIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            createMainWindowIfNeeded()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func createMainWindowIfNeeded() {
        LaunchLog.append("createMainWindowIfNeeded start")
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
            LaunchLog.append("SwiftUI window loaded")
            return
        }

        LaunchLog.append("creating ContentView host")
        let hostingController = NSHostingController(rootView: ContentView().frame(minWidth: 980, minHeight: 680))
        LaunchLog.append("ContentView host created")
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        LaunchLog.append("NSWindow created")
        window.title = "TomoKoreMod"
        window.minSize = NSSize(width: 980, height: 680)
        window.isReleasedWhenClosed = false
        window.contentView = hostingController.view
        mainHostingController = hostingController
        LaunchLog.append("ContentView host attached")
        window.center()
        window.makeKeyAndOrderFront(nil)
        mainWindow = window
        LaunchLog.append("SwiftUI window loaded")
    }

    private func configureMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "TomoKoreMod")
        appMenu.addItem(NSMenuItem(
            title: "Quit TomoKoreMod",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
    }
}

