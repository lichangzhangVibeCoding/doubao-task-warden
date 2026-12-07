import SwiftUI
import AppKit

// MARK: - 通用小组件

struct StatusDot: View {
    let phase: SessionPhase

    var body: some View {
        ZStack {
            Circle()
                .fill(phase.color.opacity(0.18))
                .frame(width: 16, height: 16)
            Circle()
                .fill(phase.color)
                .frame(width: 7, height: 7)
        }
    }
}

struct FilterChip: View {
    let title: String
    let count: Int?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(selected ? Color.white.opacity(0.25) : Color.primary.opacity(0.08)))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.75))
            .background(
                Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(.plain)
    }
}

struct SessionRow: View {
    let record: SessionRecord
    let phase: SessionPhase
    @ObservedObject var monitor: Monitor
    var compact: Bool = true

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            StatusDot(phase: phase)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if record.localPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.orange)
                    }
                    Text(record.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 5) {
                    Text(record.displayProject)
                    Text("·")
                    Text(RelativeTime.short(record.lastUpdate))
                    if let turns = record.turnCount, turns > 0 {
                        Text("· 第 \(turns) 轮")
                    }
                    if record.muted {
                        Text("· 静音")
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 2)

            if hovering {
                HStack(spacing: 4) {
                    IconButton(symbol: "checkmark.circle", help: "标记已处理") {
                        monitor.markRead(record)
                    }
                    IconButton(symbol: record.localPinned ? "pin.slash" : "pin", help: record.localPinned ? "取消置顶" : "置顶") {
                        monitor.togglePin(record)
                    }
                    IconButton(symbol: record.muted ? "bell.slash.fill" : "bell.slash", help: record.muted ? "恢复提醒" : "静音") {
                        monitor.toggleMute(record)
                    }
                }
            } else {
                Text(phase.label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(phase.color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(phase.color.opacity(0.12)))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(hovering ? Color.primary.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { monitor.openInDoubao(record) }
        .contextMenu {
            Button("在豆包中打开这条对话") { monitor.openInDoubao(record) }
            Button("复制会话 ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(record.id, forType: .string)
            }
            Button("在终端继续这个任务") { monitor.resumeInTerminal(record) }
            Divider()
            Button("标记为已处理") { monitor.markRead(record) }
            Button(record.localPinned ? "取消置顶" : "置顶到最上面") { monitor.togglePin(record) }
            Button(record.muted ? "恢复提醒" : "不再提醒这个会话") { monitor.toggleMute(record) }
        }
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(hovering ? Color.accentColor : Color.secondary)
                .frame(width: 20, height: 18)
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.08) : Color.clear))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

// MARK: - 状态提示条

struct StatusBanner: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        switch monitor.cliState {
        case .ready:
            EmptyView()
        case .loginRequired:
            banner(icon: "person.crop.circle.badge.exclamationmark",
                   title: "豆包 CLI 还没登录",
                   detail: "登录后就能读到你的全部会话",
                   actionTitle: "打开终端登录") {
                monitor.settings.demoMode = false
                Shell.runInTerminal("doubao login")
            }
        case .notInstalled:
            banner(icon: "terminal",
                   title: "没找到 doubao 命令",
                   detail: "先安装豆包 CLI：npm i -g @bytedance/doubao-cli",
                   actionTitle: "复制安装命令") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("npm install -g '@bytedance/doubao-cli' --registry=https://registry.npmjs.org/", forType: .string)
            }
        case .failed(let message):
            banner(icon: "exclamationmark.triangle",
                   title: "读取失败",
                   detail: message,
                   actionTitle: "重试") {
                Task { await monitor.refresh() }
            }
        case .unknown:
            EmptyView()
        }
    }

    private func banner(icon: String, title: String, detail: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11.5, weight: .semibold))
                Text(detail).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button(actionTitle, action: action)
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
        .padding(.horizontal, 10)
    }
}

// MARK: - 弹窗面板

enum RowFilter: String, CaseIterable {
    case pending = "待查看"
    case running = "生成中"
    case all = "全部"
    case done = "已处理"
}

struct PopoverView: View {
    @ObservedObject var monitor: Monitor
    @State private var filter: RowFilter = .all
    @State private var query = ""
    var openDashboard: () -> Void

    private var filtered: [SessionRecord] {
        let now = Date()
        return monitor.visibleRecords().filter { record in
            let phase = monitor.phase(of: record, now: now)
            switch filter {
            case .pending: if phase != .pending { return false }
            case .running: if phase != .running { return false }
            case .done: if phase != .idle { return false }
            case .all: break
            }
            if !query.isEmpty {
                let q = query.lowercased()
                return record.title.lowercased().contains(q) || record.displayProject.lowercased().contains(q)
            }
            return true
        }
    }

