import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var dashboardController: DashboardWindowController?
    private var badgeTimer: Timer?
    private let monitor = Monitor.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "square.stack.3d.up.fill",
                                   accessibilityDescription: "豆包任务管家")
            button.image?.isTemplate = true
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "豆包任务管家"
        }

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 400, height: 560)
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(monitor: monitor,
                                  openDashboard: { [weak self] in self?.showDashboard() })
        )

        monitor.openDashboard = { [weak self] in self?.showDashboard() }

        if let index = CommandLine.arguments.firstIndex(of: "--shot"),
           CommandLine.arguments.count > index + 1 {
            let dir = CommandLine.arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showDashboard()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    self?.capture(window: self?.dashboardController?.window,
                                  to: (dir as NSString).appendingPathComponent("dashboard.png"))
                    self?.togglePopover()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        self?.capture(window: self?.popover.contentViewController?.view.window,
                                      to: (dir as NSString).appendingPathComponent("popover.png"))
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            NSApp.terminate(nil)
                        }
                    }
                }
            }
        }

        if let index = CommandLine.arguments.firstIndex(of: "--frame"),
           CommandLine.arguments.count > index + 1 {
            let path = CommandLine.arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showDashboard()
                self?.dashboardController?.window?.orderFrontRegardless()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    if let frame = self?.dashboardController?.window?.frame {
                        let json = "{\"x\":\(frame.origin.x),\"y\":\(Int(NSScreen.main?.frame.height ?? 0) - Int(frame.origin.y + frame.height)),\"w\":\(frame.width),\"h\":\(frame.height)}"
                        try? json.write(toFile: path, atomically: true, encoding: .utf8)
                    }
                }
            }
        }

        if let index = CommandLine.arguments.firstIndex(of: "--pframe"),
           CommandLine.arguments.count > index + 1 {
            let path = CommandLine.arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.popover.behavior = .applicationDefined
                self?.togglePopover()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    if let frame = self?.popover.contentViewController?.view.window?.frame {
                        let json = "{\"x\":\(frame.origin.x),\"y\":\(Int(NSScreen.main?.frame.height ?? 0) - Int(frame.origin.y + frame.height)),\"w\":\(frame.width),\"h\":\(frame.height)}"
                        try? json.write(toFile: path, atomically: true, encoding: .utf8)
                    }
                }
            }
        }

        if CommandLine.arguments.contains("--notify-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                Notifier.shared.post(title: "「第 7 讲课件」有新结果",
                                     body: "上次任务：把这一段重新讲一遍，配一个课堂例子",
                                     identifier: "test-notification",
                                     sound: true,
                                     force: true)
            }
        }

        if CommandLine.arguments.contains("--demo") {
            monitor.forceDemo = true
        }
        if CommandLine.arguments.contains("--dashboard") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.showDashboard()
            }
        }

        badgeTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateBadge() }
        }
        updateBadge()
    }

    private func updateBadge() {
        guard let button = statusItem.button else { return }
        let pending = monitor.pendingCount
        button.title = pending > 0 ? " \(pending)" : ""
        button.contentTintColor = monitor.paused ? NSColor.tertiaryLabelColor : nil
        button.appearsDisabled = monitor.paused
        button.toolTip = monitor.paused
            ? "豆包任务管家（监控已暂停）"
            : "豆包任务管家 · 待查看 \(pending) 个"
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        Task { await monitor.refresh() }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let dashboardItem = NSMenuItem(title: "打开任务看板", action: #selector(showDashboard), keyEquivalent: "d")
        dashboardItem.target = self
        menu.addItem(dashboardItem)

        let refreshItem = NSMenuItem(title: "立即刷新", action: #selector(refreshNow), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let pauseItem = NSMenuItem(title: monitor.paused ? "继续监控" : "暂停监控",
                                   action: #selector(togglePause), keyEquivalent: "p")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let loginItem = NSMenuItem(title: "在终端登录豆包 CLI", action: #selector(openLogin), keyEquivalent: "")
        loginItem.target = self
        menu.addItem(loginItem)

        let launchItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = isLaunchAtLoginEnabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func capture(window: NSWindow?, to path: String) {
        guard let window, let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }

    /// 支持 doubaotaskwarden://dashboard 这类深链：桌面快捷方式用它把看板叫出来
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "doubaotaskwarden" {
            switch url.host ?? "" {
            case "dashboard", "show", "open":
                showDashboard()
            default:
                showDashboard()
            }
        }
    }

    @objc func showDashboard() {
        popover.performClose(nil)
        if dashboardController == nil {
            dashboardController = DashboardWindowController(monitor: monitor)
        }
        dashboardController?.showWindow(nil)
        dashboardController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func refreshNow() {
        Task { await monitor.refresh() }
    }

    @objc private func togglePause() {
        monitor.setPaused(!monitor.paused)
        updateBadge()
    }

    @objc private func openLogin() {
        Shell.runInTerminal("doubao login")
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show(monitor: monitor)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - 开机自启

    private var isLaunchAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    @objc private func toggleLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "设置开机启动失败"
            alert.informativeText = "请先把 App 放到「应用程序」文件夹后再试。\n\(error.localizedDescription)"
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
}

// MARK: - 窗口

@MainActor
final class DashboardWindowController: NSWindowController {
    convenience init(monitor: Monitor) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "豆包任务管家"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.center()
        window.setFrameAutosaveName("DashboardWindow")
        window.contentView = NSHostingView(rootView: DashboardView(monitor: monitor))
        window.isReleasedWhenClosed = false
        self.init(window: window)
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()
    private var monitorRef: Monitor?

    func show(monitor: Monitor) {
        monitorRef = monitor
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 520),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "豆包任务管家 · 设置"
            window.center()
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(monitor: monitor))
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}