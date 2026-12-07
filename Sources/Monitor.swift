import Foundation
import AppKit
import Combine
import SwiftUI

@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()

    @Published private(set) var records: [SessionRecord] = []
    @Published private(set) var cliState: CLIState = .unknown
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var deepChecking = false
    @Published var paused = false
    @Published private(set) var launchDate = Date()
    /// 仅本次启动使用演示数据，不写入偏好
    var forceDemo = false

    let settings = AppSettings.shared

    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var baselineDone = false
    private var demoLoaded = false
    private var lastRefreshStarted: Date?
    private var stateURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let dir = base.appendingPathComponent("DoubaoTaskWarden", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }

    private struct PersistedState: Codable {
        var records: [SessionRecord]
        var baselineDone: Bool
        var savedAt: Date
    }

    init() {
        load()
        Notifier.shared.onNotificationTapped = { [weak self] sessionId in
            guard let self else { return }
            if let id = sessionId, let record = self.records.first(where: { $0.id == id }) {
                self.openInDoubao(record)
            } else {
                self.openDashboard?()
            }
        }
        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.restartTimer()
                }
            }
            .store(in: &cancellables)

        Notifier.shared.bootstrap()
        restartTimer()
        Task { await refresh() }
    }

    /// 由 AppDelegate 注入，用于点击通知后打开看板
    var openDashboard: (() -> Void)?

    // MARK: - 定时刷新

    func restartTimer() {
        timer?.invalidate()
        guard !paused else { return }
        let interval = max(3, settings.pollInterval)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refresh()
            }
        }
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func setPaused(_ value: Bool) {
        paused = value
        if value {
            timer?.invalidate()
        } else {
            restartTimer()
            Task { await refresh() }
        }
    }

    // MARK: - 拉取

    func refresh() async {
        guard !isRefreshing else { return }
        if let started = lastRefreshStarted, Date().timeIntervalSince(started) < 1.5 { return }
        isRefreshing = true
        lastRefreshStarted = Date()
        defer {
            isRefreshing = false
            lastRefresh = Date()
        }

        if settings.demoMode || forceDemo {
            if demoLoaded {
                ingest(SeedData.sessions(), now: Date())
            } else {
                demoLoaded = true
                loadDemoData()
            }
            cliState = .ready
            lastError = nil
            return
        }

        guard DoubaoCLI.shared.resolveExecutable() != nil else {
            cliState = .notInstalled
            lastError = "未找到 doubao 命令"
            return
        }

        do {
            let listed = try await Task.detached(priority: .utility) { [limit = settings.sessionLimit] in
                try DoubaoCLI.shared.listSessions(limit: limit)
            }.value
            cliState = .ready
            lastError = nil
            ingest(listed, now: Date())
            if settings.deepCheck {
                await deepCheck()
            }
        } catch let error as CLIListError {
            switch error {
            case .notInstalled:
                cliState = .notInstalled
                lastError = "未找到 doubao 命令"
            case .loginRequired:
                cliState = .loginRequired
                lastError = "豆包 CLI 未登录"
            case .badOutput(let text):
                cliState = .failed(text)
                lastError = "返回内容无法识别"
            case .failed(let message):
                cliState = .failed(message)
                lastError = message
            }
        } catch {
            cliState = .failed(error.localizedDescription)
            lastError = error.localizedDescription
        }
    }

    // MARK: - 状态归并

    private func ingest(_ listed: [ListedSession], now: Date) {
        var map: [String: SessionRecord] = [:]
        for record in records where !record.id.hasPrefix("38451234098765") { map[record.id] = record }

        for session in listed {
            if var existing = map[session.id] {
                if session.updatedAt.timeIntervalSince(existing.lastUpdate) > 0.5 {
                    existing.lastUpdate = session.updatedAt
                    existing.lastChange = now
                    existing.changePulse.append(now)
                    if existing.changePulse.count > 40 {
                        existing.changePulse.removeFirst(existing.changePulse.count - 40)
                    }
                    if settings.autoAckWhenFocused, isDoubaoFrontmost() {
                        existing.ackedAt = now
                    } else {
                        existing.ackedAt = nil
                    }
                }
                if !session.title.isEmpty, session.title != "未命名会话" {
                    existing.title = session.title
                }
                existing.cwd = session.cwd
                map[session.id] = existing
            } else {
                var record = SessionRecord(id: session.id,
                                           title: session.title,
                                           cwd: session.cwd,
                                           firstSeen: now,
                                           lastUpdate: session.updatedAt,
                                           lastChange: now,
                                           ackedAt: now)
                record.changePulse = [now]
                map[session.id] = record
            }
        }

        var merged = Array(map.values)
        let activeIDs = Set(listed.map { $0.id })
        // 清理：10 天没出现过的旧记录
        merged.removeAll { record in
            !activeIDs.contains(record.id) && now.timeIntervalSince(record.lastUpdate) > 10 * 86_400
        }

        if !baselineDone && !listed.isEmpty {
            for index in merged.indices where merged[index].ackedAt == nil {
                merged[index].ackedAt = now
            }
            baselineDone = true
        }

        merged.sort { lhs, rhs in
            if lhs.localPinned != rhs.localPinned { return lhs.localPinned }
            let lp = phase(of: lhs, now: now).priority
            let rp = phase(of: rhs, now: now).priority
            if lp != rp { return lp < rp }
            return lhs.lastUpdate > rhs.lastUpdate
        }

        // 通知：只有在“刚变成待查看”时提醒
        if settings.notifyEnabled {
            for record in merged {
                let nowPhase = phase(of: record, now: now)
                if nowPhase == .pending, record.lastPhase != SessionPhase.pending.rawValue, !record.muted {
                    pushNotification(for: record)
                    if let index = merged.firstIndex(where: { $0.id == record.id }) {
                        merged[index].lastNotifiedAt = now
                    }
                }
            }
        }
        for index in merged.indices {
            merged[index].lastPhase = phase(of: merged[index], now: now).rawValue
        }

        records = merged
        save()
    }

    private func pushNotification(for record: SessionRecord) {
        let body: String
        if let prompt = record.lastPrompt, !prompt.isEmpty {
            body = "上次任务：\(prompt)"
        } else if let turns = record.turnCount, turns > 0 {
            body = "第 \(turns) 轮已完成，点开看看结果。"
        } else {
            body = "会话有新进展，点开继续。"
        }
        Notifier.shared.post(title: "「\(record.title)」有新结果",
                             body: body,
                             identifier: "session-\(record.id)-\(Int(Date().timeIntervalSince1970))",
                             sound: settings.notifySound,
                             sessionId: record.id)
    }

    private func isDoubaoFrontmost() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let id = front.bundleIdentifier ?? ""
        return id == "com.work.pc.doubao" || id == "com.bot.pc.doubao"
    }

    // MARK: - 状态机

    func phase(of record: SessionRecord, now: Date = Date()) -> SessionPhase {
        let sinceChange = now.timeIntervalSince(record.lastChange)
        let recentPulses = record.changePulse.filter { now.timeIntervalSince($0) < 150 }.count
        if sinceChange < 45, recentPulses >= 2 {
            return .running
        }
        if record.muted {
            return sinceChange < 60 ? .running : .idle
        }
        if let acked = record.ackedAt, acked >= record.lastUpdate {
            return .idle
        }
        if sinceChange >= 25 {
            return .pending
        }
        return .running
    }

    // MARK: - 深度检测

    private func deepCheck() async {
        guard !deepChecking else { return }
        let now = Date()
        let candidates = records.filter { record in
            guard !record.muted else { return false }
            guard now.timeIntervalSince(record.lastUpdate) < 6 * 3600 else { return false }
            if let checked = record.deepCheckedAt, checked >= record.lastUpdate { return false }
            return true
        }.prefix(3)
        guard !candidates.isEmpty else { return }

        deepChecking = true
        defer { deepChecking = false }

        for record in candidates {
            if Task.isCancelled { break }
            do {
                let info = try await Task.detached(priority: .utility) {
                    try DoubaoCLI.shared.exportSession(record.id)
                }.value
                if let index = records.firstIndex(where: { $0.id == record.id }) {
                    records[index].turnCount = info.turns
                    records[index].lastPrompt = info.lastPrompt
                    records[index].hasAnswer = info.hasAnswer
                    records[index].deepCheckedAt = Date()
                }
            } catch {
                if let index = records.firstIndex(where: { $0.id == record.id }) {
                    records[index].deepCheckedAt = Date()
                }
            }
        }
        save()
    }

    // MARK: - 用户操作

    func markRead(_ record: SessionRecord) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index].ackedAt = Date()
        records[index].lastPhase = SessionPhase.idle.rawValue
        save()
    }

    func markAllRead() {
        let now = Date()
        for index in records.indices {
            records[index].ackedAt = now
            records[index].lastPhase = SessionPhase.idle.rawValue
        }
        save()
    }

    func togglePin(_ record: SessionRecord) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index].localPinned.toggle()
        records.sort { lhs, rhs in
            if lhs.localPinned != rhs.localPinned { return lhs.localPinned }
            let lp = phase(of: lhs).priority
            let rp = phase(of: rhs).priority
            if lp != rp { return lp < rp }
            return lhs.lastUpdate > rhs.lastUpdate
        }
        save()
    }

    func toggleMute(_ record: SessionRecord) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index].muted.toggle()
        save()
    }

    /// 演示模式：直接灌入样例数据（也给截图自检用）
    func loadDemoData() {
        records = []
        baselineDone = false
        ingest(SeedData.sessions(), now: Date())
        cliState = .ready
        let now = Date()
        var list: [SessionRecord] = []
        for (index, record) in records.enumerated() {
            var item = record
            switch index % 3 {
            case 0:
                item.ackedAt = nil
                item.lastChange = now.addingTimeInterval(-300)
                item.changePulse = [now.addingTimeInterval(-320)]
                item.turnCount = 4
                item.lastPrompt = "把这一段重新讲一遍，配一个课堂例子"
            case 1:
                item.ackedAt = nil
                item.lastChange = now.addingTimeInterval(-6)
                item.changePulse = [now, now.addingTimeInterval(-5)]
                item.turnCount = 2
                item.lastPrompt = "继续，按刚才的格式输出完整版"
            default:
                item.ackedAt = now
                item.lastChange = now.addingTimeInterval(-2400)
                item.changePulse = [now.addingTimeInterval(-2400)]
                item.turnCount = 6
                item.lastPrompt = "帮我把结果导出成表格"
            }
            item.lastPhase = phase(of: item, now: now).rawValue
            list.append(item)
        }
        records = list.sorted { lhs, rhs in
            if lhs.localPinned != rhs.localPinned { return lhs.localPinned }
            let lp = phase(of: lhs, now: now).priority
            let rp = phase(of: rhs, now: now).priority
            if lp != rp { return lp < rp }
            return lhs.lastUpdate > rhs.lastUpdate
        }
    }

    func resetBaseline() {
        let now = Date()
        for index in records.indices {
            records[index].ackedAt = now
            records[index].lastNotifiedAt = nil
            records[index].lastPhase = SessionPhase.idle.rawValue
        }
        save()
    }

    /// 直接跳到豆包客户端里这条对话；深链失败时退化为"复制标题 + 切到豆包"
    func openInDoubao(_ record: SessionRecord) {
        markRead(record)
        if !DoubaoApp.open(sessionId: record.id, fallbackTitle: record.title) {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(record.title, forType: .string)
            DoubaoApp.activate()
        }
    }

    func resumeInTerminal(_ record: SessionRecord) {
        guard let executable = DoubaoCLI.shared.resolveExecutable() else { return }
        let command = "\(executable) --resume \(record.id)"
        let escaped = command.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\" to do script \"\(escaped)\"\n tell application \"Terminal\" to activate"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }

    // MARK: - 视图数据

    func visibleRecords(includeOlder: Bool? = nil) -> [SessionRecord] {
        if settings.demoMode || forceDemo { return records }
        let includeOlder = includeOlder ?? settings.showOlderSessions
        guard !includeOlder else { return records }
        let cutoff = launchDate.addingTimeInterval(-3600)
        return records.filter { $0.lastUpdate >= cutoff }
    }

    /// 计数只统计列表里真正看得见的记录，避免"数字比列表多"
    var pendingCount: Int {
        let now = Date()
        return visibleRecords().filter { phase(of: $0, now: now) == .pending }.count
    }

    var runningCount: Int {
        let now = Date()
        return visibleRecords().filter { phase(of: $0, now: now) == .running }.count
    }

    /// 被"显示更早的会话"挡在外面、但确实待查看的条数
    var hiddenPendingCount: Int {
        guard !settings.showOlderSessions, !settings.demoMode, !forceDemo else { return 0 }
        let now = Date()
        let visible = Set(visibleRecords().map(\.id))
        return records.filter { !visible.contains($0.id) && phase(of: $0, now: now) == .pending }.count
    }

    var unreadBadgeText: String? {
        let count = pendingCount
        return count > 0 ? "\(count)" : nil
    }

    // MARK: - 持久化

    private func save() {
        if settings.demoMode || forceDemo { return }
        let state = PersistedState(records: records, baselineDone: baselineDone, savedAt: Date())
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            NSLog("保存状态失败：\(error.localizedDescription)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        records = state.records
        baselineDone = state.baselineDone
    }
}

// MARK: - 演示数据

enum SeedData {
    private static let base = Date()

    static func sessions() -> [ListedSession] {
        let now = base
        return [
            ListedSession(id: "38451234098765432", title: "第 7 讲课件：中医基础理论·阴阳五行", updatedAt: now.addingTimeInterval(-20), cwd: "~/Documents/课程/中医基础"),
            ListedSession(id: "38451234098765433", title: "把脉实训评分表整理成表格", updatedAt: now.addingTimeInterval(-95), cwd: "~/Documents/课程/中医基础"),
            ListedSession(id: "38451234098765434", title: "帮我把这份病例拆成教学讨论稿", updatedAt: now.addingTimeInterval(-540), cwd: nil),
            ListedSession(id: "38451234098765435", title: "生成随堂测验 10 道选择题", updatedAt: now.addingTimeInterval(-1500), cwd: "~/Documents/课程/中医诊断"),
            ListedSession(id: "38451234098765436", title: "整理学生提问，做答疑清单", updatedAt: now.addingTimeInterval(-4500), cwd: nil),
            ListedSession(id: "38451234098765437", title: "下周公开课的讲稿提纲", updatedAt: now.addingTimeInterval(-9000), cwd: "~/Documents/课程/公开课")
        ]
    }
}