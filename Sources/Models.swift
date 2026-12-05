import Foundation
import SwiftUI

// MARK: - 会话状态

enum SessionPhase: String, Codable {
    case running    // 生成中 / 刚有动作
    case pending    // 有新结果，未查看
    case idle       // 已处理 / 安静

    var label: String {
        switch self {
        case .running: return "生成中"
        case .pending: return "待查看"
        case .idle: return "已处理"
        }
    }

    var color: Color {
        switch self {
        case .running: return Color(red: 0.98, green: 0.56, blue: 0.16)
        case .pending: return Color(red: 0.24, green: 0.53, blue: 0.96)
        case .idle: return Color(red: 0.55, green: 0.58, blue: 0.62)
        }
    }

    var priority: Int {
        switch self {
        case .pending: return 0
        case .running: return 1
        case .idle: return 2
        }
    }
}

// MARK: - 单条会话记录

struct SessionRecord: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var cwd: String?
    var firstSeen: Date
    var lastUpdate: Date
    var lastChange: Date
    var ackedAt: Date?
    var localPinned: Bool = false
    var muted: Bool = false

    // 深度检测（doubao --export）得到的信息
    var turnCount: Int?
    var lastPrompt: String?
    var hasAnswer: Bool?
    var deepCheckedAt: Date?

    // 状态机辅助
    var changePulse: [Date] = []
    var lastPhase: String?
    var lastNotifiedAt: Date?

    var projectName: String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? nil : name
    }

    var displayProject: String { projectName ?? "临时会话" }
    var isProjectSession: Bool { projectName != nil }
}

// MARK: - CLI 返回的原始会话

struct ListedSession {
    var id: String
    var title: String
    var updatedAt: Date
    var cwd: String?
}

// MARK: - 监控状态

enum CLIState: Equatable {
    case unknown
    case ready
    case notInstalled
    case loginRequired
    case failed(String)

    var isUsable: Bool { self == .ready }
}

// MARK: - 设置

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var pollInterval: Double {
        didSet { UserDefaults.standard.set(pollInterval, forKey: "pollInterval") }
    }
    @Published var notifyEnabled: Bool {
        didSet { UserDefaults.standard.set(notifyEnabled, forKey: "notifyEnabled") }
    }
    @Published var notifySound: Bool {
        didSet { UserDefaults.standard.set(notifySound, forKey: "notifySound") }
    }
    @Published var autoAckWhenFocused: Bool {
        didSet { UserDefaults.standard.set(autoAckWhenFocused, forKey: "autoAckWhenFocused") }
    }
    @Published var deepCheck: Bool {
        didSet { UserDefaults.standard.set(deepCheck, forKey: "deepCheck") }
    }
    @Published var showOlderSessions: Bool {
        didSet { UserDefaults.standard.set(showOlderSessions, forKey: "showOlderSessions") }
    }
    /// 是否在 Dock 里显示图标（默认显示，方便找到应用）
    @Published var showDockIcon: Bool {
        didSet { UserDefaults.standard.set(showDockIcon, forKey: "showDockIcon") }
    }
    @Published var cliPathOverride: String {
        didSet { UserDefaults.standard.set(cliPathOverride, forKey: "cliPathOverride") }
    }
    @Published var demoMode: Bool {
        didSet { UserDefaults.standard.set(demoMode, forKey: "demoMode") }
    }
    @Published var sessionLimit: Int {
        didSet { UserDefaults.standard.set(sessionLimit, forKey: "sessionLimit") }
    }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "pollInterval": 10.0,
            "notifyEnabled": true,
            "notifySound": true,
            "autoAckWhenFocused": true,
            "deepCheck": true,
            "showOlderSessions": false,
            "showDockIcon": true,
            "cliPathOverride": "",
            "demoMode": false,
            "sessionLimit": 80
        ])
        pollInterval = d.double(forKey: "pollInterval")
        notifyEnabled = d.bool(forKey: "notifyEnabled")
        notifySound = d.bool(forKey: "notifySound")
        autoAckWhenFocused = d.bool(forKey: "autoAckWhenFocused")
        deepCheck = d.bool(forKey: "deepCheck")
        showOlderSessions = d.bool(forKey: "showOlderSessions")
        showDockIcon = d.bool(forKey: "showDockIcon")
        cliPathOverride = d.string(forKey: "cliPathOverride") ?? ""
        demoMode = d.bool(forKey: "demoMode")
        sessionLimit = d.integer(forKey: "sessionLimit")
    }
}

// MARK: - 时间格式化

enum RelativeTime {
    static func short(_ date: Date?) -> String {
        guard let date else { return "—" }
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86400 {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "今天 \(f.string(from: date))"
        }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }

    static func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}