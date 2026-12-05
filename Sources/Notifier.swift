import Foundation
import AppKit
import SwiftUI
import UserNotifications

/// 系统通知：优先用 UNUserNotificationCenter，失败则退化为 osascript
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    private(set) var authorized = false
    private var useSystemCenter = false
    private var pendingCount = 0
    private var lastPostAt = Date.distantPast

    /// 点击提醒时回调，参数是这条提醒对应的会话 ID（可能为空）
    var onNotificationTapped: ((String?) -> Void)?
    private(set) var pendingSessionId: String?

    func bootstrap() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
            guard let self else { return }
            self.authorized = granted
            self.useSystemCenter = granted
            if let error {
                NSLog("系统通知不可用，改用应用内提醒：\(error.localizedDescription)")
            }
        }
    }

    /// 只有当豆包不在前台时才提醒，避免讲课时被自己正在看的会话打断
    private var doubaoIsFrontmost: Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let id = front.bundleIdentifier ?? ""
        return id == "com.work.pc.doubao" || id == "com.bot.pc.doubao"
    }

    func post(title: String, body: String, identifier: String, sound: Bool,
              sessionId: String? = nil, force: Bool = false) {
        if !force && doubaoIsFrontmost { return }
        // 限流：10 秒内最多一条
        if Date().timeIntervalSince(lastPostAt) < 10 { return }
        lastPostAt = Date()
        pendingSessionId = sessionId

        if useSystemCenter {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = sound ? .default : nil
            content.userInfo = ["route": "session", "session": sessionId ?? ""]
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
            return
        }
        let hudTitle = title
        let hudBody = body
        let hudSound = sound
        Task { @MainActor in
            NotificationHUD.shared.show(title: hudTitle, body: hudBody, sound: hudSound)
        }
    }


    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let sid = response.notification.request.content.userInfo["session"] as? String
            self.onNotificationTapped?(sid?.isEmpty == false ? sid : self.pendingSessionId)
        }
        completionHandler()
    }
}

enum DoubaoApp {
    static func isRunning() -> Bool {
        !instances().isEmpty
    }

    static func instances() -> [NSRunningApplication] {
        let ids = ["com.work.pc.doubao", "com.bot.pc.doubao"]
        return NSWorkspace.shared.runningApplications.filter { ids.contains($0.bundleIdentifier ?? "") }
    }

    /// 用客户端自己的深链直接跳到某个对话（实测 doubaoapp://chat/<会话ID> 可直达对应会话）
    @discardableResult
    static func open(sessionId: String, fallbackTitle: String? = nil) -> Bool {
        guard let url = URL(string: "doubaoapp://chat/\(sessionId)"),
              NSWorkspace.shared.urlForApplication(toOpen: url) != nil else {
            if let title = fallbackTitle {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(title, forType: .string)
            }
            activate()
            return false
        }
        // 交给系统的 open 命令处理：异步交付更可靠，不会因为本进程退出而丢掉请求
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = [url.absoluteString]
        do {
            try task.run()
            return true
        } catch {
            if let title = fallbackTitle {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(title, forType: .string)
            }
            activate()
            return false
        }
    }

    static func activate() {
        if let app = instances().first {
            if #available(macOS 14.0, *) {
                app.activate()
            } else {
                app.activate(options: [.activateIgnoringOtherApps])
            }
        } else {
            let candidates = ["/Applications/DoubaoWork.app", "/Applications/Doubao.app"]
            for path in candidates where FileManager.default.fileExists(atPath: path) {
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path),
                                                   configuration: NSWorkspace.OpenConfiguration())
                break
            }
        }
    }
}

// MARK: - 应用内提醒浮窗（未获得系统通知权限时使用）

@MainActor
final class NotificationHUD {
    static let shared = NotificationHUD()
    private var panels: [NSPanel] = []

    func show(title: String, body: String, sound: Bool) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 92),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovable = false
        panel.contentView = NSHostingView(rootView: ToastView(
            title: title,
            message: body,
            onTap: { [weak self] in
                self?.dismissAll()
                Notifier.shared.onNotificationTapped?(Notifier.shared.pendingSessionId)
            },
            onClose: { [weak self] in
                self?.dismiss(panel)
            }
        ))
        panels.append(panel)
        layout()
        panel.orderFrontRegardless()

        if sound {
            NSSound(named: "Glass")?.play()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self, weak panel] in
            guard let panel else { return }
            self?.dismiss(panel)
        }
    }

    private func layout() {
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        var y = frame.maxY - 10
        for panel in panels.reversed() {
            y -= panel.frame.height + 8
            panel.setFrameOrigin(NSPoint(x: frame.maxX - panel.frame.width - 12, y: y))
        }
    }

    private func dismiss(_ panel: NSPanel) {
        panels.removeAll { $0 === panel }
        panel.orderOut(nil)
        layout()
    }

    private func dismissAll() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }
}

struct ToastView: View {
    let title: String
    let message: String
    let onTap: () -> Void
    let onClose: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .frame(width: 34, height: 34)
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(2)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text("点击查看")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.accentColor)
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0.4)
        }
        .padding(12)
        .frame(width: 340, height: 92, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 13)
                .fill(.regularMaterial)
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.08), lineWidth: 0.8))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onHover { hovering = $0 }
    }
}
