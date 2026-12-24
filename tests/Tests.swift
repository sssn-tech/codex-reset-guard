import Foundation

// This test executable injects a fake for every read and redemption.
final class Fake: Client {
    var snapshots: [Snapshot] = []
    var redeemed = [String]()
    var keys = Set<UUID>()
    var result = "reset"
    var onRead: (() async -> Void)?
    func read() async throws -> Snapshot {
        if let action = onRead { await action() }
        guard !snapshots.isEmpty else { throw GuardError(Message("Unavailable", "Unavailable")) }
        return snapshots.removeFirst()
    }
    func consume(id: String, key: UUID) async throws -> String {
        precondition(keys.insert(key).inserted)
        redeemed.append(id)
        if result == "timeout" { throw GuardError(Message("Timeout", "Timeout")) }
        return result
    }
}

func sample(_ left: Int, cards: [String] = ["later","soon"], account: String? = "me",
            hours: Int? = nil, reset: Int = secondsNow()+3600) -> Snapshot {
    let bucket = Bucket(limitId:"codex", planType:"pro", rateLimitReachedType:nil,
                        primary: Limit(usedPercent:100-left,windowDurationMins:10080,resetsAt:reset),
                        secondary: hours.map { Limit(usedPercent:100-$0,windowDurationMins:300,resetsAt:reset) },
                        spendControlReached:false)
    let details = cards.map { Credit(id:$0,resetType:"codexRateLimits",status:"available",
                                      expiresAt:secondsNow()+($0 == "later" ? 240 : $0 == "expired" ? -1 : 120)) }
    return Snapshot(accountId:account,rateLimitsByLimitId:nil,rateLimits:bucket,
                    rateLimitResetCredits:Inventory(availableCount:cards.count,credits:details))
}

