import Foundation

// Keep both translations until rendering so existing alerts and status messages
// also switch languages without a new quota check.
struct Message: Equatable, Sendable {
    let zh: String
    let en: String
    init(_ zh: String, _ en: String) { self.zh = zh; self.en = en }
}

enum Language: String {
    case zh, en

    func callAsFunction(_ zh: String, _ en: String) -> String { self == .zh ? zh : en }
    func callAsFunction(_ message: Message) -> String { self(message.zh, message.en) }
    var title: String { self("Codex 额度守护", "Codex Guard") }
    func date(_ seconds: Int?) -> String {
        guard let seconds else { return self("时间未知", "Unknown") }
        let f = DateFormatter()
        f.locale = Locale(identifier: self("zh_CN", "en_US_POSIX"))
        f.dateFormat = self("M 月 d 日  HH:mm", "MMM d, HH:mm")
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }
}
