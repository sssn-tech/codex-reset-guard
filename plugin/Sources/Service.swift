import Foundation
import Combine

// This target can be built without linking the panel. The macOS bundle also
// embeds this service, so a terminal can attach without opening a window.
@MainActor
final class Service {
    let journal: Journal
    let model: Monitor
    let control: Controller
    let socket: LocalSocket
    private var lock: Int32 = -1
    private var subscriptions = Set<AnyCancellable>()
    var deliver: ((GuardEvent,Message) -> Void)?

    init() {
        #if GUARD_DEMO
        journal = Journal(directory:URL(fileURLWithPath:ProcessInfo.processInfo.environment["GUARD_TEST_DIR"]!))
        model = Monitor(journal:journal, isOpen:{true}, client:{ DemoClient() })
        // Test runs must neither read nor overwrite the user's real interval and preferences.
        let defaults = UserDefaults(suiteName:"guard.demo." + UUID().uuidString)!
        #else
        let defaults = UserDefaults.standard
        journal = Journal.local
        model = Monitor(journal:journal)
        #endif
        control = Controller(model,defaults:defaults)
        socket = LocalSocket(directory:journal.directory)
    }

    func start(headless:Bool) throws {
        lock = try journal.acquire()
        control.headless = headless
        control.visible = { false }
        control.shutdown = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
                guard let self, self.control.headless, !self.model.running,
                      !self.model.busy, !self.model.confirming else { return }
                self.socket.shutdown()
                exit(0)
            }
        }
        try socket.start(control)
        model.automaticPolling = true
        let defaults = control.defaults
        model.interval = PollingInterval(defaults.integer(forKey:"intervalSeconds"))
        #if !GUARD_DEMO
        model.$appliedSeconds.removeDuplicates().sink { seconds in
            defaults.set(seconds,forKey:"intervalSeconds")
        }.store(in:&subscriptions)
        #endif
        model.background = defaults.bool(forKey:"background")
        model.pinned = defaults.bool(forKey:"pinned")
        model.notify = { [weak self] event, message in
            guard let self else { return }
            self.receipt(event)
            self.deliver?(event,message)
        }
        Task { await model.check(readOnly:true) }
    }

    // No raw account, card or conversation identifiers in local receipts.
    private func receipt(_ event:GuardEvent) {
        var record:[String:Any] = ["time":secondsNow(),"event":event.rawValue,"used":model.used,
                                   "maximum":model.maximum,"threshold":model.threshold ?? 0]
        record["duration"] = model.term?.duration.raw
        record["end"] = model.term?.end.map { Int($0.timeIntervalSince1970) }
        let file = journal.directory.appendingPathComponent("events.jsonl")
        do {
            var data = try JSONSerialization.data(withJSONObject:record)
            data.append(10)
            if !FileManager.default.fileExists(atPath:file.path) {
                try data.write(to:file,options:.withoutOverwriting)
            } else {
                let handle = try FileHandle(forWritingTo:file)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf:data)
            }
        } catch { NSLog("Guard event log unavailable") }
    }

    func runWithoutWindow() {
        let keepAlive = Port()
        RunLoop.main.add(keepAlive,forMode:.default)
        RunLoop.main.run()
    }
}

#if CLI_ONLY
@main @MainActor struct HeadlessCommand {
    static func main() throws {
        let service = Service()
        service.control.uiAvailable = false
        try service.start(headless:true)
        withExtendedLifetime(service) { service.runWithoutWindow() }
    }
}
#endif