    private var pending: Int { monitor.pendingCount }
    private var running: Int { monitor.runningCount }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.stack.badge.play")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Text("豆包任务管家")
                    .font(.system(size: 13, weight: .semibold))
                if monitor.paused {
                    Text("已暂停")
                        .font(.system(size: 10))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
                Spacer()
                if monitor.isRefreshing {
                    ProgressView().controlSize(.mini).scaleEffect(0.8)
                }
                IconButton(symbol: "arrow.clockwise", help: "立即刷新") {
                    Task { await monitor.refresh() }
                }
                IconButton(symbol: "rectangle.expand.vertical", help: "打开完整看板") {
                    openDashboard()
                }
                IconButton(symbol: "gearshape", help: "设置") {
                    SettingsWindowController.shared.show(monitor: monitor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            StatusBanner(monitor: monitor)

            HStack(spacing: 6) {
                FilterChip(title: "待查看", count: pending, selected: filter == .pending) { filter = .pending }
                FilterChip(title: "生成中", count: running, selected: filter == .running) { filter = .running }
                FilterChip(title: "全部", count: monitor.visibleRecords().count, selected: filter == .all) { filter = .all }
                FilterChip(title: "已处理", count: nil, selected: filter == .done) { filter = .done }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                TextField("搜索标题或项目", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
            .padding(.horizontal, 10)
            .padding(.bottom, 4)

            Divider().opacity(0.5)

            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text(emptyText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(filtered) { record in
                            SessionRow(record: record, phase: monitor.phase(of: record), monitor: monitor)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
            }

            Divider().opacity(0.5)

            HStack(spacing: 6) {
                Text(String(format: "共 %d 个会话 · 每 %d 秒刷新", monitor.visibleRecords().count, Int(monitor.settings.pollInterval)))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("全部标记已处理") { monitor.markAllRead() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5))
            }
            .padding(.horizontal, 12)
            .padding(.top, 7)
            .padding(.bottom, 10)
        }
        .frame(width: 400, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var emptyText: String {
        if monitor.settings.demoMode { return "演示模式：这里会列出正在跑的会话" }
        if monitor.cliState != .ready { return "登录豆包 CLI 后，这里会列出你所有在跑的会话" }
        switch filter {
        case .pending: return "没有待查看的结果，安心讲课"
        case .running: return "现在没有正在生成的会话"
        case .done: return "还没有处理完的会话"
        case .all: return "等一会儿，正在读取你的会话"
        }
    }
}

// MARK: - 完整看板

struct DashboardView: View {
    @ObservedObject var monitor: Monitor
    @State private var filter: RowFilter = .all
    @State private var query = ""

    private var footerText: String {
        var text = String(format: "共 %d 个会话 · 待查看 %d · 生成中 %d",
                          monitor.visibleRecords().count,
                          monitor.pendingCount,
                          monitor.runningCount)
        let hidden = monitor.hiddenPendingCount
        if hidden > 0 {
            text += String(format: " · 另有 %d 条更早的待查看（勾选上方可看）", hidden)
        }
        return text
    }

    private var filtered: [SessionRecord] {
        let now = Date()
        return monitor.visibleRecords().filter { record in
            let phase = monitor.phase(of: record, now: now)
            switch filter {
            case .pending: if phase != .pending { return false }
            case .running: if phase != .running { return false }
            case .done: if phase != .idle { return false }
            case .all: break
            }
            if !query.isEmpty {
                let q = query.lowercased()
                return record.title.lowercased().contains(q) || record.displayProject.lowercased().contains(q)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("任务看板")
                    .font(.system(size: 15, weight: .semibold))
                Text(RelativeTime.clock(monitor.lastRefresh) + " 更新")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(.tertiary)
                    TextField("搜索", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 160)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))

                Button {
                    Task { await monitor.refresh() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            HStack(spacing: 6) {
                FilterChip(title: "待查看", count: monitor.pendingCount, selected: filter == .pending) { filter = .pending }
                FilterChip(title: "生成中", count: monitor.runningCount, selected: filter == .running) { filter = .running }
                FilterChip(title: "全部", count: monitor.visibleRecords().count, selected: filter == .all) { filter = .all }
                FilterChip(title: "已处理", count: nil, selected: filter == .done) { filter = .done }
                Spacer()
                Toggle("显示更早的会话", isOn: Binding(
                    get: { monitor.settings.showOlderSessions },
                    set: { monitor.settings.showOlderSessions = $0 }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            StatusBanner(monitor: monitor)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { record in
                        SessionRow(record: record, phase: monitor.phase(of: record), monitor: monitor)
                            .padding(.horizontal, 10)
                        Divider().opacity(0.35).padding(.leading, 34)
                    }
                }
                .padding(.vertical, 6)
            }

            Divider()
            HStack {
                Text(footerText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("全部标记已处理") { monitor.markAllRead() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .frame(minWidth: 780, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - 设置

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
    @State private var cliPath = ""
    @State private var cliFound: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("设置")
                .font(.system(size: 15, weight: .semibold))

            GroupBox("数据来源") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(monitor.cliState == .ready ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(cliStateText)
                            .font(.system(size: 11.5))
                        Spacer()
                    }
                    HStack {
                        Text("doubao 路径")
                            .font(.system(size: 11.5))
                            .frame(width: 90, alignment: .leading)
                        TextField("自动检测", text: $cliPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Button("选择…") { pickCLI() }
                        Button("检测") {
                            monitor.settings.cliPathOverride = cliPath
                            cliFound = DoubaoCLI.shared.resolveExecutable()
                        }
                    }
                    HStack(spacing: 8) {
                        Button("发一条测试提醒") {
                            Notifier.shared.post(title: "「第 7 讲课件」有新结果",
                                                 body: "这是一条测试提醒，真实有结果时也会这样弹出。",
                                                 identifier: "test-\(Date().timeIntervalSince1970)",
                                                 sound: true,
                                                 force: true)
                        }
                        Button("打开终端登录") { Shell.runInTerminal("doubao login") }
                        Button("打开终端查看 CLI 状态") { Shell.runInTerminal("doubao auth status --verify") }
                        Spacer()
                    }
                    .font(.system(size: 11.5))
                    Toggle("演示模式（不读取真实数据，用于预览界面）", isOn: Binding(
                        get: { monitor.settings.demoMode },
                        set: { monitor.settings.demoMode = $0 }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                }
                .padding(6)
            }

            GroupBox("监控") {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("刷新间隔")
                            .font(.system(size: 11.5))
                            .frame(width: 90, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { Int(monitor.settings.pollInterval) },
                            set: { monitor.settings.pollInterval = Double($0) }
                        )) {
                            Text("5 秒").tag(5)
                            Text("10 秒").tag(10)
                            Text("20 秒").tag(20)
                            Text("30 秒").tag(30)
                            Text("60 秒").tag(60)
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Spacer()
                    }
                    Toggle("有新结果时发系统通知", isOn: Binding(
                        get: { monitor.settings.notifyEnabled },
                        set: { monitor.settings.notifyEnabled = $0 }
                    ))
                    Toggle("通知带提示音", isOn: Binding(
                        get: { monitor.settings.notifySound },
                        set: { monitor.settings.notifySound = $0 }
                    ))
                    Toggle("豆包窗口在前台时自动标记为已处理", isOn: Binding(
                        get: { monitor.settings.autoAckWhenFocused },
                        set: { monitor.settings.autoAckWhenFocused = $0 }
                    ))
                    Toggle("深度检测轮次（会额外调用 doubao --export）", isOn: Binding(
                        get: { monitor.settings.deepCheck },
                        set: { monitor.settings.deepCheck = $0 }
                    ))
                    Toggle("默认显示更早的会话", isOn: Binding(
                        get: { monitor.settings.showOlderSessions },
                        set: { monitor.settings.showOlderSessions = $0 }
                    ))
                    Toggle("在 Dock 中显示图标", isOn: Binding(
                        get: { monitor.settings.showDockIcon },
                        set: { value in
                            monitor.settings.showDockIcon = value
                            NSApp.setActivationPolicy(value ? .regular : .accessory)
                        }
                    ))
                }
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .padding(6)
            }

            HStack {
                Button("把当前全部会话标记为已处理") { monitor.resetBaseline() }
                Button("恢复默认设置") {
                    monitor.settings.pollInterval = 10
                    monitor.settings.notifyEnabled = true
                    monitor.settings.notifySound = true
                    monitor.settings.autoAckWhenFocused = true
                    monitor.settings.deepCheck = true
                    monitor.settings.showOlderSessions = false
                    monitor.settings.showDockIcon = true
                    NSApp.setActivationPolicy(.regular)
                    monitor.settings.cliPathOverride = ""
                    monitor.settings.demoMode = false
                    cliPath = ""
                }
                Spacer()
                Button("关闭") {
                    NSApp.keyWindow?.close()
                }
            }
            .font(.system(size: 11.5))

            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 520, height: 520)
        .onAppear {
            cliPath = monitor.settings.cliPathOverride
            cliFound = DoubaoCLI.shared.resolveExecutable()
        }
    }

    private var cliStateText: String {
        switch monitor.cliState {
        case .ready: return "已连接，正在读取会话" + (cliFound.map { "（\($0)）" } ?? "")
        case .notInstalled: return "未找到 doubao 命令"
        case .loginRequired: return "CLI 已安装，但还没有登录"
        case .failed(let message): return "读取失败：\(message)"
        case .unknown: return "尚未检测"
        }
    }

    private func pickCLI() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择 doubao 命令（通常在 /opt/homebrew/bin/doubao）"
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            cliPath = url.path
            monitor.settings.cliPathOverride = url.path
            cliFound = DoubaoCLI.shared.resolveExecutable()
        }
    }
}

// MARK: - 工具

enum Shell {
    static func runInTerminal(_ command: String) {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\" to do script \"\(escaped)\"\ntell application \"Terminal\" to activate"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}