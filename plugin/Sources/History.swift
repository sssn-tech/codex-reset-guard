import Foundation
import CryptoKit

struct ResetEntry: Codable, Identifiable, Equatable {
    enum Outcome: String, Codable { case used, unconfirmed }
    let id: UUID
    let timestamp, threshold, before: Int
    let windows: [Int]
    var outcome: Outcome
    var after: Int?
}

// Scope follows the same account and user pair as Session. Do not persist
// email, raw account identifiers, tokens or the opaque reset credit ID.
struct ResetHistory {
    let file: URL
    var scope:String { file.deletingPathExtension().lastPathComponent }

    init?(directory: URL, snapshot: Snapshot) {
        guard let account = snapshot.accountId, !account.isEmpty,
              snapshot.identity?.workspaceRouting?.chatgptAccountId.map({$0 == account}) ?? true
        else { return nil }
        let key = "\(account.utf8.count):\(account):\(snapshot.identity?.userKey ?? "")"
        let digest = SHA256.hash(data:Data(key.utf8)).map { String(format:"%02x",$0) }.joined()
        file = directory.appendingPathComponent("history").appendingPathComponent(digest + ".json")
    }

    // Exercise the same directory used by atomic replacements without touching
    // the existing ledger. No preflight ever truncates an unreadable history.
    func preflight() throws -> [ResetEntry] {
        let entries = try read()
        let dir = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if FileManager.default.fileExists(atPath:file.path) && !FileManager.default.isWritableFile(atPath:file.path) {
            throw CocoaError(.fileWriteNoPermission)
        }
        let probe = dir.appendingPathComponent(".probe-" + UUID().uuidString)
        try Data([0]).write(to:probe,options:.withoutOverwriting)
        try FileManager.default.removeItem(at:probe)
        return entries
    }

    func read() throws -> [ResetEntry] {
        guard FileManager.default.fileExists(atPath:file.path) else { return [] }
        return try JSONDecoder().decode([ResetEntry].self, from:Data(contentsOf:file))
    }

    // Replace the initial unconfirmed record in place, including after a
    // successful post-redemption read. Retries cannot add a second row.
    func save(_ entry: ResetEntry, remove: Bool = false) throws -> [ResetEntry] {
        var entries = try read()
        if let index = entries.firstIndex(where:{ $0.id == entry.id }) {
            if remove { entries.remove(at:index) } else { entries[index] = entry }
        } else if !remove { entries.insert(entry,at:0) }
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),
            withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(entries).write(to:file, options:.atomic)
        return entries
    }
}
