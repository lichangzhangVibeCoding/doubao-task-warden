import AppKit

@main
struct AppMain {
    @MainActor
    static func main() {
        if let index = CommandLine.arguments.firstIndex(of: "--render"),
           CommandLine.arguments.count > index + 1 {
            Snapshot.run(outputDirectory: CommandLine.arguments[index + 1])
            exit(0)
        }

        if let index = CommandLine.arguments.firstIndex(of: "--jump"),
           CommandLine.arguments.count > index + 1 {
            let sid = CommandLine.arguments[index + 1]
            let ok = DoubaoApp.open(sessionId: sid)
            print(ok ? "jump-requested \(sid)" : "jump-failed")
            exit(ok ? 0 : 1)
        }

        if CommandLine.arguments.contains("--demo") {
            Monitor.shared.forceDemo = true
        }

        let delegate = AppDelegate()
        let application = NSApplication.shared
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
