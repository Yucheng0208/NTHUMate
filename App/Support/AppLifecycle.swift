import AppKit
import ServiceManagement
import SwiftUI

/// Dock / menu bar behaviour:
/// - Closing the last main window keeps the app running in the menu bar and removes the Dock icon.
/// - Opening a window again brings the Dock icon back.
/// - Quitting from the menu bar panel (or ⌘Q) really quits.
/// - Optionally start in the menu bar only (e.g. when launched at login).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var observers: [NSObjectProtocol] = []

    private var settings: AppSettings { SharedStorage.loadSettings() }

    /// Only one NTHUMate at a time: a second copy (e.g. one in Downloads and one in Applications, or opening it
    /// twice) would add a second menu bar icon. Hand over to the running one and quit before any icon appears.
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !ProcessInfo.processInfo.arguments.contains("-allowSecondInstance"),
              let id = Bundle.main.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        guard let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { $0.processIdentifier != me && !$0.isTerminated }) else { return }
        // Ask the running copy to show its main window (it routes nthumate:// links), then leave.
        if let appURL = other.bundleURL, let url = URL(string: "nthumate://") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { _, _ in
                DispatchQueue.main.async { exit(0) }
            }
            // Fallback in case the hand-over never calls back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) }
        } else {
            other.activate()
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, AppDelegate.isAppWindow(window) else { return }
                // The window is still listed while closing; check again on the next run-loop turn.
                DispatchQueue.main.async { self?.updateDockVisibility(closing: window) }
            }
        })
        observers.append(nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, AppDelegate.isAppWindow(window) else { return }
                DockController.show()
            }
        })

        // Take over nthumate:// URL events so links work even with no window open (menu bar mode).
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))

        if settings.startInMenuBar {
            // SwiftUI opens the main window at launch; close it so only the menu bar icon remains.
            DispatchQueue.main.async {
                NSApp.windows.filter(Self.isAppWindow).forEach { $0.close() }
                DockController.hide()
            }
        }
    }

    /// Keep running after the last window closes (the menu bar icon stays).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !settings.keepInMenuBarOnClose
    }

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: text) else { return }
        WindowOpener.route(url)
    }

    /// Widget taps and nthumate:// links. With no window open (menu bar mode) SwiftUI would not
    /// create one, so open the main window first and hand the page over to it.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        WindowOpener.route(url)
    }

    /// Clicking the Dock icon with no window open shows the main window again.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { DockController.openMainWindow() }
        return true
    }

    private func updateDockVisibility(closing: NSWindow) {
        let remaining = NSApp.windows.filter { $0 !== closing && $0.isVisible && Self.isAppWindow($0) }
        guard remaining.isEmpty else { return }
        if settings.keepInMenuBarOnClose { DockController.hide() } else { NSApp.terminate(nil) }
    }

    /// The main window and the Settings window — not the menu bar panel, sheets or popovers.
    static func isAppWindow(_ window: NSWindow) -> Bool {
        if window is NSPanel { return false }
        if window.sheetParent != nil { return false }
        guard window.canBecomeMain else { return false }
        let id = window.identifier?.rawValue ?? ""
        return id.hasPrefix("main") || id.contains("Settings") || window.title == "NTHUMate"
    }
}

@MainActor
enum DockController {
    /// Menu bar only: no Dock icon, no app menu.
    static func hide() {
        guard NSApp.activationPolicy() != .accessory else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    /// Normal app with a Dock icon.
    static func show() {
        guard NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func openMainWindow(page: String? = nil) {
        WindowOpener.route(URL(string: "nthumate://\(page ?? "")")!)
    }

    static func quit() { NSApp.terminate(nil) }
}

/// Launch at login through the system Login Items (macOS 13+).
enum LaunchAtLogin {
    static var status: SMAppService.Status { SMAppService.mainApp.status }
    static var isEnabled: Bool { status == .enabled }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    static var statusText: String {
        switch status {
        case .enabled: return tr("已啟用", "On")
        case .requiresApproval: return tr("需要在「系統設定 → 一般 → 登入項目」允許", "Needs approval in System Settings → General → Login Items")
        case .notFound: return tr("請先把 App 移到「應用程式」資料夾", "Move the app to the Applications folder first")
        default: return tr("未啟用", "Off")
        }
    }
}

/// Settings block for launch-at-login and Dock / menu bar behaviour.
struct LaunchSettingsSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var loginOn = LaunchAtLogin.isEnabled
    @State private var statusText = LaunchAtLogin.statusText
    @State private var error: String?

    var body: some View {
        Section {
            Toggle(tr("開機時自動啟動", "Open at login"), isOn: Binding(get: { loginOn }, set: { on in
                do {
                    try LaunchAtLogin.set(on)
                    error = nil
                } catch {
                    self.error = error.localizedDescription
                }
                loginOn = LaunchAtLogin.isEnabled
                statusText = LaunchAtLogin.statusText
            }))
            if LaunchAtLogin.status == .requiresApproval {
                Button(tr("開啟登入項目設定", "Open Login Items settings")) { SMAppService.openSystemSettingsLoginItems() }
            }
            Text(statusText).font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }

            Toggle(tr("啟動時只顯示在狀態列（不開啟視窗）", "Start in the menu bar only (no window)"), isOn: $model.settings.startInMenuBar)
            Toggle(tr("關閉視窗後保留在狀態列", "Keep running in the menu bar after closing the window"), isOn: $model.settings.keepInMenuBarOnClose)
        } header: {
            Text(tr("啟動與狀態列", "Launch & menu bar"))
        } footer: {
            Text(tr("關閉主視窗後，Dock 不會再顯示 NTHUMate，只保留螢幕上方狀態列的圖示；點狀態列面板的電源按鈕或按 ⌘Q 才會真正結束。",
                    "After closing the main window, NTHUMate leaves the Dock and stays in the menu bar. Use the power button in the menu bar panel or ⌘Q to quit."))
        }
        .onAppear {
            loginOn = LaunchAtLogin.isEnabled
            statusText = LaunchAtLogin.statusText
        }
    }
}

/// Opens the main window from anywhere (menu bar mode included) and passes the requested page to it.
@MainActor
enum WindowOpener {
    /// Captured from a view that always exists (the menu bar icon).
    static var openWindow: OpenWindowAction?
    /// Page waiting to be shown by the main window (`RootView` consumes it).
    static var pendingURL: URL?

    static func route(_ url: URL) {
        pendingURL = url
        AppModel.current?.requestedRoute = url
        DockController.show()
        let hasWindow = NSApp.windows.contains { $0.isVisible && AppDelegate.isAppWindow($0) }
        if !hasWindow { openWindow?(id: "main") }
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .nthumateRoute, object: url)
    }
}

extension Notification.Name {
    static let nthumateRoute = Notification.Name("NTHUMateRoute")
}
