import AppKit
import UserNotifications

@MainActor
final class DesktopNotifications: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let preference = "notifyOnGuardEvents"
    private let model: Monitor
    private let lang: () -> Language
    var open: () -> Void = {}

    init(model:Monitor, language:@escaping () -> Language) {
        self.model = model
        self.lang = language
        super.init()
        center.delegate = self
        model.toggleNotifications = { [weak self] in self?.toggle() }
        Task { await sync() }
    }
    private var enabled: Bool { UserDefaults.standard.bool(forKey:preference) }
    func sync() async {
        let allowed = await center.notificationSettings().authorizationStatus
        model.notificationState = !enabled ? "off" : allowed == .authorized ? "on" : "blocked"
    }
    private func toggle() {
        if model.notificationState == "requesting" { return }
        if enabled {
            UserDefaults.standard.set(false,forKey:preference)
            model.notificationState = "off"
            model.notificationMessage = nil
            return
        }
        model.notificationState = "requesting"
        Task {
            do {
                let granted = try await center.requestAuthorization(options:[.alert])
                UserDefaults.standard.set(granted,forKey:preference)
                model.notificationState = granted ? "on" : "off"
                model.notificationMessage = granted ? nil :
                    Message("请在系统设置的「通知」中允许额度守护。","Allow Codex Guard in System Settings → Notifications.")
            } catch {
                model.notificationState = "off"
                model.notificationMessage = Message("无法请求通知权限，请检查系统设置。","Cannot request notifications. Check System Settings.")
            }
        }
    }

    func deliver(_ event: GuardEvent, _ message: Message) {
        guard enabled else { return }
        let text = UNMutableNotificationContent()
        let l = lang()
        switch event {
        case .used: text.title = l("额度重置成功","Reset redeemed")
        case .review: text.title = l("请核对重置卡记录","Check reset history")
        case .interrupted: text.title = l("额度守护已中断","Monitoring interrupted")
        case .finished:
            guard model.remainingSeconds == 0 else { return } // no second notification after hitting the cap
            text.title = l("守护时间已到","Monitoring expired")
        case .started, .stopped: return
        }
        text.body = l(message)
        let notice = UNNotificationRequest(identifier:UUID().uuidString,content:text,trigger:nil)
        Task {
            do { try await center.add(notice) }
            catch { model.notificationMessage = Message("系统通知发送失败。","Could not send notification.") }
        }
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,
        willPresent notification:UNNotification) async -> UNNotificationPresentationOptions { [.banner,.list] }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,
        didReceive response:UNNotificationResponse) async { await MainActor.run { open() } }
}