@main @MainActor struct Tests {
    static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let journal = Journal(directory: dir)
        let fd = try journal.acquire()
        defer { close(fd); try? FileManager.default.removeItem(at:dir) }
        precondition((try? journal.acquire()) == nil)
        let paths = AppServer.searchDirectories(".:bin::/opt/example/bin:/bin:/opt/example/bin")
        precondition(paths == ["/usr/bin", "/bin", "/opt/homebrew/bin", "/usr/local/bin", "/opt/example/bin"])
        print("PASS — CLI search accepts absolute directories only and drops duplicates")
        try await sessionTests(dir)
        let now = secondsNow()
        for (code,label) in [("prolite","Pro 100"),("pro","Pro 200"),("promax","Pro 500"),("plus","Plus")] {
            precondition(PlanLabel.display(code) == label)
        }
        precondition(PlanLabel.display("self_serve_business_prolite") != "Pro 100")
        precondition(PlanLabel.display(nil) == nil && PlanLabel.display("unknown") == nil)
        precondition(sample(9).planLabel == "Pro 200")
        print("PASS — Pro 100/200/500 mapping and unrelated plans")
        let start = ContinuousClock.now
        for seconds in [1,30,60,300] {
            let wait = PollWait(seconds:seconds,now:start)
            precondition(wait.remaining(at:start) == seconds)
            precondition(wait.remaining(at:start.advanced(by:.milliseconds(990))) == seconds)
            precondition(wait.remaining(at:start.advanced(by:.seconds(1))) == seconds - 1)
            precondition(wait.remaining(at:wait.deadline) == 0)
            precondition(wait.remaining(at:wait.deadline.advanced(by:.seconds(2))) == 0)
        }
        precondition(PollingInterval().seconds == 60 && PollingInterval.presets == [30,60])
        for n in [1,9,10,30,60,299,300] {
            var choice = PollingInterval()
            choice.preset = nil
            choice.custom = String(n)
            precondition(choice.seconds == n)
            precondition(PollingInterval(n).seconds == n)
        }
        for text in ["0","-1","301","1.2","x","1s","", "3000"] {
            var choice = PollingInterval()
            choice.preset = nil
            choice.custom = text
            precondition(choice.seconds == nil)
        }
        precondition((0...6).map { PollingInterval.delay(1,failures:$0) } == [1,15,30,60,120,240,300])
        precondition(PollingInterval.delay(300,failures:3) == 300)
        do {
            let full = sample(8)
            var light = sample(7)
            light.rateLimitResetCredits = Inventory(availableCount:2,credits:nil)
            let combined = light.withCachedCards(from:full,threshold:5)
            precondition(combined?.remaining == 7 && combined?.cards(now).count == 2)
            precondition(light.withCachedCards(from:sample(8,account:"other"),threshold:5) == nil)
            precondition(light.withCachedCards(from:full,threshold:10) == nil)
            light.rateLimitResetCredits = Inventory(availableCount:1,credits:nil)
            precondition(light.withCachedCards(from:full,threshold:5) == nil)
        }
        do {
            let f = Fake()
            f.snapshots = [sample(20),sample(20)]
            let m = Monitor(journal:journal,isOpen:{true},client:{f})
            let ctl = Controller(m)
            func configure(_ sec:Int) async -> [String:Any] {
                let data = await ctl.handle(Data("{\"command\":\"configure\",\"intervalSeconds\":\(sec)}".utf8))
                return try! JSONSerialization.jsonObject(with:data) as! [String:Any]
            }
            await m.check()
            m.interval.preset = nil
            precondition(!m.canStart && m.appliedSeconds == 60)
            precondition(m.lastPoll == nil && m.nextPoll == nil)
            let slow = await configure(300)
            precondition(slow["intervalSeconds"] as? Int == 300 && m.canStart)
            var delays:[Int] = []
            m.automaticPolling = true
            m.waitForPoll = { wait in
                delays.append(wait.seconds)
                try await Task.sleep(nanoseconds:30_000_000_000)
            }
            m.requestStart()
            for _ in 0..<100 where delays.isEmpty { try await Task.sleep(nanoseconds:2_000_000) }
            precondition(m.nextPoll?.remaining() == 300 && m.lastPoll?.success == true)
            let stamp = m.lastPoll?.finished
            await m.check(readOnly:true) // simulate a failed manual refresh
            precondition(m.lastPoll?.finished == stamp && m.lastPoll?.success == true)
            let fast = await configure(1)
            precondition(fast["nextPollInSeconds"] as? Int == 1 && fast["lastPollSucceeded"] as? Bool == true)
            precondition(fast["fastPolling"] as? Bool == true && fast["intervalWarning"] != nil)
            for _ in 0..<100 where delays.count < 2 { try await Task.sleep(nanoseconds:2_000_000) }
            precondition(delays == [300,1] && m.running && m.maximum == 1)
            for invalid in [-1,0,301] {
                let rejected = await configure(invalid)
                precondition(rejected["error"] as? String == "invalid_interval" && m.appliedSeconds == 1)
            }
            let normal = await configure(10)
            precondition(normal["fastPolling"] as? Bool == false && normal["intervalWarning"] == nil)
            m.stop()
            precondition(!m.running && f.redeemed.isEmpty && m.nextPoll == nil)
        }
        do {
            let f = Fake()
            f.snapshots = [sample(30)]
            let m = Monitor(journal:journal,isOpen:{true},client:{f})
            await m.check()
            m.interval = PollingInterval(1)
            var delays:[Int] = []
            m.automaticPolling = true
            m.waitForPoll = { wait in
                delays.append(wait.seconds)
                precondition(m.nextPoll?.seconds == wait.seconds && m.lastPoll?.success == (delays.count == 3))
                if delays.count == 2 { f.snapshots = [sample(25)] }
                if delays.count == 3 { m.stop() }
                try await Task.sleep(nanoseconds:5_000_000)
            }
            m.requestStart()
            for _ in 0..<100 where m.running { try await Task.sleep(nanoseconds:5_000_000) }
            precondition(delays == [15,30,1] && !m.stale && !m.running)
        }
        print("PASS — deadline rounding, rescheduling, automatic-only results, retry and stop")
        print("PASS — intervals 1–300, active rescheduling, fast warning, backoff/recovery, light read safety")
        do {
            let f = Fake()
            let m = Monitor(journal:journal,isOpen:{true},client:{f})
            let ctl = Controller(m)
            f.snapshots = [sample(25),sample(24)]
            await m.checkNow()
            precondition(m.manualResult?.success == true && m.lastPoll == nil && !m.running)
            m.automaticPolling = true
            m.requestStart()
            for _ in 0..<100 where m.nextPoll == nil { try await Task.sleep(for:.milliseconds(3)) }
            let deadline = m.nextPoll?.deadline
            let first = m.lastPoll?.finished
            precondition(deadline != nil && first != nil && m.manualResult == nil)
            f.snapshots = [sample(1)]
            f.onRead = { @MainActor in
                precondition(m.manualChecking && m.busy)
                let repeated = await m.checkNow()
                precondition(!repeated)
            }
            let response = await ctl.handle(Data(#"{"command":"refresh"}"#.utf8))
            let state = try JSONSerialization.jsonObject(with:response) as! [String:Any]
            precondition(state["lastCheckSource"] as? String == "manual" && state["lastCheckSucceeded"] as? Bool == true)
            precondition(m.manualResult?.success == true && m.snapshot?.remaining == 1 && m.running && m.used == 0)
            precondition(m.nextPoll?.deadline == deadline && m.lastPoll?.finished == first && f.redeemed.isEmpty)
            f.onRead = nil
            await m.checkNow()
            precondition(m.latestCheck?.success == false && m.stale && m.lastPoll?.success == true)
            precondition(!m.manualChecking && !m.busy && m.nextPoll?.deadline == deadline)
            f.snapshots = [sample(22)]
            await m.checkNow()
            precondition(m.latestCheck?.success == true && !m.stale && m.snapshot?.remaining == 22)
            m.stop()
        }
        do {
            let f = Fake()
            f.snapshots = [sample(45),sample(44),sample(42),sample(40)]
            let m = Monitor(journal:journal,isOpen:{true},client:{f})
            await m.checkNow()
            m.automaticPolling = true
            var waits = 0
            m.waitForPoll = { _ in
                waits += 1
                try await Task.sleep(for:waits == 1 ? .milliseconds(35) : .seconds(60))
            }
            m.requestStart()
            for _ in 0..<100 where m.nextPoll == nil { try await Task.sleep(for:.milliseconds(2)) }
            f.onRead = { @MainActor in
                f.onRead = nil
                try? await Task.sleep(for:.milliseconds(70))
            }
            await m.checkNow()
            for _ in 0..<100 where waits < 2 { try await Task.sleep(for:.milliseconds(2)) }
            precondition(m.running && m.snapshot?.remaining == 40 && m.manualResult == nil)
            precondition(waits == 2 && m.used == 0 && f.redeemed.isEmpty)
            m.stop()
        }
        print("PASS — read-only check, duplicate clicks, live results, failure/recovery, coincident scheduled check")
        precondition(Threshold.presets == [3,5])
        for text in ["", "-1", "+4", "0", "1", "101", "130", "150", "2.5", "45%", "abc", "2 5", "12345678901234567890"] {
            precondition(Threshold.parse(text) == nil)
        }
        for value in [2,3,5,10,17,99,100] {
            precondition(Threshold.parse(String(value)) == value)
            let fake = Fake()
            let monitor = Monitor(journal:journal,isOpen:{ true },client:{ fake })
            fake.snapshots = [sample(value),sample(value),sample(value-1),sample(value-1),sample(100)]
            await monitor.check()
            monitor.preset = nil
            monitor.custom = "101"
            monitor.requestStart(cliAuthorized:true)
            precondition(!monitor.canStart && !monitor.running)
            monitor.custom = String(value)
            precondition(!monitor.immediate && monitor.canStart)
            monitor.requestStart(cliAuthorized:true)
            if let request = monitor.proposal { monitor.respond(to:request.id,accept:true) }
            await monitor.check()
            precondition(monitor.running && fake.redeemed.isEmpty)
            await monitor.check()
            precondition(!monitor.running && fake.redeemed == ["soon"])
        }
        for value in [-1,0,1,101,Int.max] {
            precondition(Session(sample(2), threshold:value, maximum:1, now:now) == nil)
        }
        print("PASS — 3%/5% presets, custom boundaries, invalid input, strict comparison")
        do {
            let profile = try JSONDecoder().decode(Identity.self,from:Data(#"{"account":{"type":"chatgpt","email":"alex@example.com","planType":"pro","workspaceName":null},"userId":"user-a","workspaceRouting":{"chatgptAccountId":"me"}}"#.utf8))
            var original = sample(1)
            original.identity = profile
            precondition(profile.account?.email == "alex@example.com" && profile.account?.workspaceName == nil)
            precondition(original.issue(now) == nil)
            var changed = sample(1)
            changed.identity = Identity(account:profile.account,userId:"user-b",workspaceRouting:nil)
            let f = Fake()
            f.snapshots = [original,original,changed]
            let m = Monitor(journal:journal,isOpen:{true},client:{f})
            await m.check()
            m.requestStart(cliAuthorized:true)
            await m.check()
            precondition(f.redeemed.isEmpty && !m.running)
            precondition(Language.en(m.note!).contains("Account changed"))
            precondition(Language.zh(m.note!).contains("账号已变化"))
            changed.identity = Identity(account:profile.account,userId:"user-a",workspaceRouting:.init(chatgptAccountId:"elsewhere"))
            precondition(changed.issue(now) != nil)
        }
        print("PASS — account decoding, same workspace user switch, routing mismatch, translated status")
        for (left,t,review) in [(8,3,false),(10,10,false),(50,10,false),(8,10,true),(20,11,true),(8,50,true)] {
            let fake = Fake()
            fake.snapshots = [sample(left)]
            let m = Monitor(journal:journal,isOpen:{true},client:{fake})
            await m.check()
            m.preset = nil
            m.custom = String(t)
            m.requestStart()
            precondition(m.confirming == review && m.running != review)
            if let request = m.proposal {
                precondition(request.immediate == (left < t) && request.uncommon == (t > 10))
                m.respond(to:request.id,accept:false)
                precondition(!m.running && !m.confirming)
                m.requestStart()
                m.respond(to:request.id,accept:true)
                precondition(!m.running && m.confirming)
                m.respond(to:m.proposal!.id,accept:true)
            }
            precondition(m.running && !m.confirming && fake.redeemed.isEmpty)
        }
        print("PASS — one-click starts, in-panel review for immediate or high threshold, cancelled/stale confirmation")
        do {
            let f = Fake()
            f.snapshots = [sample(8)]
            let m = Monitor(journal:journal,isOpen:{true},client:{ f })
            await m.check()
            let suite = UUID().uuidString
            let prefs = UserDefaults(suiteName:suite)!
            defer { prefs.removePersistentDomain(forName:suite) }
            let controller = Controller(m, defaults:prefs)
            var screen = true
            controller.hide = { screen = false }
            controller.show = { screen = true }
            controller.visible = { screen }
            func send(_ req:String) async -> String {
                let data = await controller.handle(Data(req.utf8))
                let result = try! JSONSerialization.jsonObject(with:data) as! [String:Any]
                return result["error"] as? String ?? "ok"
            }
            var code = await send(#"{"command":"start","threshold":5,"maximum":1}"#)
            precondition(code == "authorization_required" && !m.running)
            code = await send(#"{"command":"start","threshold":10,"maximum":1,"allowReset":true}"#)
            precondition(code == "immediate_confirmation_required" && !m.running)
            code = await send(#"{"command":"configure","pinned":true,"background":true,"threshold":12}"#)
            precondition(code == "ok" && m.background && m.pinned && m.threshold == 12)
            code = await send(#"{"command":"start","threshold":12,"maximum":1,"allowReset":true,"allowImmediate":true}"#)
            precondition(code == "high_threshold_confirmation_required" && !m.confirming && !m.running)
            code = await send(#"{"command":"start","threshold":12,"maximum":1,"allowReset":true,"allowImmediate":true,"allowHigh":true}"#)
            precondition(code == "ok" && m.running && !m.confirming)
            code = await send(#"{"command":"stop"}"#)
            precondition(code == "ok" && !m.confirming && !m.running)
            code = await send(#"{"command":"start","threshold":5,"maximum":1,"allowReset":true}"#)
            precondition(code == "ok" && m.running)
            code = await send(#"{"command":"configure","threshold":50}"#)
            precondition(code == "already_running" && m.threshold == 5)
            code = await send(#"{"command":"hide"}"#)
            precondition(code == "ok" && !screen && m.running)
            f.snapshots = [sample(4)]
            await m.check()
            precondition(!m.running && f.redeemed.isEmpty)
            code = await send(#"{"command":"configure","background":false}"#)
            precondition(code == "ok" && screen && !m.background)
        }
        print("PASS — 10 vs 11, immediate consent, cancelled confirmation, CLI/GUI parity, stale start")
        do {
            let fake = Fake()
            fake.snapshots = [sample(8),sample(8),sample(1),sample(1),sample(100)]
            let m = Monitor(journal:journal,isOpen:{true},client:{fake})
            m.automaticPolling = true
            m.waitForPoll = { _ in try await Task.sleep(nanoseconds:20_000_000) }
            m.background = true
            await m.check()
            m.requestStart(cliAuthorized:true)
            for _ in 0..<100 where m.running { try await Task.sleep(nanoseconds:10_000_000) }
            precondition(!m.running && m.used == 1 && fake.redeemed == ["soon"])
        }
        print("PASS — automatic polling without a window, one authorized simulated redemption")
        var rule = Session(sample(8),threshold:5,maximum:1,now:now)!
        precondition(rule.evaluate(sample(5),now:now) == .watch)
        precondition(rule.evaluate(sample(4),now:now) == .redeem("soon"))
        precondition(rule.evaluate(sample(0),now:now) == .redeem("soon"))
        precondition(rule.evaluate(sample(8,hours:3),now:now) == .redeem("soon"))
        precondition(rule.evaluate(sample(0,reset:now),now:now) == .watch)
        precondition(Session(sample(8),threshold:5,maximum:3,now:now) != nil)
        precondition(Session(sample(8, cards:["expired"]),threshold:5,maximum:1,now:now) == nil)
        precondition(Session(sample(8, cards:["x","x"]),threshold:5,maximum:2,now:now) != nil)
        precondition(Session(sample(8,account:nil),threshold:5,maximum:1,now:now) == nil)
        precondition(Session(sample(-1),threshold:5,maximum:1,now:now) == nil)
        rule = Session(sample(8),threshold:10,maximum:1,now:now)!
        precondition(rule.evaluate(sample(10),now:now) == .watch)
        precondition(rule.evaluate(sample(8),now:now) == .redeem("soon"))
        print("PASS — lock, strict 5/10, both windows, missing or malformed data, expiry, caps")

        func setup(_ maximum: Int = 1, open: Bool = true) async -> (Monitor,Fake) {
            let fake = Fake()
            let m = Monitor(journal:journal,isOpen:{ open },client:{ fake })
            fake.snapshots = [sample(3)]
            await m.check()
            precondition(!m.running && fake.redeemed.isEmpty)
            m.maximum = maximum
            m.requestStart(cliAuthorized:true)
            precondition(m.running)
            return (m,fake)
        }
        let low = sample(2), full = sample(100,cards:["later"])
        for fresh in [sample(5),sample(15),sample(1,account:"other"),sample(1,cards:[]),
                      sample(2,cards:["replacement"])] {
            let (m,f) = await setup()
            f.snapshots = [low,fresh]
            await m.check()
            precondition(f.redeemed.isEmpty && !journal.pending)
        }
        do {
            let (m,f) = await setup(open:false)
            f.snapshots = [low,low]
            await m.check()
            precondition(f.redeemed.isEmpty && m.running)
        }
        do {
            let (m,f) = await setup()
            f.snapshots = [low,low]
            f.onRead = { @MainActor in if f.snapshots.count == 1 { m.stop() } }
            await m.check()
            f.onRead = nil
            precondition(f.redeemed.isEmpty && !m.running)
        }
        print("PASS — no dispatch after refill, switch, missing card, closed client or stop during recheck")
        for result in ["reset","alreadyRedeemed","nothingToReset","noCredit"] {
            let (m,f) = await setup()
            f.result = result
            f.snapshots = [low,low,full,low,low]
            await m.check()
            if result == "noCredit" { precondition(m.running); m.stop() }
            precondition(!m.running && !journal.pending)
            await m.check()
            precondition(f.redeemed == ["soon"])
        }
        do {
            let (m,f) = await setup(2)
            let later = sample(1,cards:["later"])
            f.snapshots = [low,low,full,later,later,sample(100,cards:[])]
            await m.check()
            precondition(m.running && f.redeemed == ["soon"])
            await m.check()
            precondition(!m.running && f.redeemed == ["soon","later"])
        }
        for tail in [[],[sample(1,cards:["later"])]] {
            let (m,f) = await setup(2)
            f.snapshots = [low,low] + tail
            await m.check()
            precondition(!m.running && f.redeemed == ["soon"])
        }
        print("PASS — 1/2-card limits, expiry order, four outcomes, stop without confirmed recovery")
        do {
            let (m,f) = await setup(2)
            f.snapshots = [low,low,low,low]
            f.result = "timeout"
            await m.check()
            precondition(!m.running && journal.pending)
            let next = Monitor(journal:journal,isOpen:{true},client:{ f })
            await next.check()
            next.requestStart(cliAuthorized:true)
            precondition(!next.running && f.redeemed == ["soon"])
            f.snapshots = [low]
            await next.acknowledge()
            precondition(!next.canStart && !journal.pending)
        }
        print("PASS — ambiguous redemption stays locked across relaunch, no automatic retry")
        do {
            let dir = dir.appendingPathComponent("isolation")
            let journal = Journal(directory:dir)
            let lock = try journal.acquire()
            defer { close(lock) }
            let fake = Fake()
            let m = Monitor(journal:journal,isOpen:{true},client:{fake})
            let low = sample(2), high = sample(100,cards:[])
            fake.snapshots = [low,low,low,high]
            await m.check()
            m.requestStart(cliAuthorized:true)
            await m.check()
            precondition(m.history.count == 1 && !m.historyError && m.history.first?.outcome == .used)
            let main = ResetHistory(directory:dir,snapshot:low)!
            let record = try main.read().first!
            precondition(record.before == 2 && record.after == 100 && record.threshold == 5 && record.windows == [10080])
            let saved = try main.save(record)
            precondition(saved.count == 1)
            let restarted = Monitor(journal:journal,isOpen:{true},client:{fake})
            fake.snapshots = [sample(54,account:"other"),low,low,low]
            await restarted.check()
            restarted.openHistory()
            precondition(restarted.history.isEmpty)
            await restarted.check()
            precondition(restarted.history == [record])
            fake.result = "timeout"
            restarted.requestStart(cliAuthorized:true)
            await restarted.check()
            precondition(restarted.history.count == 2 && restarted.history.first?.outcome == .unconfirmed)
            let ctrl = Controller(restarted)
            let json = await ctrl.handle(Data(#"{"command":"history","limit":1}"#.utf8))
            let result = try JSONSerialization.jsonObject(with:json) as! [String:Any]
            precondition(result["totalEntries"] as? Int == 2 && result["usedCount"] as? Int == 1)
            precondition((result["entries"] as? [[String:Any]])?.count == 1)
            let raw = try String(contentsOf:main.file,encoding:.utf8)
            precondition(!raw.contains("soon") && !raw.contains("accountId") && !raw.contains("email"))
            fake.snapshots = [low]
            await restarted.acknowledge()
            fake.result = "nothingToReset"
            fake.snapshots = [low,low,low]
            await restarted.check()
            restarted.requestStart(cliAuthorized:true)
            await restarted.check()
            precondition(restarted.history.count == 2)
            try Data("unreadable".utf8).write(to:main.file)
            fake.snapshots = [low,low,low]
            await restarted.check()
            let before = fake.redeemed.count
            restarted.requestStart(cliAuthorized:true)
            await restarted.check()
            precondition(restarted.historyError && !restarted.running && before == fake.redeemed.count)
        }
        print("PASS — durable history, account isolation, deduplication, timeout, rejected requests, corrupt file, CLI")
    }
}
