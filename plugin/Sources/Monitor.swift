import Foundation
import Combine
#if !CLI_ONLY
import AppKit
#endif

func secondsNow() -> Int { Int(Date().timeIntervalSince1970) }

@MainActor
func codexIsOpen() -> Bool {
    #if !CLI_ONLY
    if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").isEmpty { return true }
    #endif
    // pgrep returns only PIDs. Ignore our RPC child and idle background servers.
    let check = Process()
    check.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    check.arguments = ["-u", String(getuid()), "-f", #"(^|/)codex( *$| +(exec|resume|fork|run|--[^ ]+|-\w)( |$))|/Applications/(ChatGPT|Codex)\.app/Contents/MacOS/(ChatGPT|Codex)( |$)"#]
    check.standardOutput = FileHandle.nullDevice
    check.standardError = FileHandle.nullDevice
    do { try check.run(); check.waitUntilExit(); return check.terminationStatus == 0 }
    catch { return false }
}

// The scheduler and the display share one monotonic deadline. UI redraws
// never cause a quota request or subtract time from a separate counter.
struct PollWait {
    let seconds: Int
    let deadline: ContinuousClock.Instant
    let started: Date

    init(seconds: Int, now: ContinuousClock.Instant = .now) {
        self.seconds = seconds
        deadline = now.advanced(by:.seconds(seconds))
        started = Date()
    }

    func remaining(at now: ContinuousClock.Instant = .now) -> Int {
        let span = now.duration(to:deadline)
        guard span > .zero else { return 0 }
        let parts = span.components
        return min(seconds,Int(parts.seconds) + (parts.attoseconds > 0 ? 1 : 0))
    }
}

struct PollResult {
    let finished: Date
    let success: Bool
}

enum GuardEvent: String { case started, used, finished, interrupted, review, stopped }

@MainActor
final class Monitor: ObservableObject {
    // Opaque handle for the login seen during consent. Rotate on any identity change.
    private(set) var accountRef = UUID()
    @Published var snapshot: Snapshot?
    @Published var showingHistory = false
    @Published private(set) var history: [ResetEntry] = []
    @Published private(set) var historyError = false
    private var store: ResetHistory?

    @Published private(set) var pendingForAccount = false
    static let historyMessage = Message("无法读写重置历史，请检查文件后刷新。","Check history file access and refresh.")
    static let changedMessage = Message("账号已变化，守护已停止。请为当前账号重新开启。","Account changed. Monitoring stopped. Start again for this account.")
    var notify: (GuardEvent,Message) -> Void = { _,_ in }
    @Published private(set) var latestEvent: GuardEvent?
    @Published private(set) var latestEventAt: Date?
    private func emit(_ event:GuardEvent,_ message:Message) {
        latestEvent = event
        latestEventAt = Date()
        notify(event,message)
    }
    @discardableResult
    func loadHistory(preflight:Bool = false) -> Bool {
        store = snapshot.flatMap { ResetHistory(directory:journal.directory,snapshot:$0) }
        pendingForAccount = pending && store != nil && (try? journal.readPending())?.scope == store?.scope
        do {
            guard let store else { throw CocoaError(.fileReadUnknown) }
            history = try preflight ? store.preflight() : store.read()
            if preflight { historyError = false }
            return !historyError
        } catch {
            history = []
            historyError = true
            return false
        }
    }

    func openHistory() {
        guard !confirming else { return }
        loadHistory()
        showingHistory = true
    }

    private func save(_ entry: ResetEntry, in log: ResetHistory, remove: Bool = false) throws {
        let entries = try log.save(entry, remove:remove)
        if store?.file == log.file {
            history = entries
            historyError = false
        }
    }

    @Published var preset: Int? = 5
    @Published var custom = ""
    var threshold: Int? {
        if let preset { return Threshold.range.contains(preset) ? preset : nil }
        return Threshold.parse(custom)
    }
    @Published private var selectedMaximum = 1
    @Published private(set) var verifyingInventory = false
    static let noCardsMessage = Message("没有可用重置卡。新卡到账后，请刷新再开启守护。",
                                       "No resets available. Refresh when you get a new credit.")
    var availableResets: Int? { snapshot?.usableResetCount(secondsNow()) }
    var cap: Int { stale ? 0 : availableResets ?? 0 }
    var noCards: Bool { !stale && availableResets == 0 }
    // The current selection follows inventory. An authorized session keeps its
    // original budget even if the number of remaining credits changes.
    var maximum: Int {
        get { session?.maximum ?? min(selectedMaximum, cap) }
        set { if !running { selectedMaximum = newValue } }
    }
    private func reconcileSelection(reset: Bool = false) {
        guard !running else { return }
        selectedMaximum = reset ? 1 : max(1, min(selectedMaximum, cap))
    }
    @Published var duration: GuardDuration? = .standard
    @Published var notificationState = "off"
    var toggleNotifications: (() -> Void)?
    @Published var notificationMessage: Message?
    @Published private(set) var term: GuardTerm?
    @Published private(set) var endedAt: Date?
    private var expiry: Task<Void,Never>?
    var now: () -> Date = { Date() }
    var remainingSeconds: Int? { term?.remaining(at:now()) }
    var waitingForCards: Bool {
        guard let session, let snapshot, used < session.maximum else { return false }
        return session.candidate(snapshot,now:secondsNow()) == nil
    }
    @discardableResult
    func checkExpiry() -> Bool {
        guard running else { return false }
        if remainingSeconds == 0 {
            if !committing {
                stop(Message("守护时间已到，本次使用 \(used) 张。","Monitoring expired. Resets used: \(used)."),event:.finished)
            }
            return false
        }
        return true
    }

    private func startClock(_ duration:GuardDuration) {
        let limit = GuardTerm(duration,start:now())
        term = limit
        endedAt = nil
        expiry?.cancel()
        if let deadline = limit.deadline {
            expiry = Task { [weak self] in
                do { try await ContinuousClock().sleep(until:deadline,tolerance:.milliseconds(20)) } catch { return }
                guard !Task.isCancelled else { return }
                self?.checkExpiry()
            }
        }
    }
    @Published private(set) var session: Session?
    @Published var background = false
    @Published var pinned = false
    struct Proposal: Identifiable {
        let id = UUID()
        let rule: Session
        let immediate: Bool
        let duration: GuardDuration
        var uncommon: Bool { rule.threshold > 10 }
    }
    @Published private(set) var proposal: Proposal?
    var confirming: Bool { proposal != nil }
    @Published private(set) var used = 0
    private var requireFirstCheck = false
    private var poller: Task<Void,Never>?
    var automaticPolling = false
    @Published var interval = PollingInterval() {
        didSet {
            guard let value = interval.seconds, value != appliedSeconds else { return }
            appliedSeconds = value
            // Changing cadence only resets the wait. Never interrupt an RPC or
            // replace the session and its existing card budget.
            if let waiting {
                nextPoll = PollWait(seconds:pollDelay)
                waiting.cancel()
            }
        }
    }
    @Published private(set) var appliedSeconds = PollingInterval.defaultSeconds
    @Published private(set) var failures = 0
    private var waiting: Task<Void, Error>?
    @Published private(set) var nextPoll: PollWait?
    @Published private(set) var lastPoll: PollResult?
    @Published private(set) var manualResult: PollResult?
    @Published private(set) var manualChecking = false
    private var scheduledAfterRead: CheckedContinuation<Void,Never>?
    var latestCheck: PollResult? { manualResult ?? lastPoll }
    var waitForPoll: (PollWait) async throws -> Void = { wait in
        try await ContinuousClock().sleep(until:wait.deadline, tolerance:.milliseconds(25))
    }
    var pollDelay: Int { PollingInterval.delay(appliedSeconds,failures:failures) }
    var fastPolling: Bool { appliedSeconds < PollingInterval.warnBelow }
    var uncommon: Bool { (threshold ?? 0) > 10 }
    @Published var busy = false
    @Published var committing = false
    @Published var pending: Bool
    @Published var note: Message?
    @Published var updated: Date?
    @Published var stale = true
    let journal: Journal
    let foregroundClient: @MainActor () -> Bool
    let makeClient: () -> Client

    init(journal: Journal, isOpen: @escaping @MainActor () -> Bool = codexIsOpen,
         client: @escaping () -> Client = { AppServer() }) {
        self.journal = journal
        self.pending = journal.pending
        self.foregroundClient = isOpen
        self.makeClient = client
    }
    var running: Bool { session != nil }
    var immediate: Bool { cap > 0 && !waitingForCards && (snapshot?.remaining ?? 101) < (threshold ?? 0) }
    var canStart: Bool {
        !busy && !stale && !historyError && duration != nil && !pending && !running && !confirming && snapshot != nil && threshold != nil && interval.seconds != nil &&
            snapshot?.issue(secondsNow()) == nil && maximum > 0 && selectedMaximum <= cap
    }

    // Read the account again before accepting a limit. Do not silently launch
    // a smaller session if the displayed or approved number is no longer valid.
    func verifyInventory(for requested: Int) async -> String? {
        guard !busy, !running, !confirming, !pending else { return "busy" }
        let identity = accountRef
        let hadAccount = snapshot != nil
        verifyingInventory = true
        defer { verifyingInventory = false }
        await check(readOnly:true)
        guard verifyingInventory else { return "cancelled" }
        guard !stale, let snapshot else { return "refresh_required" }
        guard !hadAccount || identity == accountRef else {
            note = Self.changedMessage
            return "account_changed"
        }
        if noCards { return "no_resets" }
        guard availableResets != nil, snapshot.issue(secondsNow()) == nil else { return "refresh_required" }
        guard requested >= 1, requested <= cap else {
            note = Message("当前仅有 \(cap) 张可用重置卡，请重新选择上限。",
                           "Only \(cap) resets available. Review the limit before starting.")
            return "invalid_maximum"
        }
        return nil
    }

    func startFromPanel(accepting id: UUID? = nil) async {
        guard id == proposal?.id else { return }
        let confirmed = proposal
        if confirmed != nil { proposal = nil }
        guard canStart, await verifyInventory(for:confirmed?.rule.maximum ?? maximum) == nil else { return }
        if let confirmed, immediate == confirmed.immediate {
            if loadHistory(preflight:true) { begin(confirmed) }
        } else {
            // A change in immediate-spend risk invalidates the old proposal.
            requestStart()
        }
    }

    // CLI consent is collected by the caller. The service still enforces the
    // cap, identity, timing, and additional high/immediate flags in Controller.
    func requestStart(cliAuthorized: Bool = false) {
        guard !running, !busy, !confirming, snapshot != nil, loadHistory(preflight:true),
              canStart, let duration, let s = snapshot, let threshold,
              let rule = Session(s, threshold: threshold, maximum: maximum, now: secondsNow()) else { return }
        showingHistory = false
        let request = Proposal(rule:rule,immediate:immediate,duration:duration)
        guard !cliAuthorized && (request.uncommon || request.immediate || duration == .forever) else {
            begin(request)
            return
        }
        proposal = request
        let id = request.id
        DispatchQueue.main.asyncAfter(deadline:.now()+120) { [weak self] in
            self?.cancelProposal(id)
        }
    }

    func cancelProposal(_ id: UUID) {
        if proposal?.id == id { proposal = nil }
    }

    private func begin(_ request: Proposal) {
        let rule = request.rule
        guard canStart, let snapshot, threshold == rule.threshold,
              maximum == rule.maximum, immediate == request.immediate,
              duration == request.duration, rule.matches(snapshot)
        else { return }
        requireFirstCheck = !request.immediate
        failures = 0
        lastPoll = nil
        manualResult = nil
        used = 0
        note = nil
        session = rule
        startClock(request.duration)
        emit(.started,Message("守护已开启，本次最多 \(rule.maximum) 张。","Monitoring started. Limit: \(rule.maximum)."))
        if automaticPolling { poll() }
    }

    private func poll() {
        poller?.cancel()
        poller = Task { [weak self] in
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                  reason: "Monitor Codex quota")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            var reader: Client?
            var renewAt = Date.distantPast
            while !Task.isCancelled, let self, self.checkExpiry() {
                // Keep short-interval polling lightweight, but periodically
                // rebuild the connection and refresh the full card inventory.
                if Date() >= renewAt { reader = nil }
                let newConnection = reader == nil
                let client = reader ?? self.makeClient()
                if newConnection { renewAt = Date().addingTimeInterval(60) }
                // A manual check must not swallow a scheduled poll when they coincide.
                if self.busy {
                    await withCheckedContinuation { self.scheduledAfterRead = $0 }
                    guard !Task.isCancelled, self.running else { return }
                }
                let performed = await self.check(pollClient:client, light:!newConnection)
                guard !Task.isCancelled, self.running else { return }
                if performed {
                    self.failures = self.stale ? min(6,self.failures+1) : 0
                    reader = self.stale || self.appliedSeconds >= 60 ? nil : client
                }
                // The delay starts after completion. No concurrent queries or
                // catch-up burst when the Mac wakes from sleep.
                while !Task.isCancelled && self.running {
                    let countdown = self.nextPoll ?? PollWait(seconds:self.pollDelay)
                    self.nextPoll = countdown
                    let sleep = self.waitForPoll
                    let pause = Task { try await sleep(countdown) }
                    self.waiting = pause
                    let result = await pause.result
                    guard !Task.isCancelled else { return }
                    self.waiting = nil
                    if case .success = result, !pause.isCancelled { self.nextPoll = nil; break }
                }
            }
        }
    }

    func stop(_ reason: Message = Message("已停止守护。", "Monitoring stopped."), event:GuardEvent = .stopped) {
        guard !committing else { return }
        verifyingInventory = false
        if running {
            endedAt = now()
            emit(event,reason)
        }
        expiry?.cancel()
        expiry = nil
        proposal = nil
        poller?.cancel()
        poller = nil
        waiting?.cancel()
        waiting = nil
        nextPoll = nil
        failures = 0
        session = nil
        reconcileSelection()
        note = reason
    }
    // Do not rely on the account a stale window happens to display.
    func acknowledge() async {
        guard !busy, !running, pending, pendingForAccount, let originalStore = store,
              let expected = try? journal.readPending(), expected.scope == originalStore.scope else { return }
        busy = true
        defer { busy = false }
        do {
            let current = try await makeClient().read()
            display(current)
            guard let verified = store, expected.scope == verified.scope, pendingForAccount else {
                note = Self.changedMessage
                return
            }
            try journal.resolve(expected.id,for:verified)
            pending = false
            pendingForAccount = false
            stale = true
            note = Message("已解除锁定，请刷新后再开启守护。", "Unlocked. Refresh before starting.")
        } catch {
            stale = true
            note = Message("未能核对账号，已保留锁定。", "Could not verify account. Lock retained.")
        }
    }
    @discardableResult
    private func display(_ s: Snapshot) -> Bool {
        let changed = snapshot?.accountId != s.accountId || snapshot?.identity?.userKey != s.identity?.userKey ||
            snapshot?.identity?.workspaceRouting?.chatgptAccountId != s.identity?.workspaceRouting?.chatgptAccountId
        if changed { accountRef = UUID() }
        snapshot = s
        if changed || store == nil || historyError || pending { loadHistory(preflight:true) }
        updated = Date()
        stale = false
        if let session, !session.matches(s) {
            stop(Self.changedMessage,event:.interrupted)
            reconcileSelection(reset:true)
            return false
        }
        reconcileSelection(reset:changed)
        return true
    }
    func check(readOnly: Bool = false) async {
        _ = await check(pollClient:nil, light:false, readOnly:readOnly)
    }

    // Always read fresh data and never enter the redemption path from a user test.
    @discardableResult
    func checkNow() async -> Bool {
        await check(pollClient:nil, light:false, readOnly:true, manual:true)
    }

    private func check(pollClient: Client?, light: Bool, readOnly: Bool = false, manual: Bool = false) async -> Bool {
        guard !busy, !confirming else { return false }
        busy = true
        manualChecking = manual
        defer {
            manualChecking = false
            busy = false
            let waiter = scheduledAfterRead
            scheduledAfterRead = nil
            waiter?.resume()
        }
        await performCheck(client:pollClient ?? makeClient(), light:light, readOnly:readOnly)
        let result = PollResult(finished:Date(),success:!stale && snapshot?.remaining != nil)
        if manual {
            manualResult = result
        } else if pollClient != nil {
            manualResult = nil
            lastPoll = result
        }
        return true
    }

    private func performCheck(client: Client, light: Bool, readOnly: Bool) async {
        do {
            let snapshot: Snapshot
            if light, let previous = self.snapshot, let rule = session {
                snapshot = try await client.poll(previous:previous,threshold:rule.threshold)
            } else {
                snapshot = try await client.read()
            }
            guard display(snapshot) else { return }
            if running && !checkExpiry() { return }
            if readOnly && running {
                if !pending { note = nil }
                return
            }
            guard let rule = session else {
                if !pending { note = nil }
                return
            }
            switch rule.evaluate(snapshot, now: secondsNow()) {
            case .watch:
                if let left = snapshot.remaining, left >= rule.threshold || waitingForCards { requireFirstCheck = false }
                note = nil
            case .stop(let message): stop(message,event:.interrupted)
            case .redeem(let id):
                guard !requireFirstCheck else {
                    stop(Message("复查时额度已低于阈值，请重新确认立即用卡。", "Usage changed. Confirm immediate redemption before starting."),event:.interrupted)
                    return
                }
                guard foregroundClient() else { note = Message("等待 Codex 打开，暂不兑换。", "Waiting for Codex to open. No reset used."); return }
                // Never redeem from a long-lived connection or cached card details.
                let verified = light ? makeClient() : client
                let fresh = try await verified.read()
                guard display(fresh), checkExpiry() else { return } // Stop remains available during both reads.
                let decision = rule.evaluate(fresh, now: secondsNow())
                if case .stop(let message) = decision { stop(message,event:.interrupted); return }
                guard decision == .redeem(id), foregroundClient() else {
                    note = Message("条件有变化，本轮未用卡。", "Conditions changed. No reset used.")
                    return
                }
                await apply(verified, rule, id, fresh)
            }
        } catch {
            stale = true
            if running || !pending {
                note = (error as? GuardError)?.message ?? Message("无法读到有效额度，请检查 Codex 登录。", "Usage unavailable. Check your Codex login.")
            }
        }
    }

    private func apply(_ client: Client, _ original: Session, _ id: String, _ fresh: Snapshot) async {
        guard checkExpiry() else { return }
        var rule = original
        let key = UUID()
        // A crash or lost reply leaves an unconfirmed row, never a false success.
        guard let log = ResetHistory(directory:journal.directory,snapshot:fresh), let before = fresh.remaining else {
            stop(Message("无法核对历史记录账号，未发送兑换请求。","Account not verified. No reset requested."),event:.interrupted)
            return
        }
        do { try journal.begin(key,for:log) } catch {
            pending = journal.pending
            loadHistory()
            stop(Message("写入本地记录失败，未发送兑换请求。","Could not save the receipt. No request sent."),event:pending ? .review : .interrupted)
            return
        }
        var entry = ResetEntry(id:key, timestamp:secondsNow(),threshold:rule.threshold,before:before,
            windows:fresh.windows.filter { $0.left < rule.threshold }.compactMap(\.windowDurationMins),
            outcome:.unconfirmed)
        do { try save(entry,in:log) } catch {
            try? journal.resolve(key,for:log)
            pending = journal.pending
            historyError = true
            stop(Message("无法保存重置历史，未发送兑换请求。","History unavailable. No reset requested."),event:.interrupted)
            return
        }
        guard checkExpiry(), rule.evaluate(fresh, now:secondsNow()) == .redeem(id) else {
            do {
                try save(entry,in:log,remove:true)
                try journal.resolve(key,for:log)
            } catch {
                pending = journal.pending
                loadHistory()
                stop(Self.historyMessage,event:.interrupted)
            }
            return
        }
        committing = true
        let result: String
        do { result = try await client.consume(id: id, key: key) }
        catch { result = "unknown" }
        committing = false
        guard ["reset","alreadyRedeemed","nothingToReset","noCredit"].contains(result) else {
            pending = true
            pendingForAccount = (try? journal.readPending())?.scope == log.scope
            stale = true
            stop(Message("兑换结果未知，请核对 Codex 用量历史。", "Reset unconfirmed. Check Codex usage history."),event:.review)
            return
        }
        let consumed = result == "reset" || result == "alreadyRedeemed"
        if consumed { entry.outcome = .used }
        do {
            try save(entry,in:log,remove:!consumed)
            try journal.resolve(key,for:log)
        } catch {
            historyError = true
            pending = true
            pendingForAccount = (try? journal.readPending())?.scope == log.scope
            stale = true
            stop(Message("记录尚未清除，请核对 Codex 用量历史。", "Record still pending. Check Codex usage history."),event:.review)
            return
        }
        guard consumed else {
            if result == "noCredit" {
                rule.reject(id)
                session = rule
                note = Message("这张卡已不可用，等待新卡。","Reset unavailable. Waiting for a new one.")
                checkExpiry()
            } else {
                stale = true
                stop(Message("没有可重置的额度，本次未用卡。", "No eligible quota. No reset used."),event:.interrupted)
            }
            return
        }
        rule.record(id)
        used = rule.used.count
        session = rule
        emit(.used,Message("已使用 1 张重置卡，本轮共 \(rule.used.count)/\(rule.maximum) 张。","One reset used. Session total: \(rule.used.count)/\(rule.maximum)."))
        if !checkExpiry() { return }
        let total = "本次已用 \(rule.used.count) 张"
        let used = "Used \(rule.used.count) of \(rule.maximum)"
        note = Message(total + "，正在核对额度…", used + ". Checking quota…")
        do {
            let after = try await client.read()
            display(after)
            if after.accountId == rule.account, after.identity?.userKey == rule.userKey,
               after.identity?.workspaceRouting?.chatgptAccountId.map({$0 == rule.account}) ?? true,
               fresh.windows.allSatisfy({ w in after.windows.contains { $0.windowDurationMins == w.windowDurationMins } }) {
                entry.after = after.windows.filter { entry.windows.contains($0.windowDurationMins ?? 0) }.map(\.left).min()
                do { try save(entry,in:log) } catch { historyError = true }
            }
            guard running else { return }
            guard rule.verifyRefill(after, previous: fresh) else {
                stop(Message(total + "，未确认额度恢复，已停止。", used + ". Refill unconfirmed. Stopped."),event:.interrupted)
                return
            }
            session = rule
            if rule.used.count >= rule.maximum {
                stop(Message(total + "，额度已回升，守护结束。", used + ". Quota restored. Stopped."),event:.finished)
            } else if case .stop(let reason) = rule.evaluate(after, now: secondsNow()) {
                stop(reason,event:.interrupted)
            } else { note = Message(total + "，额度已回升。", used + ". Quota restored.") }
        } catch {
            stale = true
            stop(Message(total + "，刷新失败，已停止。", used + ". Refresh failed. Stopped."),event:.interrupted)
        }
    }
}
