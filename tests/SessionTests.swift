import Foundation

@MainActor
func sessionTests(_ root: URL) async throws {
    let journal = Journal(directory:root.appendingPathComponent("sessions"))
    let fd = try journal.acquire()
    defer { close(fd) }
    let low = sample(2,cards:["old"])
    let empty = sample(2,cards:[])
    let refill = sample(100,cards:[])
    let fresh = sample(2,cards:["new","later"])
    let now = Date()
    let clock = ContinuousClock.now
    let t = GuardTerm(.standard,start:now,clock:clock)
    precondition(t.remaining(at:now,clock:clock) == 28800)
    precondition(t.remaining(at:now,clock:clock.advanced(by:.seconds(28801))) == 0)
    precondition(t.remaining(at:now.addingTimeInterval(28801),clock:clock) == 0)
    precondition(GuardDuration("2d")?.seconds == 172800 && GuardDuration("45m")?.seconds == 2700)
    for bad in ["", "0h","01h","-1m","1.5d","1s","9876543h","1h ","FOREVER"] {
        precondition(GuardDuration(bad) == nil)
    }
    func monitor(_ fake:Fake) -> Monitor { Monitor(journal:journal,isOpen:{true},client:{fake}) }
    do {
        let count = secondsNow()
        var partial = sample(8, cards:["x","x","expired","y"])
        precondition(partial.usableResetCount(count) == 2)
        let details = partial.rateLimitResetCredits!.credits
        partial.rateLimitResetCredits = Inventory(availableCount:1,credits:details)
        precondition(partial.usableResetCount(count) == 1)
        precondition(Session(partial,threshold:5,maximum:2,now:count) == nil)
        partial.rateLimitResetCredits = Inventory(availableCount:0,credits:details)
        precondition(partial.usableResetCount(count) == 0)
        precondition(Session(partial,threshold:5,maximum:1,now:count) == nil)
        partial.rateLimitResetCredits = Inventory(availableCount:2,credits:nil)
        precondition(partial.usableResetCount(count) == nil)
        precondition(Session(partial,threshold:5,maximum:1,now:count) == nil)
        partial.rateLimitResetCredits = nil
        precondition(Session(partial,threshold:5,maximum:1,now:count) == nil)
    }
    print("PASS — startup cap uses the lower of reported and verified unique unexpired credits")
    do {
        let f = Fake(), m = monitor(f)
        let two = sample(8), one = sample(8,cards:["only"])
        f.snapshots = [empty,two,one,two,empty,one,one]
        await m.check()
        precondition(m.maximum == 0 && !m.canStart && !m.immediate)
        await m.startFromPanel()
        precondition(!m.running && !m.confirming && f.snapshots.count == 6)
        await m.checkNow()
        precondition(m.cap == 2 && m.maximum == 1 && m.canStart)
        m.maximum = 2
        await m.startFromPanel()  // Only one card now. Never silently approve a smaller session.
        precondition(m.cap == 1 && m.maximum == 1 && !m.running && m.latestEvent == nil)
        await m.checkNow()
        precondition(m.cap == 2 && m.maximum == 1)
        await m.startFromPanel()
        precondition(m.maximum == 0 && !m.canStart && !m.running && !m.confirming)
        await m.checkNow()
        precondition(m.maximum == 1 && !m.running)
        await m.startFromPanel()
        precondition(m.running && m.maximum == 1 && f.redeemed.isEmpty)
        m.stop()
        await m.checkNow() // Missing data on the next read must not leave a usable cached limit.
        precondition(m.stale && !m.canStart && m.cap == 0 && m.maximum == 0)
    }
    do {
        let f = Fake(), m = monitor(f)
        f.snapshots = [low,low,empty]
        await m.check()
        await m.startFromPanel()
        precondition(m.confirming && m.immediate)
        await m.startFromPanel(accepting:m.proposal!.id)
        precondition(!m.confirming && !m.running && m.maximum == 0 && m.latestEvent == nil)
        precondition(f.redeemed.isEmpty && !journal.pending)
    }
    print("PASS — no card at launch or confirmation, decreasing inventory, recovery and stale cache")
    do {
        let f = Fake(), m = monitor(f)
        f.snapshots = [sample(8),sample(8,account:"another")]
        await m.check()
        await m.startFromPanel()
        precondition(!m.running && m.note?.en == Monitor.changedMessage.en)
        f.snapshots = [sample(8,account:"another")]
        f.onRead = { await MainActor.run { m.stop() } }
        await m.startFromPanel()
        precondition(!m.running && m.latestEvent == nil && f.redeemed.isEmpty)
        f.onRead = nil
    }
    print("PASS — account change or cancellation during inventory check blocks activation")
    do {
        let f = Fake(), m = monitor(f)
        var events = [GuardEvent]()
        m.notify = { event,_ in events.append(event) }
        let two = sample(2,cards:["old","later"])
        f.snapshots = [two,two,two,low,low,refill,empty,low,low,fresh,fresh,refill,low]
        await m.check()
        m.duration = .forever
        m.maximum = 2
        await m.startFromPanel()
        precondition(m.confirming && !m.running)
        await m.startFromPanel(accepting:m.proposal!.id)
        precondition(m.running && m.remainingSeconds == nil)
        m.now = { now.addingTimeInterval(10000000) }
        await m.check()
        precondition(m.used == 1 && m.waitingForCards && m.running)
        let ctrl = Controller(m)
        for key in [#""maximum":3"#,#""duration":"8h""#] {
            let data = await ctrl.handle(Data(("{\"command\":\"configure\","+key+"}").utf8))
            let reply = try JSONSerialization.jsonObject(with:data) as! [String:Any]
            precondition(reply["error"] as? String == "already_running" && reply["remainingBudget"] as? Int == 1)
        }
        for _ in 0..<3 { await m.check() } // No cards, then a stale listing of a used card.
        precondition(f.redeemed == ["old"] && m.running)
        await m.check()
        precondition(!m.running && f.redeemed == ["old","new"] && m.used == 2)
        await m.check()
        precondition(f.redeemed.count == 2 && events == [.started,.used,.used,.finished])
    }
    do {
        let f = Fake(), m = monitor(f)
        f.snapshots = [empty,low,low,fresh,fresh,fresh,refill]
        await m.check()
        m.requestStart()
        precondition(!m.running && !m.waitingForCards && !m.confirming && !m.canStart && m.maximum == 0)
        await m.checkNow()
        precondition(m.canStart && m.maximum == 1 && !m.running)
        m.requestStart(cliAuthorized:true)
        await m.check() // old card disappeared during recheck, do not substitute another
        precondition(m.running && f.redeemed.isEmpty)
        await m.check()
        precondition(!m.running && f.redeemed == ["new"])
    }
    print("PASS — new grants after zero inventory, stale cards, replaced cards, permanent session and immutable cap")
    do {
        let f = Fake(), m = monitor(f)
        m.duration = GuardDuration("1m")
        var date = now
        m.now = { date }
        f.snapshots = [low,low,low]
        await m.check()
        m.requestStart(cliAuthorized:true)
        var reads = 0
        f.onRead = { reads += 1; if reads == 2 { date = now.addingTimeInterval(60) } }
        await m.check()
        precondition(reads == 2 && f.redeemed.isEmpty && !m.running && !journal.pending)
        precondition(m.latestEvent == .finished && m.remainingSeconds == 0)
    }
    print("PASS — custom and default duration, sleep, expiry during final read, zero dispatches")
    var first = low, second = low
    first.identity = Identity(account:nil,userId:"first",workspaceRouting:nil)
    second.identity = Identity(account:nil,userId:"second",workspaceRouting:nil)
    do {
        let f = Fake(), m = monitor(f)
        f.snapshots = [first,second]
        await m.check()
        m.requestStart(cliAuthorized:true)
        await m.checkNow()
        precondition(m.snapshot?.identity?.userKey == "second" && !m.running && f.redeemed.isEmpty)
        precondition(m.latestEvent == .interrupted && m.manualResult?.success == true)
    }
    do {
        let f = Fake(), m = monitor(f)
        f.snapshots = [first,first,first,second,first,second,first,first]
        f.result = "timeout"
        await m.check()
        m.requestStart(cliAuthorized:true)
        await m.check()
        precondition(m.pending && m.latestEvent == .review)
        let entry = try journal.readPending()
        let restarted = monitor(f)
        await restarted.check()
        await restarted.acknowledge()
        precondition(restarted.pending && !restarted.pendingForAccount && journal.pending)
        await restarted.check()
        precondition(restarted.pendingForAccount)
        await restarted.acknowledge() // login changed during the final unlock read
        precondition(restarted.pending && !restarted.pendingForAccount && journal.pending)
        try Data(entry.id.uuidString.utf8).write(to:journal.marker)
        let legacy = try journal.readPending()
        precondition(entry.scope == legacy.scope)
        await restarted.check()
        await restarted.acknowledge()
        precondition(!restarted.pending && !journal.pending && f.redeemed.count == 1)
        try Data(UUID().uuidString.utf8).write(to:journal.marker)
        precondition((try? journal.readPending()) == nil && journal.pending)
        try FileManager.default.removeItem(at:journal.marker)
    }
    print("PASS — user switch on manual refresh, original-account lock, legacy migration, recheck and unknown marker")
    do {
        let f = Fake(), m = monitor(f)
        f.snapshots = Array(repeating:sample(100),count:3)
        await m.check()
        let ledger = ResetHistory(directory:journal.directory,snapshot:refill)!
        let damaged = Data("broken".utf8)
        try damaged.write(to:ledger.file)
        let data = await Controller(m).handle(Data(#"{"command":"start","threshold":5,"maximum":1,"allowReset":true}"#.utf8))
        let reply = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        precondition(reply["error"] as? String == "history_unavailable" && !m.canStart && !m.running)
        let saved = try Data(contentsOf:ledger.file)
        precondition(damaged == saved)
        try Data("[]".utf8).write(to:ledger.file)
        await m.checkNow()
        precondition(m.canStart && !m.historyError)
    }
    print("PASS — history preflight before start, no truncation, recovery after repair")
}
