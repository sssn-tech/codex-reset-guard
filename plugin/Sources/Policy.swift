import Foundation

struct Limit: Decodable {
    let usedPercent: Int
    let windowDurationMins: Int?
    let resetsAt: Int?
    var left: Int { 100 - usedPercent }
}

struct Credit: Decodable {
    let id, resetType, status: String
    let expiresAt: Int?
    func eligible(at now: Int) -> Bool {
        !id.isEmpty && resetType == "codexRateLimits" && status == "available"
            && (expiresAt ?? Int.max) > now
    }
}

struct Inventory: Decodable {
    let availableCount: Int
    let credits: [Credit]?
    func available(at now: Int) -> [Credit] {
        guard availableCount > 0 else { return [] }
        var seen = Set<String>()
        return (credits ?? []).filter { $0.eligible(at: now) && seen.insert($0.id).inserted }
            .sorted { ($0.expiresAt ?? Int.max) < ($1.expiresAt ?? Int.max) }
    }
}

// Matches openai/codex, codex-rs/tui/src/subscription.rs. Only personal
// plan codes qualify. Business codes can contain the same suffixes.
enum PlanLabel {
    static func display(_ code: String?) -> String? {
        guard let raw = code?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(),
              !raw.isEmpty, raw != "unknown" else { return nil }
        switch raw {
        case "prolite": return "Pro 100"
        case "pro": return "Pro 200"
        case "promax": return "Pro 500"
        default: return raw.replacingOccurrences(of:"_",with:" ").capitalized
        }
    }
}

struct Bucket: Decodable {
    let limitId, planType, rateLimitReachedType: String?
    let primary, secondary: Limit?
    let spendControlReached: Bool?
}

struct Identity: Decodable {
    struct Account: Decodable {
        let type: String
        let email, planType, workspaceName: String?
    }
    struct Routing: Decodable { let chatgptAccountId: String? }
    let account: Account?
    let userId: String?
    let workspaceRouting: Routing?

    var userKey: String? { userId ?? account?.email?.lowercased() }
}

enum Threshold {
    static let presets = [3, 5]
    static let range = 2...100
    static func parse(_ text: String) -> Int? { wholeNumber(text, in:range) }
}

struct PollingInterval: Equatable {
    static let presets = [30, 60]
    static let range = 1...300
    static let defaultSeconds = 60
    static let warnBelow = 10
    var preset: Int?
    var custom: String

    init(_ seconds: Int = defaultSeconds) {
        let value = Self.range.contains(seconds) ? seconds : Self.defaultSeconds
        preset = Self.presets.contains(value) ? value : nil
        custom = preset == nil ? String(value) : ""
    }

    var seconds: Int? {
        if let preset { return Self.range.contains(preset) ? preset : nil }
        return wholeNumber(custom,in:Self.range)
    }

    static func delay(_ seconds: Int, failures: Int) -> Int {
        guard failures > 0 else { return seconds }
        let first = max(15, seconds * 2)
        return min(300,first << min(5, failures - 1))
    }
}

private func wholeNumber(_ text: String, in range: ClosedRange<Int>) -> Int? {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty, input.count <= 3,
          input.utf8.allSatisfy({ (48...57).contains($0) }),
          let number = Int(input), range.contains(number) else { return nil }
    return number
}

struct Snapshot: Decodable {
    var identity: Identity? = nil
    let accountId: String?
    let rateLimitsByLimitId: [String: Bucket]?
    let rateLimits: Bucket
    var rateLimitResetCredits: Inventory?
    var bucket: Bucket { rateLimitsByLimitId?["codex"] ?? rateLimits }
    var planLabel: String? {
        PlanLabel.display(bucket.planType) ?? PlanLabel.display(identity?.account?.planType)
    }
    var windows: [Limit] {
        [bucket.primary, bucket.secondary].compactMap { $0 }.filter {
            [300,10080].contains($0.windowDurationMins) && (0...100).contains($0.usedPercent)
        }
    }
    var remaining: Int? { windows.map(\.left).min() }
    func cards(_ now: Int) -> [Credit] { rateLimitResetCredits?.available(at: now) ?? [] }
    // Both the account total and distinct, currently redeemable IDs must
    // support a new budget. A missing inventory is different from zero.
    func usableResetCount(_ now: Int) -> Int? {
        guard let inventory = rateLimitResetCredits, inventory.availableCount >= 0 else { return nil }
        if inventory.availableCount == 0 { return 0 }
        guard inventory.credits != nil else { return nil }
        return min(inventory.availableCount, cards(now).count)
    }
    // Only reuse details on a non-triggering poll of the same account.
    func withCachedCards(from previous: Snapshot, threshold: Int) -> Snapshot? {
        guard let remaining, remaining >= threshold, let accountId,
              previous.accountId == accountId, previous.identity?.userKey == identity?.userKey,
              let inventory = rateLimitResetCredits,
              inventory.availableCount == previous.rateLimitResetCredits?.availableCount,
              previous.rateLimitResetCredits?.credits != nil else { return nil }
        var result = self
        if inventory.credits == nil { result.rateLimitResetCredits = previous.rateLimitResetCredits }
        return result
    }

