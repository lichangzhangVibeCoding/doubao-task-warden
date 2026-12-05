import SwiftUI
import AppKit

/// 用于把界面渲染成 PNG（自检 / 文档配图）
@MainActor
enum Snapshot {
    static func run(outputDirectory: String) {
        let monitor = Monitor.shared
        monitor.forceDemo = true
        monitor.loadDemoData()

        let dir = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        save(PopoverView(monitor: monitor, openDashboard: {}).frame(width: 400, height: 560),
             to: dir.appendingPathComponent("popover.png"), scale: 2)
        save(DashboardView(monitor: monitor).frame(width: 860, height: 560),
             to: dir.appendingPathComponent("dashboard.png"), scale: 2)
        save(SettingsView(monitor: monitor).frame(width: 520, height: 520),
             to: dir.appendingPathComponent("settings.png"), scale: 2)
        print("rendered to \(dir.path)")
    }

    private static func save<V: View>(_ view: V, to url: URL, scale: CGFloat) {
        let renderer = ImageRenderer(content: view.background(Color(nsColor: .windowBackgroundColor)))
        renderer.scale = scale
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            print("render failed: \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
    }
}