import AppKit
import SwiftUI
import Combine

@main @MainActor
final class GuardApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    static func main() {
        let host = GuardApp()
        let headless = CommandLine.arguments.contains("--serve")
        do { try host.service.start(headless:headless) }
        catch {
            guard !headless else { exit(1) }
            // Finder may launch another copy when the existing host started without NSApp.
            let client = Process()
            client.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
            client.arguments = ["-c", """
                import socket, json, sys
                s = socket.socket(socket.AF_UNIX)
                s.settimeout(2)
                s.connect(sys.argv[1])
                s.sendall(b'{"command":"show"}\\n')
                sys.exit(0 if json.loads(s.makefile("rb").readline()).get("ok") else 1)
                """,host.service.journal.directory.appendingPathComponent("control.sock").path]
            client.standardError = FileHandle.nullDevice
            if (try? client.run()) != nil {
                client.waitUntilExit()
                if client.terminationStatus == 0 { exit(0) }
            }
            let alert = NSAlert()
            alert.messageText = host.lang("无法启动额度守护", "Cannot launch Codex Guard")
            alert.informativeText = (error as? GuardError).map { host.lang($0.message) } ?? host.lang("无法写入本地运行目录。", "Cannot write to the local folder.")
            alert.runModal()
            exit(1)
        }
        if UserDefaults.standard.bool(forKey:"notifyOnGuardEvents") { host.setupNotifications() }
        withExtendedLifetime(host) {
            if headless {
                // Finish the service run loop before entering NSApplication.run().
                // Nesting it inside a main-queue callback blocks all later CLI calls.
                var requested = false
                host.control.show = {
                    requested = true
                    CFRunLoopStop(CFRunLoopGetMain())
                }
                let keepAlive = Port()
                RunLoop.main.add(keepAlive,forMode:.default)
                while !requested { CFRunLoopRun() }
                RunLoop.main.remove(keepAlive,forMode:.default)
                host.control.show = {}
            }
            host.runDesktop()
        }
    }
    private let service = Service()
    private var model: Monitor { service.model }
    private var control: Controller { service.control }
    private var lang: Language { control.lang }
    private var window: NSWindow!
    private var item: NSStatusItem?
    private var subscriptions = Set<AnyCancellable>()
    private var notifications: DesktopNotifications?

    private func setupNotifications() {
        #if !GUARD_DEMO
        if notifications != nil { return }
        let notices = DesktopNotifications(model:model,language:{ [weak self] in self?.lang ?? .zh })
        notices.open = { [weak self] in self?.control.show() }
        service.deliver = { [weak notices] event, message in notices?.deliver(event,message) }
        notifications = notices
        #endif
    }

    private func runDesktop() {
        guard control.headless || window == nil else { return }
        control.headless = false
        let app = NSApplication.shared
        app.delegate = self
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await notifications?.sync() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        setupNotifications()
        let host = NSHostingController(rootView:PanelWindow(model:model))
        host.sizingOptions = [.minSize,.maxSize,.preferredContentSize]
        window = NSWindow(contentViewController:host)
        window.styleMask = [.titled,.closable,.miniaturizable,.fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = lang.title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        control.show = { [weak self] in self?.showWindow() }
        control.hide = { [weak self] in self?.hideWindow() }
        control.visible = { [weak self] in self?.window?.isVisible ?? false }
        model.$proposal.compactMap { $0 }.sink { [weak self] _ in
            guard let self, !self.window.isKeyWindow || !NSApp.isActive else { return }
            self.showWindow()
        }.store(in:&subscriptions)
        model.$pinned.removeDuplicates().sink { [weak self] pinned in
            UserDefaults.standard.set(pinned,forKey:"pinned")
            self?.window.level = pinned ? .floating : .normal
        }.store(in:&subscriptions)
        model.$background.removeDuplicates().sink { [weak self] enabled in
            UserDefaults.standard.set(enabled,forKey:"background")
            self?.statusItem(enabled)
        }.store(in:&subscriptions)
        model.$session.map { $0 != nil }.removeDuplicates().sink { [weak self] active in
            self?.updateIcon(active)
        }.store(in:&subscriptions)
        showWindow()

    }

    private func buildMainMenu() {
        let menu = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle:lang("退出额度守护","Quit Codex Guard"),action:#selector(quit),keyEquivalent:"q").target = self
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = app
        let file = NSMenu(title:lang("窗口","Window"))
        file.addItem(withTitle:lang("关闭","Close"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        file.addItem(withTitle:lang("最小化","Minimize"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = file
        let edit = NSMenu(title:lang("编辑","Edit"))
        for (title,action,key) in [(lang("剪切","Cut"),"cut:","x"),(lang("复制","Copy"),"copy:","c"),
                                   (lang("粘贴","Paste"),"paste:","v"),(lang("全选","Select All"),"selectAll:","a")] {
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = edit
        NSApp.mainMenu = menu
    }

    private func statusItem(_ enabled: Bool) {
        if enabled && item == nil {
            let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
            item = status
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.delegate = self
            menuNeedsUpdate(menu)
            status.menu = menu
            updateIcon(model.running)
        } else if !enabled, let item {
            if !window.isVisible { showWindow() }
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func updateIcon(_ active: Bool) {
        let name = active ? "checkmark.shield.fill" : "shield"
        item?.button?.image = NSImage(systemSymbolName:name,accessibilityDescription:lang.title)
        item?.button?.toolTip = lang.title + " · " + (active ? lang("守护中","Active") : lang("未开启","Off"))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ label: String, _ action: Selector? = nil, enabled: Bool = true) {
            let row = menu.addItem(withTitle:label,action:action,keyEquivalent:"")
            row.target = self
            row.isEnabled = enabled && action != nil
        }
        let state = model.pending ? lang("待核对","Review required") :
            model.confirming ? lang("等待确认","Awaiting confirmation") :
            model.running ? lang("守护中","Monitoring") : lang("未开启","Off")
        let tier = model.snapshot?.planLabel.map { " · " + $0 } ?? ""
        add(lang.title + tier + " · " + state)
        if let left = model.snapshot?.remaining {
            let count = model.availableResets.map(String.init) ?? "—"
            add(lang("剩余 \(left)% · 重置卡 \(count) 张","\(left)% left · \(count) resets") + (model.stale ? lang("（上次）"," (last seen)") : ""))
        }
        if model.running, let threshold = model.threshold {
            add(lang("低于 \(threshold)% · 已用 \(model.used)/\(model.maximum) 张","Below \(threshold)% · \(model.used)/\(model.maximum) used"))
        } else if model.cap > 0, let threshold = model.threshold {
            add(lang("低于 \(threshold)% · 最多 \(model.maximum) 张","Below \(threshold)% · Limit \(model.maximum)"))
        }
        if model.running, let term = model.term {
            add(lang("剩余时长 · ","Time left · ") + term.countdown(lang))
        }
        let delay = model.pollDelay
        add(model.failures > 0 ? lang("重试间隔 · \(delay) 秒","Retry every \(delay)s") :
            lang("轮询间隔 · \(delay) 秒","Check every \(delay)s"))
        menu.addItem(.separator())
        add(lang("打开面板","Show panel"),#selector(showWindow))
        add(lang("立即检查","Check now"),#selector(checkNow),enabled:!model.busy && !model.confirming)
        add(lang("重置历史","Reset history"),#selector(history),enabled:!model.confirming)
        add(model.pinned ? lang("取消置顶","Unpin window") : lang("窗口置顶","Pin window"),#selector(pin))
        if model.running || model.confirming || model.verifyingInventory {
            add(lang("停止守护","Stop monitoring"),#selector(stop),enabled:!model.committing)
        } else {
            let title = model.noCards ? lang("暂无可用重置卡","No resets available") :
                model.immediate ? lang("开始守护并立即用卡…","Start and use a reset…") :
                (model.uncommon || model.duration == .forever) ? lang("开始守护…","Start monitoring…") : lang("开始守护","Start monitoring")
            add(title,#selector(start),enabled:model.canStart)
        }
        menu.addItem(.separator())
        add(lang("退出额度守护","Quit Codex Guard"),#selector(quit))
    }

    @objc private func checkNow() {
        showWindow()
        model.showingHistory = false
        Task { await model.checkNow() }
    }
    @objc private func start() { showWindow(); Task { await model.startFromPanel() } }
    @objc private func history() { showWindow(); model.openHistory() }
    @objc private func pin() { model.pinned.toggle() }
    @objc private func stop() { model.stop() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func showWindow() {
        NSApp.setActivationPolicy(.regular)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    private func hideWindow() {
        guard model.background, item != nil, window.attachedSheet == nil else { return }
        window.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if model.confirming || model.verifyingInventory { model.stop() }
        if model.background { hideWindow(); return false }
        model.stop()
        NSApp.terminate(nil)
        return false
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
        service.socket.shutdown()
    }

}


// Keep the action reachable on smaller displays and when both quota windows appear.
private struct PanelWindow: View {
    let model: Monitor
    @State private var height: CGFloat = 730
    var body: some View {
        let available = max(320, (NSScreen.main?.visibleFrame.height ?? 900) - 48)
        ScrollView(.vertical) {
            Panel(model:model).fixedSize()
                .background(GeometryReader { layout in
                    Color.clear.onChange(of:layout.size.height,initial:true) { _,h in height = h }
                })
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width:400,height:min(available,height))
    }
}
