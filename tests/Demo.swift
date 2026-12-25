import Foundation
// Compiled only for the isolated UI and CLI tests. Never contacts Codex.
struct DemoClient: Client {
    func read() async throws -> Snapshot {
        let limit = Limit(usedPercent:92,windowDurationMins:10080,resetsAt:secondsNow()+86400)
        let bucket = Bucket(limitId:"codex",planType:"pro",rateLimitReachedType:nil,primary:limit,secondary:nil,spendControlReached:false)
        let card = Credit(id:"simulated",resetType:"codexRateLimits",status:"available",expiresAt:secondsNow()+3000)
        let identity = Identity(account:.init(type:"chatgpt",email:"demo@example.com",planType:"pro",workspaceName:nil),
                                userId:"tester",workspaceRouting:nil)
        let empty = ProcessInfo.processInfo.environment["GUARD_TEST_DIR"].map {
            FileManager.default.fileExists(atPath:$0 + "/empty-inventory")
        } ?? false
        return Snapshot(identity:identity,accountId:"test-123456",rateLimitsByLimitId:nil,rateLimits:bucket,
                        rateLimitResetCredits:Inventory(availableCount:empty ? 0 : 1,credits:empty ? [] : [card]))
    }
    func consume(id:String,key:UUID) async throws -> String { "nothingToReset" }
}
