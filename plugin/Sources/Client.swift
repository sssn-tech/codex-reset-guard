import Foundation
import Darwin

struct GuardError: Error {
    let message: Message
    init(_ message: Message) { self.message = message }
}

protocol Client {
    func read() async throws -> Snapshot
    func poll(previous: Snapshot, threshold: Int) async throws -> Snapshot
    func consume(id: String, key: UUID) async throws -> String
}

extension Client {
    func poll(previous: Snapshot, threshold: Int) async throws -> Snapshot { try await read() }
}

// A light poll may reuse a reader. Recheck and redemption share a fresh connection.
actor AppServer: Client {
    private let child = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data()
    private var sequence = 0
    private var initialized = false
    private struct Response<T: Decodable>: Decodable { let result: T }
    private struct Empty: Decodable {}
    private struct Outcome: Decodable { let outcome: String }

    // Include absolute PATH entries for CLI installations managed by e.g. nvm.
    // Finder launches may only inherit the macOS system paths.
    static func searchDirectories(_ path: String) -> [String] {
        var dirs = ["/usr/bin", "/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        for item in path.split(separator:":") where item.hasPrefix("/") && !dirs.contains(String(item)) {
            dirs.append(String(item))
        }
        return dirs
    }

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dirs = Self.searchDirectories(ProcessInfo.processInfo.environment["PATH"] ?? "")
        let paths = [home.path + "/.local/bin/codex", "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                     "/Applications/Codex.app/Contents/Resources/codex"] + dirs.map { $0 + "/codex" }
        child.executableURL = paths.first(where: FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
        child.currentDirectoryURL = home
        child.arguments = ["app-server", "--stdio"]
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        child.environment = ProcessInfo.processInfo.environment.merging(["PATH":dirs.joined(separator:":")]) { _, new in new }
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }
    deinit {
        try? input.fileHandleForWriting.close()
        if child.isRunning { child.terminate() }
    }

    private func send(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    private func call<T: Decodable>(_ method: String, _ params: [String: Any]) throws -> T {
        sequence += 1
        try send(["id": sequence, "method": method, "params": params])
        let end = ProcessInfo.processInfo.systemUptime + 18
        while ProcessInfo.processInfo.systemUptime < end {
            if let i = buffer.firstIndex(of: 10) {
                let line = buffer[..<i]
                buffer.removeSubrange(...i)
                guard let obj = try JSONSerialization.jsonObject(with: line) as? [String: Any],
                      obj["id"] as? Int == sequence, obj["method"] == nil else { continue }
                if obj["error"] != nil { throw GuardError(Message("Codex 无法完成请求，请检查登录和网络。", "Codex request failed. Check your login and connection.")) }
                return try JSONDecoder().decode(Response<T>.self, from: line).result
            }
            var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            if Darwin.poll(&fd, 1, 250) < 1 { continue }
            let data = output.fileHandleForReading.availableData
            guard !data.isEmpty, buffer.count < 4_194_304 else { throw GuardError(Message("Codex 连接已断开。", "Codex disconnected.")) }
            buffer.append(data)
        }
        throw GuardError(Message("读取超时，请检查网络。", "Request timed out. Check your connection."))
    }

    func read() async throws -> Snapshot { try fetch(light:false) }

    func poll(previous: Snapshot, threshold: Int) async throws -> Snapshot {
        let current = try fetch(light:true)
        if let combined = current.withCachedCards(from:previous,threshold:threshold) { return combined }
        return try fetch(light:false)
    }

    private func fetch(light: Bool) throws -> Snapshot {
        if !initialized {
            guard child.executableURL != nil else { throw GuardError(Message("未找到 Codex，请安装 CLI 或检查 PATH。", "Codex not found. Install the CLI or check PATH.")) }
            try child.run()
            let _: Empty = try call("initialize", ["clientInfo": ["name":"codex_quota_guard", "version":"0.7.0"], "capabilities": NSNull()])
            try send(["method":"initialized"])
            initialized = true
        }
        let identity: Identity = try call("account/read", ["refreshToken": false])
        guard identity.account?.type == "chatgpt" else {
            throw GuardError(Message("请使用 ChatGPT 账号登录 Codex。", "Sign in to Codex with ChatGPT."))
        }
        var snapshot: Snapshot = try call("account/rateLimits/read", light ? ["excludeResetCreditDetails":true] : [:])
        snapshot.identity = identity
        return snapshot
    }

    func consume(id: String, key: UUID) async throws -> String {
        let reply: Outcome = try call("account/rateLimitResetCredit/consume",
                                      ["creditId": id, "idempotencyKey": key.uuidString])
        return reply.outcome
    }
}

struct Journal {
    let directory: URL
    var marker: URL { directory.appendingPathComponent("pending") }
    var pending: Bool { FileManager.default.fileExists(atPath: marker.path) }
    static let local = Journal(directory: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/CodexResetGuard"))
    func acquire() throws -> Int32 {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let fd = open(directory.appendingPathComponent("guard.lock").path,
                      O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if fd >= 0 { close(fd) }
            throw GuardError(Message("已有守护窗口或无法获取运行锁。", "Another window is open or the lock is unavailable."))
        }
        return fd
    }
    struct Pending: Codable, Equatable {
        let id: UUID
        let scope: String
        let created: Int
    }
    func begin(_ key: UUID, for log: ResetHistory) throws {
        let record = Pending(id:key, scope:log.scope, created:Int(Date().timeIntervalSince1970))
        try JSONEncoder().encode(record).write(to:marker,options:.withoutOverwriting)
    }
    func readPending() throws -> Pending {
        let data = try Data(contentsOf:marker)
        if let record = try? JSONDecoder().decode(Pending.self,from:data) { return record }
        // Old versions stored just the UUID. Require a unique matching ledger.
        guard let id = UUID(uuidString:String(decoding:data,as:UTF8.self)) else { throw CocoaError(.fileReadCorruptFile) }
        let files = try FileManager.default.contentsOfDirectory(at:directory.appendingPathComponent("history"),includingPropertiesForKeys:nil)
        var matches:[Pending] = []
        for url in files where url.pathExtension == "json" {
            let entries = try JSONDecoder().decode([ResetEntry].self,from:Data(contentsOf:url))
            if let entry = entries.first(where:{ $0.id == id }) {
                matches.append(Pending(id:id,scope:url.deletingPathExtension().lastPathComponent,created:entry.timestamp))
            }
        }
        guard matches.count == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return matches[0]
    }
    func resolve(_ id:UUID, for log:ResetHistory) throws {
        let record = try readPending()
        guard record.id == id && record.scope == log.scope else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.removeItem(at:marker)
    }
}
