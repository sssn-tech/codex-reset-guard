import SwiftUI

private struct PreviewReader: Client {
    let snapshot: Snapshot
    let fail: Bool
    func read() async throws -> Snapshot {
        if fail { throw GuardError(Message("读取失败","Read failed")) }
        return snapshot
    }
    func consume(id:String,key:UUID) async throws -> String { fatalError("Preview is read-only") }
}

// Screenshots always use demo profiles, never the signed-in user's email.
@main @MainActor struct Preview {
    static func main() async throws {
        let suite = "guard.preview." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let journal = Journal(directory:FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        defer { try? FileManager.default.removeItem(at:journal.directory) }
        let limit = Limit(usedPercent: 92, windowDurationMins: 10080, resetsAt: secondsNow()+2*86400)
        let bucket = Bucket(limitId: "codex", planType:"pro",rateLimitReachedType:nil,primary:limit,secondary:nil,spendControlReached:false)
        let credit = Credit(id: "sample",resetType:"codexRateLimits",status:"available",expiresAt:secondsNow()+86400)
        let user = Identity.Account(type: "chatgpt", email: "alex@example.com",planType: "pro",workspaceName: "Studio")
        let profile = Identity(account:user,userId:"example",workspaceRouting:nil)
        let snapshot = Snapshot(identity:profile, accountId:"demo-A142B8",rateLimitsByLimitId:nil,
                                  rateLimits:bucket, rateLimitResetCredits:Inventory(availableCount:1,credits:[credit]))
        for language in ["zh","en","active","active-en","retry","confirm","history","empty","manual","forever","zero","zero-en","multiple"] {
            let model = Monitor(journal:journal,client:{ PreviewReader(snapshot:snapshot,fail:language == "retry") })
            model.snapshot = snapshot
            if language.hasPrefix("zero") {
                model.snapshot?.rateLimitResetCredits = Inventory(availableCount:0,credits:[])
            } else if language == "multiple" {
                let other = Credit(id:"second",resetType:"codexRateLimits",status:"available",expiresAt:secondsNow()+172800)
                model.snapshot?.rateLimitResetCredits = Inventory(availableCount:2,credits:[credit,other])
            }
            model.loadHistory()
            model.updated = Date()
            model.stale = false
            if language.hasPrefix("active") || language == "retry" {
                model.automaticPolling = true
                model.pinned = true
                model.background = true
                model.requestStart(cliAuthorized:true)
                for _ in 0..<100 where model.nextPoll == nil { try await Task.sleep(for:.milliseconds(5)) }
                precondition(model.running && model.lastPoll != nil && model.nextPoll != nil)
            }
            if language == "forever" {
                model.duration = .forever
                model.requestStart()
                precondition(model.confirming)
            }
            if language == "manual" {
                await model.checkNow()
                precondition(model.manualResult?.success == true)
            }
            if language == "confirm" {
                model.stop()
                model.preset = nil
                model.custom = "12"
                model.requestStart()
                precondition(model.confirming)
            }
            if language == "history" {
                model.stop()
                model.preset = 5
                guard let snapshot = model.snapshot, let ledger = ResetHistory(directory:model.journal.directory,snapshot:snapshot) else { fatalError() }
                for (days,left,limit) in [(12,4,5),(8,2,3),(3,3,5)] {
                    _ = try ledger.save(ResetEntry(id:UUID(),timestamp:secondsNow()-days*86120,threshold:limit,before:left,windows:[10080],outcome:.used,after:100))
                }
                model.openHistory()
            }
            if language == "empty" {
                try FileManager.default.removeItem(at:model.journal.directory)
                model.openHistory()
            }
            defaults.set(language.hasSuffix("en") ? "en" : "zh",forKey:"language")
            let renderer = ImageRenderer(content: Panel(model:model).defaultAppStorage(defaults))
            renderer.scale = 2
            guard let result = renderer.cgImage else { fatalError() }
            model.stop()
            let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])!
            try png.write(to: URL(fileURLWithPath: "build/preview-\(language).png"))
        }
    }
}
