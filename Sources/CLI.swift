import Foundation

struct CLIResult {
    var code: Int32
    var out: String
    var err: String
    var timedOut: Bool = false
    var ok: Bool { code == 0 && !timedOut }
}

enum CLIListError: Error {
    case notInstalled
    case loginRequired
    case badOutput(String)
    case failed(String)
}

final class DoubaoCLI {
    static let shared = DoubaoCLI()

    private let candidates = [
        "/opt/homebrew/bin/doubao",
        "/usr/local/bin/doubao",
        "/usr/bin/doubao",
        NSHomeDirectory() + "/.local/bin/doubao",
        NSHomeDirectory() + "/.npm-global/bin/doubao"
    ]

    /// 解析可执行路径：用户指定 > 常见路径 > 子进程 which
    func resolveExecutable() -> String? {
        let override = AppSettings.shared.cliPathOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty, FileManager.default.isExecutableFile(atPath: override) {
            return override
        }
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        let env = ProcessInfo.processInfo.environment
        let searchPath = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].joined(separator: ":")
            + ":" + (env["PATH"] ?? "")
        let which = Process()
        which.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        which.arguments = ["sh", "-c", "command -v doubao"]
        var environment = env
        environment["PATH"] = searchPath
        which.environment = environment
        let pipe = Pipe()
        which.standardOutput = pipe
        which.standardError = Pipe()
        do {
            try which.run()
            which.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let raw = String(data: data, encoding: .utf8) {
                let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) {
                    return path
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    // MARK: - 进程执行

    private func run(_ executable: String, _ args: [String], timeout: TimeInterval) -> CLIResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (environment["PATH"] ?? "")
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        process.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        final class Buffer {
            var out = Data()
            var err = Data()
            let lock = NSLock()
        }
        let buffer = Buffer()

        do {
            try process.run()
        } catch {
            return CLIResult(code: -1, out: "", err: error.localizedDescription)
        }

        let readers = DispatchGroup()
        readers.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            buffer.lock.lock(); buffer.out = data; buffer.lock.unlock()
            readers.leave()
        }
        readers.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            buffer.lock.lock(); buffer.err = data; buffer.lock.unlock()
            readers.leave()
        }

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }

        var timedOut = false
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 2)
            }
        }
        _ = readers.wait(timeout: .now() + 3)

        buffer.lock.lock()
        let out = String(data: buffer.out, encoding: .utf8) ?? ""
        let err = String(data: buffer.err, encoding: .utf8) ?? ""
        buffer.lock.unlock()

        return CLIResult(code: process.terminationStatus, out: out, err: err, timedOut: timedOut)
    }

    // MARK: - 会话列表

    func listSessions(limit: Int) throws -> [ListedSession] {
        guard let executable = resolveExecutable() else { throw CLIListError.notInstalled }
        let result = run(executable, ["--list", "--limit", String(limit), "--json"], timeout: 30)
        let combined = result.err + "\n" + result.out
        if combined.contains("login_required") || combined.contains("需要登录") {
            throw CLIListError.loginRequired
        }
        if result.timedOut { throw CLIListError.failed("读取会话超时") }
        if result.out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let message = result.err.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CLIListError.failed(message.isEmpty ? "CLI 没有返回内容" : message)
        }
        if let sessions = parseSessions(result.out), !sessions.isEmpty {
            return sessions
        }
        if let sessions = parseTextList(result.out) {
            return sessions
        }
        throw CLIListError.badOutput(String(result.out.prefix(300)))
    }

    /// 兼容 JSON 多种外层结构（并剥掉 CLI 打在 stdout 上的日志行）
    private func parseSessions(_ json: String) -> [ListedSession]? {
        var text = json
        if let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}") {
            text = String(text[first...last])
        }
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        guard let array = Self.findSessionArray(root) else { return nil }
        var sessions: [ListedSession] = []
        for element in array {
            guard let dict = element as? [String: Any] else { continue }
            let id = Self.stringValue(dict, keys: ["session_id", "conversationId", "conversation_id", "id", "sessionId"])
            guard let id, !id.isEmpty else { continue }
            let title = Self.stringValue(dict, keys: ["title", "name", "summary"]) ?? "未命名会话"
            let cwd = Self.stringValue(dict, keys: ["cwd", "workspace", "project", "projectPath"])
            let updated = Self.dateValue(dict, keys: ["updated_at", "updatedAt", "update_time", "lastUpdate", "modifiedAt"]) ?? Date()
            sessions.append(ListedSession(id: id, title: title, updatedAt: updated, cwd: cwd))
        }
        return sessions
    }

    private static func findSessionArray(_ node: Any) -> [Any]? {
        if let dict = node as? [String: Any] {
            for key in ["sessions", "conversations", "items", "list"] {
                if let array = dict[key] as? [Any], array.contains(where: { $0 is [String: Any] }) {
                    return array
                }
            }
            for (_, value) in dict {
                if let found = findSessionArray(value) { return found }
            }
        } else if let array = node as? [Any] {
            if array.contains(where: { $0 is [String: Any] }) { return array }
            for value in array {
                if let found = findSessionArray(value) { return found }
            }
        }
        return nil
    }

    private static func stringValue(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
            if let value = dict[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    private static func dateValue(_ dict: [String: Any], keys: [String]) -> Date? {
        for key in keys {
            if let raw = dict[key] as? String {
                if let date = ISO8601DateFormatter().date(from: raw) { return date }
                let withFraction = ISO8601DateFormatter()
                withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = withFraction.date(from: raw) { return date }
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZZZZZ"
                formatter.locale = Locale(identifier: "en_US_POSIX")
                if let date = formatter.date(from: raw) { return date }
            }
            if let number = dict[key] as? NSNumber {
                let value = number.doubleValue
                if value > 0 {
                    return Date(timeIntervalSince1970: value > 1_000_000_000_000 ? value / 1000 : value)
                }
            }
        }
        return nil
    }

    /// 兜底：解析 `ID  标题` 的纯文本输出
    private func parseTextList(_ text: String) -> [ListedSession]? {
        var sessions: [ListedSession] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard let first = parts.first, first.allSatisfy({ $0.isNumber }), first.count >= 6 else { continue }
            let title = parts.count > 1 ? String(parts[1]) : "未命名会话"
            sessions.append(ListedSession(id: String(first), title: title, updatedAt: Date(), cwd: nil))
        }
        return sessions.isEmpty ? nil : sessions
    }

    // MARK: - 导出会话（深度检测）

    struct ExportInfo {
        var turns: Int
        var lastPrompt: String?
        var hasAnswer: Bool
    }

    func exportSession(_ id: String) throws -> ExportInfo {
        guard let executable = resolveExecutable() else { throw CLIListError.notInstalled }
        let result = run(executable, ["--export", id], timeout: 40)
        if result.timedOut { throw CLIListError.failed("导出超时") }
        guard let data = result.out.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else {
            throw CLIListError.badOutput("导出的会话无法解析")
        }
        var turns: Int = 0
        var lastPrompt: String?
        var hasAnswer = false
        if let array = root as? [Any] {
            turns = array.count
            if let last = array.last as? [String: Any] {
                lastPrompt = (last["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let response = last["response"] as? String {
                    hasAnswer = !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }
        }
        return ExportInfo(turns: turns, lastPrompt: lastPrompt.map { String($0.prefix(160)) }, hasAnswer: hasAnswer)
    }

    /// 登录状态检测
    func authStatus() -> CLIState {
        guard let executable = resolveExecutable() else { return .notInstalled }
        let result = run(executable, ["auth", "status"], timeout: 20)
        let text = result.out + result.err
        if text.contains("login_required") || text.contains("未登录") { return .loginRequired }
        if text.contains("已登录") || text.lowercased().contains("logged") { return .ready }
        return result.ok ? .ready : .failed(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}