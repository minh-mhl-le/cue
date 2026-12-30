import AppKit
import ServiceManagement
import SwiftUI

final class WarmupWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class WarmupAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var controller: AppController?
    private let service = SMAppService.agent(plistName: "com.minhle.brainwarmup.monitor.plist")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Brain Warmup", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)
        NSApp.mainMenu = mainMenu

        let launchMode = SessionRules.launchMode(from: CommandLine.arguments)
        let controller = AppController(
            initialLaunchMode: launchMode,
            onCloseApp: {
                NSApp.terminate(nil)
            }
        )
        self.controller = controller

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleAutoWarmupNotification),
            name: Notification.Name(SessionRules.autoWarmupNotification),
            object: "com.minhle.brainwarmup.monitor"
        )

        registerMonitor()
        showWindow()
    }

    @objc private func handleAutoWarmupNotification() {
        Task { @MainActor in
            controller?.triggerIdleWarmupIfNeeded()
            showWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func registerMonitor() {
        do {
            var status = service.status
            let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
            let defaults = UserDefaults.standard
            if status == .enabled && defaults.string(forKey: "registeredMonitorVersion") != version {
                try service.unregister()
                status = service.status
            }
            if status == .notRegistered || status == .notFound {
                try service.register()
                defaults.set(version, forKey: "registeredMonitorVersion")
            }
            if service.status == .requiresApproval {
                let alert = NSAlert()
                alert.messageText = "Enable the warm-up monitor"
                alert.informativeText = "Allow Brain Warmup in System Settings under Login Items & Extensions to open it after inactivity."
                alert.addButton(withTitle: "Continue")
                alert.runModal()
            } else if service.status == .notFound {
                let alert = NSAlert()
                alert.messageText = "Automatic warm-up could not be enabled"
                alert.informativeText = "The background monitor is unavailable. You can still open Brain Warmup manually."
                alert.addButton(withTitle: "Continue")
                alert.runModal()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Automatic warm-up could not be enabled"
            alert.informativeText = "You can still open Brain Warmup manually. Check Login Items & Extensions in System Settings.\n\n\(error.localizedDescription)"
            alert.addButton(withTitle: "Continue")
            alert.runModal()
        }
    }

    private func showWindow() {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard let controller else { return }

        let window = WarmupWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1020, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Brain Warmup"
        window.backgroundColor = .white
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 720, height: 500)
        window.level = .normal
        let hostingView = NSHostingView(rootView: HubView(controller: controller))
        hostingView.sizingOptions = []
        window.contentView = hostingView
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct BrainWarmupMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = WarmupAppDelegate()
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}