    func issue(_ now: Int) -> Message? {
        if let routedId = identity?.workspaceRouting?.chatgptAccountId, routedId != accountId {
            return Message("账号与用量不匹配，请重新刷新。", "Account and usage do not match. Refresh to verify.")
        }
        guard accountId?.isEmpty == false, bucket.limitId == "codex", !windows.isEmpty else {
            return Message("无法核对账号或主额度窗口，已停用自动兑换。", "Cannot verify the account or quota. Auto-redeem is off.")
        }
        if bucket.spendControlReached == true ||
            (bucket.rateLimitReachedType != nil && bucket.rateLimitReachedType != "rate_limit_reached") {
            return Message("检测到其他用量限制，已停用自动兑换。", "Another usage limit applies. Auto-redeem is off.")
        }
        guard let count = rateLimitResetCredits?.availableCount else { return Message("暂时无法读取重置卡余额。", "Reset balance unavailable.") }
        if count == 0 { return nil } // An existing session may wait. Session.init gates new starts.
        if count < 0 || cards(now).isEmpty { return Message("无法核对有效的重置卡明细，请稍后刷新。", "Cannot verify available resets. Refresh later.") }
        return nil
    }
}

enum Decision: Equatable {
    case watch, stop(Message), redeem(String)
}

struct Session {
    let account: String
    let userKey: String?
    let threshold, maximum: Int
    private(set) var rejected = Set<String>()
    private(set) var used = Set<String>()
    private(set) var needsRefill = false
    init?(_ snapshot: Snapshot, threshold: Int, maximum: Int, now: Int) {
        guard let id = snapshot.accountId, snapshot.issue(now) == nil,
              Threshold.range.contains(threshold), maximum >= 1,
              let limit = snapshot.usableResetCount(now), maximum <= limit
        else { return nil }
        self.account = id
        self.userKey = snapshot.identity?.userKey
        self.threshold = threshold
        self.maximum = maximum

    }
    func matches(_ snapshot: Snapshot) -> Bool {
        snapshot.accountId == account && snapshot.identity?.userKey == userKey &&
            (snapshot.identity?.workspaceRouting?.chatgptAccountId.map { $0 == account } ?? true)
    }
    func candidate(_ snapshot: Snapshot, now: Int) -> Credit? {
        snapshot.cards(now).first { !used.contains($0.id) && !rejected.contains($0.id) }
    }
    mutating func reject(_ id:String) { rejected.insert(id) }
    func evaluate(_ snapshot: Snapshot, now: Int) -> Decision {
        guard matches(snapshot) else { return .stop(Message("账号已变化，守护已停止。", "Account changed. Monitoring stopped.")) }
        guard used.count < maximum else { return .stop(Message("已达到本次用卡上限，守护已结束。", "Session limit reached. Monitoring stopped.")) }
        if let reason = snapshot.issue(now) { return .stop(reason) }
        guard let card = candidate(snapshot,now:now) else { return .watch }
        guard let left = snapshot.remaining, left < threshold else {
            return .watch
        }
        guard !needsRefill else { return .watch }
        let low = snapshot.windows.filter { $0.left < threshold }
        guard low.allSatisfy({ ($0.resetsAt ?? 0) > now }) else { return .watch }
        return .redeem(card.id)
    }
    mutating func record(_ id: String) {
        used.insert(id)
        needsRefill = true
    }
    mutating func verifyRefill(_ after: Snapshot, previous: Snapshot) -> Bool {
        guard after.accountId == account, after.identity?.userKey == userKey,
              previous.windows.allSatisfy({ old in
                  after.windows.contains { $0.windowDurationMins == old.windowDurationMins && $0.left >= threshold }
              }), (after.remaining ?? 0) >= threshold else { return false }
        needsRefill = false
        return true
    }
}

enum GuardDuration: Equatable {
    case finite(Int, Unit)
    case forever
    enum Unit: String, CaseIterable {
        case minutes = "m", hours = "h", days = "d"
        var seconds: Int {
            switch self { case .minutes:60; case .hours:3600; case .days:86400 }
        }
        func label(_ lang: Language) -> String {
            switch self { case .minutes:lang("分钟","min"); case .hours:lang("小时","hr"); case .days:lang("天","days") }
        }
    }
    static let standard = GuardDuration.finite(8,.hours)
    init?(_ input:String) {
        if input == "forever" { self = .forever; return }
        guard let last = input.last, let unit = Unit(rawValue:String(last)) else { return nil }
        let digits = input.dropLast()
        guard digits.count <= 6, digits.first != "0", digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let n = Int(digits), n > 0 else { return nil }
        self = .finite(n,unit)
    }
    var seconds:Int? { if case let .finite(n,u) = self { return n * u.seconds }; return nil }
    var raw:String { if case let .finite(n,u) = self { return String(n)+u.rawValue }; return "forever" }
    func label(_ lang: Language) -> String {
        if case let .finite(n,u) = self { return "\(n) " + u.label(lang) }
        return lang("永久","Forever")
    }
}

struct GuardTerm {
    let duration: GuardDuration
    let start: Date
    let deadline: ContinuousClock.Instant?
    var end: Date? { duration.seconds.map { start.addingTimeInterval(Double($0)) } }
    init(_ duration:GuardDuration, start:Date, clock:ContinuousClock.Instant = .now) {
        self.duration = duration
        self.start = start
        deadline = duration.seconds.map { clock.advanced(by:.seconds($0)) }
    }
    func remaining(at wall:Date = Date(), clock:ContinuousClock.Instant = .now) -> Int? {
        guard let end, let deadline else { return nil }
        let delta = clock.duration(to:deadline).components
        let seconds = Double(delta.seconds) + Double(delta.attoseconds)/1e18
        return max(0,Int(ceil(min(end.timeIntervalSince(wall),seconds))))
    }
    func countdown(_ lang: Language) -> String {
        guard let left = remaining() else { return duration.label(lang) }
        let time = String(format:"%02d:%02d:%02d",(left/3600)%24,(left/60)%60,left%60)
        return (left >= 86400 ? String(left/86400) + lang("天 ","d ") : "") + time
    }
}
