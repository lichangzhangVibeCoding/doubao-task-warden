import AppKit

/// 当系统不给本机编译的 App 分配菜单栏位置时（macOS 26 上实测会出现），
/// 在屏幕右上角浮出一个可拖动的小胶囊，作为常驻入口。
@MainActor
final class FloatingEntryController {
    private var panel: NSPanel?
    private var pill: PillView?
    private weak var target: AnyObject?
    private var action: Selector?
    private var menuProvider: (() -> NSMenu)?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(count: Int,
              target: AnyObject,
              action: Selector,
              menu: @escaping () -> NSMenu) {
        self.target = target
        self.action = action
        self.menuProvider = menu

        if panel == nil { build() }
        pill?.count = count
        guard let panel else { return }
        if !panel.isVisible {
            positionDefault(panel)
            panel.orderFrontRegardless()
        }
    }

    func update(count: Int) {
        pill?.count = count
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func build() {
        let size = NSSize(width: 118, height: 30)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered,
                        defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isMovableByWindowBackground = true

        let view = PillView(frame: NSRect(origin: .zero, size: size))
        view.onClick = { [weak self] in
            guard let self, let target = self.target, let action = self.action else { return }
            NSApp.sendAction(action, to: target, from: self)
        }
        view.onRightClick = { [weak self] event in
            guard let self, let menu = self.menuProvider?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        p.contentView = view
        panel = p
        pill = view
    }

    private func positionDefault(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 14,
                                     y: f.maxY - panel.frame.height - 6))
    }
}

final class PillView: NSView {
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    var count: Int = 0 {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 2)
        let path = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)

        NSColor(calibratedWhite: 0.13, alpha: 0.88).setFill()
        path.fill()
        NSColor(calibratedWhite: 1, alpha: 0.14).setStroke()
        path.lineWidth = 1
        path.stroke()

        let symbol = NSImage(systemSymbolName: "square.stack.3d.up.fill",
                             accessibilityDescription: nil)
        symbol?.isTemplate = true
        let iconRect = NSRect(x: 12, y: (bounds.height - 13) / 2, width: 13, height: 13)
        NSColor(calibratedWhite: 1, alpha: 0.92).set()
        symbol?.draw(in: iconRect)

        let text = count > 0 ? "任务 \(count)" : "任务管家"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.95)
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: 32, y: (bounds.height - size.height) / 2),
                                withAttributes: attrs)

        if count > 0 {
            let dotRect = NSRect(x: bounds.width - 16, y: bounds.height / 2 - 3, width: 6, height: 6)
            NSColor.systemOrange.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}