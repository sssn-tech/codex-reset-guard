import Foundation
import Darwin

struct Command: Decodable {
    let command: String
    let threshold, maximum, limit, intervalSeconds: Int?
    let background, pinned, allowReset, allowImmediate, allowHigh, reviewed: Bool?
    let language, accountSuffix, accountRef, duration: String?
}

@MainActor
final class Controller {
    let model: Monitor
    let defaults: UserDefaults
    var uiAvailable = true
    var headless = false
    var shutdown: (() -> Void)?
    var show: () -> Void = {}
    var hide: () -> Void = {}
    var visible: () -> Bool = { true }
    init(_ model: Monitor, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
    }
    var lang: Language { Language(rawValue: defaults.string(forKey:"language") ?? "") ?? .zh }

    func reply(_ error: String? = nil, historyLimit: Int? = nil) -> Data {
        let m = model, s = m.snapshot
        var fields: [String: Any] = [
            "ok":error == nil, "online":true, "running":m.running, "visible":visible(),
            "pinned":m.pinned, "background":m.background, "language":lang.rawValue, "maximum":m.maximum,
            "used":m.used, "checking":m.busy, "redeeming":m.committing, "locked":m.pending,
            "stale":m.stale, "confirming":m.confirming, "uncommonThreshold":m.uncommon,
            "immediate":m.immediate, "canStart":m.canStart, "pid":getpid()
        ]
        fields["serviceVersion"] = "0.7.1"
        if s?.accountId != nil { fields["accountRef"] = m.accountRef.uuidString }
        fields["headless"] = headless
        fields["uiAvailable"] = uiAvailable
        fields["notifications"] = m.notificationState
        fields["historyError"] = m.historyError
        fields["lockedForCurrentAccount"] = m.pendingForAccount
        fields["duration"] = m.duration?.raw
        fields["waitingForCards"] = m.running && m.waitingForCards
        fields["maxSelectable"] = m.cap
        fields["remainingBudget"] = m.running ? max(0,(m.session?.maximum ?? 0) - m.used) : 0
        fields["event"] = m.latestEvent?.rawValue
        fields["eventAt"] = m.latestEventAt.map { Int($0.timeIntervalSince1970) }
        if let term = m.term {
            fields["startedAt"] = Int(term.start.timeIntervalSince1970)
            fields["sessionExpiresAt"] = term.end.map { Int($0.timeIntervalSince1970) }
            fields["sessionDuration"] = term.duration.raw
            fields["endedAt"] = m.endedAt.map { Int($0.timeIntervalSince1970) }
            if m.running { fields["remainingSeconds"] = m.remainingSeconds }
        }
        if let limit = historyLimit {
            fields["source"] = "local"
            fields["usedCount"] = m.history.filter { $0.outcome == .used }.count
            fields["totalEntries"] = m.history.count
            fields["entries"] = m.history.prefix(limit).map { record in
                var row: [String:Any] = ["timestamp":record.timestamp, "threshold":record.threshold,
                    "before":record.before, "windows":record.windows, "outcome":record.outcome.rawValue]
                row["after"] = record.after
                return row
            }
        }
        fields["intervalSeconds"] = m.appliedSeconds
        fields["nextPollInSeconds"] = m.nextPoll?.remaining()
        if let last = m.lastPoll {
            fields["lastPollAt"] = Int(last.finished.timeIntervalSince1970)
            fields["lastPollSucceeded"] = last.success
        }
        fields["intervalValid"] = m.interval.seconds != nil
        fields["fastPolling"] = m.fastPolling
        fields["effectiveIntervalSeconds"] = m.pollDelay
        if let check = m.latestCheck {
            fields["lastCheckAt"] = Int(check.finished.timeIntervalSince1970)
            fields["lastCheckSucceeded"] = check.success
            fields["lastCheckSource"] = m.manualResult == nil ? "automatic" : "manual"
        }
        if m.fastPolling {
            fields["intervalWarning"] = lang("高频轮询可能增加耗电并触发限流，建议 30–60 秒。",
                                             "Fast polling may increase power use and hit rate limits. Prefer 30–60s.")
        }
        fields["error"] = error
        fields["threshold"] = m.threshold
        fields["remaining"] = s?.remaining
        fields["windows"] = s?.windows.map {
            ["minutes":$0.windowDurationMins, "remaining":$0.left, "resetsAt":$0.resetsAt]
                .compactMapValues { $0 }
        }
        fields["resets"] = m.availableResets
        fields["expiresAt"] = s?.cards(secondsNow()).first?.expiresAt
        fields["plan"] = s?.bucket.planType
        fields["planLabel"] = s?.planLabel
        if !defaults.bool(forKey:"hideAccount") {
            fields["accountSuffix"] = s?.accountId.map { String($0.suffix(6)) }
        }
        fields["updatedAt"] = m.updated.map { Int($0.timeIntervalSince1970) }
        let unavailable = !m.running && m.noCards ? Monitor.noCardsMessage : nil
        fields["message"] = (m.note ?? s?.issue(secondsNow()) ?? unavailable).map { lang($0) }
        return (try? JSONSerialization.data(withJSONObject:fields, options:.sortedKeys)) ?? Data(#"{"ok":false,"error":"encoding"}"#.utf8)
    }

    func handle(_ input: Data) async -> Data {
        guard let req = try? JSONDecoder().decode(Command.self, from:input) else { return reply("invalid_request") }
        let m = model
        if m.running { m.checkExpiry() }
        switch req.command {
        case "status": return reply()
        case "history":
            let limit = req.limit ?? 20
            guard (1...200).contains(limit) else { return reply("invalid_limit") }
            guard m.snapshot?.accountId != nil else { return reply("account_unavailable") }
            m.loadHistory()
            return m.historyError ? reply("history_unavailable") : reply(historyLimit:limit)
        case "show":
            guard uiAvailable else { return reply("ui_unavailable") }
            show()
            return reply()
        case "shutdown":
            guard headless, !m.running, !m.confirming, !m.busy, let shutdown else { return reply("not_idle_headless") }
            shutdown()
            return reply()
        case "stop":
            guard !m.committing else { return reply("redemption_in_flight") }
            if m.running || m.confirming || m.verifyingInventory { m.stop() }
            return reply()
        default: break
        }
        guard !m.confirming else { return reply("confirmation_required") }
        switch req.command {
        case "hide":
            if headless { return reply() }
            guard m.background else { return reply("background_off") }
            hide()
            return reply()
        case "refresh":
            guard await m.checkNow() else { return reply("busy") }
            return reply(m.manualResult?.success == true ? nil : "refresh_failed")
        case "unlock":
            guard req.reviewed == true else { return reply("review_required") }
            guard m.pending, !m.running, !m.busy else { return reply("not_reviewable") }
            guard m.pendingForAccount else { return reply("original_account_required") }
            await m.acknowledge()
            return reply(m.pending ? "review_failed" : nil)
        case "configure", "start": break
        default: return reply("unknown_command")
        }
        let start = req.command == "start"
        if let interval = req.intervalSeconds, !PollingInterval.range.contains(interval) { return reply("invalid_interval") }
        if start && req.intervalSeconds == nil && m.interval.seconds == nil { return reply("invalid_interval") }
        let span = req.duration.flatMap(GuardDuration.init)
        if req.duration != nil && span == nil { return reply("invalid_duration") }
        let editing = req.threshold != nil || req.maximum != nil || req.duration != nil || start
        if editing {
            guard !m.running else { return reply("already_running") }
            guard !m.busy else { return reply("busy") }
            guard !m.pending else { return reply("locked") }
            if let t = req.threshold, !Threshold.range.contains(t) { return reply("invalid_threshold") }
            if let max = req.maximum, max < 1 || max > Int(Int32.max) { return reply("invalid_maximum") }
            if let ref = req.accountRef, m.accountRef.uuidString != ref { return reply("account_changed") }
            if let suffix = req.accountSuffix, m.snapshot?.accountId.map({ String($0.suffix(6)) }) != suffix {
                return reply("account_changed")
            }
        }
        if let language = req.language, Language(rawValue: language) == nil { return reply("invalid_language") }
        if start && (req.allowReset != true || req.threshold == nil || req.maximum == nil) {
            return reply("authorization_required")
        }
        if let requested = req.maximum, let error = await m.verifyInventory(for:requested) {
            return reply(error)
        }
        if start {
            guard !m.stale, let s = m.snapshot, s.issue(secondsNow()) == nil, let left = s.remaining,
                  let t = req.threshold, let updated = m.updated, Date().timeIntervalSince(updated) < 90
            else { return reply("refresh_required") }
            if left < t && req.allowImmediate != true { return reply("immediate_confirmation_required") }
            if t > 10 && req.allowHigh != true { return reply("high_threshold_confirmation_required") }

        }
        if start { m.duration = span ?? .standard }
        else if let span { m.duration = span }
        if let t = req.threshold {
            m.preset = Threshold.presets.contains(t) ? t : nil
            m.custom = m.preset == nil ? String(t) : ""
            if !m.stale { m.note = nil }
        }
        if let seconds = req.intervalSeconds { m.interval = PollingInterval(seconds) }
        if let max = req.maximum { m.maximum = max }
        if let language = req.language { defaults.set(language, forKey:"language") }
        if let pinned = req.pinned { m.pinned = pinned; defaults.set(pinned,forKey:"pinned") }
        if let bg = req.background {
            if !bg && !headless && !visible() { show() }
            m.background = bg
            defaults.set(bg,forKey:"background")
        }
        if start {
            m.requestStart(cliAuthorized:true)
            if m.confirming { return reply("confirmation_required") }
            if !m.running { return reply(m.historyError ? "history_unavailable" : "not_started") }
        }
        return reply()
    }
}

// The instance lock is acquired before binding. No TCP port, shell dispatch,
// credentials, or raw reset operations are exposed through this socket.
final class LocalSocket {
    private var fd: Int32 = -1
    private let path: String
    init(directory: URL) { path = directory.appendingPathComponent("control.sock").path }
    func start(_ controller: Controller) throws {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bytes = path.utf8CString
        let failure = GuardError(Message("无法创建本地命令接口。", "Cannot open the local command socket."))
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { throw failure }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from:bytes.map { UInt8(bitPattern:$0) }) }
        let sock = socket(AF_UNIX, SOCK_STREAM, 0)
        guard sock >= 0 else { throw failure }
        _ = fcntl(sock, F_SETFD, FD_CLOEXEC)
        unlink(path)
        let length = socklen_t(addr.sun_len)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to:sockaddr.self, capacity:1) { Darwin.bind(sock, $0, length) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(sock, 8) == 0 else {
            close(sock); throw failure
        }
        fd = sock
        DispatchQueue.global(qos:.utility).async {
            while true {
                let conn = accept(sock, nil, nil)
                if conn < 0 { if errno == EINTR { continue }; break }
                _ = fcntl(conn, F_SETFD, FD_CLOEXEC)
                var uid: uid_t = 0, gid: gid_t = 0
                guard getpeereid(conn, &uid, &gid) == 0, uid == getuid() else { close(conn); continue }
                _ = fcntl(conn, F_SETNOSIGPIPE, 1)
                DispatchQueue.global(qos:.utility).async {
                    guard let data = Self.request(conn) else { close(conn); return }
                    Task {
                        let result = await controller.handle(data)
                        let output = FileHandle(fileDescriptor:conn, closeOnDealloc:true)
                        try? output.write(contentsOf:result)
                        try? output.close()
                    }
                }
            }
        }
    }
    private static func request(_ conn: Int32) -> Data? {
        var body = Data()
        var chunk = [UInt8](repeating:0, count:1024)
        let deadline = ProcessInfo.processInfo.systemUptime + 3
        while body.count < 4096 && ProcessInfo.processInfo.systemUptime < deadline {
            var p = pollfd(fd:conn, events:Int16(POLLIN), revents:0)
            guard poll(&p, 1, 3000) > 0 else { return nil }
            let count = read(conn, &chunk, 1024)
            if count <= 0 { return nil }
            body.append(contentsOf:chunk.prefix(count))
            if body.last == 10 { return body }
        }
        return nil
    }
    func shutdown() {
        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            close(fd)
            fd = -1
            unlink(path)
        }
    }
}
