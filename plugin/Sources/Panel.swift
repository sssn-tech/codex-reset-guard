import SwiftUI

private let ink = Color(red: 0.075, green: 0.125, blue: 0.19)
private let teal = Color(red: 0.0, green: 0.45, blue: 0.37)
private let muted = Color(red: 0.34, green: 0.39, blue: 0.46)
private let paper = Color(red: 0.946, green: 0.957, blue: 0.969)
private let amber = Color(red: 0.68, green: 0.31, blue: 0.025)

private struct GuardActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.82 : 1)
    }
}

private struct MenuBarSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Capsule().fill(configuration.isOn ? teal : muted.opacity(0.36))
                    .frame(width:36,height:21)
                    .overlay(alignment:configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).padding(2).shadow(color:.black.opacity(0.14),radius:1,y:1)
                    }
                    .animation(.easeInOut(duration:0.15),value:configuration.isOn)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityRepresentation { Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

struct Panel: View {
    @ObservedObject var model: Monitor
    @AppStorage("language") private var lang: Language = .zh
    @AppStorage("hideAccount") private var masked = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var confirming: Bool { model.confirming }
    @State private var reconciling = false
    private enum Field: Hashable { case quota, interval, duration }
    @FocusState private var editing: Field?
    @State private var customSpan = false
    @State private var amount = ""
    @State private var unit: GuardDuration.Unit = .hours
    private var active: Bool { model.running }
    private var data: Snapshot? { model.snapshot }
    private var profile: Identity.Account? { data?.identity?.account }
    private var threshold: Int { model.threshold ?? 0 }
    private var spendNow: Bool {
        !model.historyError && !model.stale && !model.pending && !active && model.immediate && data?.issue(secondsNow()) == nil
    }
    private var accountName: String {
        if masked { return lang("账号已隐藏", "Account hidden") }
        if let email = profile?.email, !email.isEmpty { return email }
        if let id = data?.accountId { return lang("账号", "Account") + " ···" + id.suffix(8) }
        return model.busy ? lang("正在读取账号…", "Reading account…") : lang("账号不可用", "Account unavailable")
    }
    private var resetCount: String {
        guard let count = model.availableResets else { return lang("重置卡  —", "Resets  —") }
        return lang("重置卡  \(count) 张", count == 1 ? "1 reset" : "\(count) resets")
    }

    var body: some View {
        VStack(spacing: 9) {
            header
            usage
            account
            VStack(spacing: 0) {
                settings
                Divider().padding(.horizontal, 15)
                Toggle(isOn: $model.background) {
                    HStack(alignment:.top,spacing:8) {
                        Image(systemName:"menubar.rectangle").foregroundStyle(muted).padding(.top,2)
                        VStack(alignment:.leading,spacing:3) {
                            Text(lang("关闭窗口后在菜单栏持续运行", "Keep running in the menu bar"))
                            Text(model.background ?
                                lang("关窗不影响已开启的守护，可从菜单栏重新打开。","Active monitoring continues in the menu bar.") :
                                lang("关闭窗口即停止守护。","Closing the window stops monitoring."))
                                .font(.system(size:11)).foregroundStyle(muted)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer(minLength:0)
                    }
                }.toggleStyle(MenuBarSwitch())
                    .padding(.horizontal, 15).padding(.vertical, 11).disabled(confirming)
            }.background(.white, in: RoundedRectangle(cornerRadius: 15))
            if spendNow {
                HStack(alignment:.top, spacing:9) {
                    Image(systemName:"exclamationmark.triangle.fill").font(.system(size:15))
                    VStack(alignment:.leading,spacing:3) {
                        Text(lang("确认开启将立即使用 1 张重置卡","Confirming will use 1 reset immediately"))
                            .font(.system(size:13, weight:.semibold))
                        let left = data?.remaining ?? 0
                        Text(lang("当前剩余 \(left)%，已低于 \(threshold)%。兑换无法撤销。",
                                  "Only \(left)% remains, below \(threshold)%. This cannot be undone."))
                            .font(.system(size:12))
                    }
                    Spacer(minLength:0)
                }.fixedSize(horizontal:false,vertical:true)
                    .padding(11).foregroundStyle(Color(red:0.64,green:0.16,blue:0.04))
                    .background(Color(red:1,green:0.93,blue:0.86),in:RoundedRectangle(cornerRadius:11))
                    .overlay(RoundedRectangle(cornerRadius:11).stroke(Color.orange.opacity(0.5)))
            } else {
                HStack(spacing: 7) {
                    Image(systemName: warning ? "exclamationmark.circle" : "info.circle")
                    Text(hint).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                    Spacer(minLength: 0)
                }.font(.system(size: 12)).foregroundStyle(warning ? amber : muted)
            }
            action
            if let message = model.notificationMessage {
                Text(lang(message)).foregroundStyle(amber).font(.system(size:11))
            } else if model.notificationState == "blocked" {
                Text(lang("请在系统设置中允许通知。","Allow notifications in System Settings.")).foregroundStyle(amber).font(.system(size:11))
            }
            footer
        }
        .padding(15).frame(width: 400)
        .background(active ? Color(red:0.89,green:0.965,blue:0.935) : paper)
        .animation(reduceMotion ? nil : .smooth(duration:0.46),value:active)
        .disabled(modal || model.showingHistory)
        .accessibilityHidden(modal || model.showingHistory)
        .overlay {
            if model.showingHistory {
                historyPage.transition(reduceMotion ? .opacity : .move(edge:.trailing))
            }
        }
        .clipped()
        .background((active && !model.showingHistory ? Color(red:0.89,green:0.965,blue:0.935) : paper).ignoresSafeArea())
        .animation(reduceMotion ? nil : .smooth(duration:0.3),value:model.showingHistory)
        .overlay { overlay }
        .foregroundStyle(ink).font(.system(size:13))
        .environment(\.colorScheme,.light)
        .animation(reduceMotion ? nil : .easeOut(duration:0.2),value:modal)
        .onChange(of:modal) { _, shown in if shown { editing = nil } }
    }

    private var modal: Bool { confirming || reconciling }

    @ViewBuilder private var overlay: some View {
        if let request = model.proposal {
            let t = request.rule.threshold
            let max = request.rule.maximum
            let left = data?.remaining ?? 0
            let title = request.immediate ? lang("立即使用 1 张重置卡？","Use one reset now?") :
                request.duration == .forever ? lang("开启永久守护？","Monitor indefinitely?") :
                lang("确认使用 \(t)% 阈值？","Use a \(t)% threshold?")
            let warning = request.uncommon ?
                lang("\(t)% 高于常用的 10%，可能提前消耗重置卡。","\(t)% is above the usual 10% and may use a reset early.") : ""
            let detail = request.immediate ?
                lang("剩余额度已低于阈值。确认后会复查账号和额度，条件仍满足就立即用卡。兑换无法撤销。",
                     "You are already below the threshold. We’ll recheck the account and usage, then use one reset immediately if still eligible. This can’t be undone.") :
                lang("当任一主额度低于 \(t)% 时自动用卡。共享额度的活动也可能触发。","Use a reset when any main allowance falls below \(t)%. Shared usage can also trigger a reset.")
            let button = request.immediate ? lang("立即使用 1 张重置卡","Use 1 reset now") : lang("确认开启守护","Start monitoring")
            let span = request.duration == .forever ? lang("无到期时间","No time limit") : request.duration.label(lang)
            let terms = lang("\(span) · 新卡也计入本次 \(max) 张上限。","\(span) · New resets count toward the same limit of \(max).")
            dialog(title:title, warning:warning, detail:detail + "\n" + terms, button:button, summary:[
                (lang("当前剩余","Remaining"),"\(left)%"),
                (lang("触发阈值","Threshold"),"< \(t)%"),
                (lang("本次上限","Limit"),lang("\(max) 张","\(max)"))
            ]) { accept in
                if accept { Task { await model.startFromPanel(accepting:request.id) } }
                else { model.cancelProposal(request.id) }
            }
        } else if reconciling {
            dialog(title:lang("核对用卡历史","Review reset history"),warning:"",
                   detail:lang("上次兑换结果未确认。请先到 Codex 用量历史中核对。解锁不会重试或自动开启守护。",
                               "Check the last reset in Codex usage history. Unlocking won’t retry or start monitoring."),
                   button:lang("已核对，解除锁定","Reviewed, unlock"),summary:[]) { accept in
                reconciling = false
                if accept { Task { await model.acknowledge() } }
            }
        }
    }

    private func dialog(title:String, warning:String, detail:String, button:String,
                        summary:[(String,String)], respond:@escaping (Bool)->Void) -> some View {
        ZStack {
            ink.opacity(0.48).ignoresSafeArea()
                .onTapGesture { respond(false) }
            VStack(spacing:16) {
                HStack(spacing:10) {
                    Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(amber)
                        .font(.system(size:17)).frame(width:36,height:36)
                        .background(Color.orange.opacity(0.14),in:Circle())
                    Text(title).font(.system(size:17,weight:.semibold))
                    Spacer(minLength:0)
                }
                Text(accountName).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(muted).font(.system(size:12))
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.top,-6)
                if !summary.isEmpty {
                    HStack(spacing:0) {
                        ForEach(summary.indices,id:\.self) { i in
                            if i != 0 { Divider().frame(height:26) }
                            VStack(spacing:4) {
                                Text(summary[i].0).foregroundStyle(muted).font(.system(size:11))
                                Text(summary[i].1).font(.system(size:16,weight:.semibold,design:.rounded))
                            }.frame(maxWidth:.infinity)
                        }
                    }.padding(.vertical,12).background(paper,in:RoundedRectangle(cornerRadius:12))
                }
                VStack(alignment:.leading,spacing:8) {
                    if !warning.isEmpty { Text(warning).fontWeight(.semibold).foregroundStyle(amber) }
                    Text(detail).foregroundStyle(ink.opacity(0.84))
                }.lineSpacing(3).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                HStack(spacing:10) {
                    Button { respond(false) } label: {
                        Text(lang("取消","Cancel")).frame(width:86,height:39).background(paper,in:RoundedRectangle(cornerRadius:10))
                    }.keyboardShortcut(.cancelAction)
                    Button { respond(true) } label: {
                        Text(button).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:39)
                            .background(amber,in:RoundedRectangle(cornerRadius:10))
                    }
                }.buttonStyle(.plain).font(.system(size:13,weight:.semibold))
            }.padding(19).frame(width:332).background(.white,in:RoundedRectangle(cornerRadius:20))
                .compositingGroup().shadow(color:ink.opacity(0.23),radius:22,y:8)
                .accessibilityElement(children:.contain).accessibilityAddTraits(.isModal)
        }.transition(reduceMotion ? .opacity : .opacity.combined(with:.scale(scale:0.98)))
    }

    private var historyPage: some View {
        let entries = model.history
        let count = entries.filter { $0.outcome == .used }.count
        let unavailable = model.historyError || data == nil
        return VStack(spacing:16) {
            HStack(spacing:10) {
                Button { model.showingHistory = false } label: {
                    Image(systemName:"chevron.left").font(.system(size:14,weight:.semibold))
                        .frame(width:32,height:32).background(.white,in:Circle())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .accessibilityLabel(lang("返回主页","Back to overview"))
                Text(lang("重置历史","Reset history")).font(.system(size:18,weight:.semibold))
                Spacer()
                if active {
                    Label(lang("守护中","Active"),systemImage:"checkmark.shield.fill")
                        .font(.system(size:12,weight:.medium)).foregroundStyle(teal)
                }
            }
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(accountName).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(lang("仅本机","On this Mac")).font(.system(size:11,weight:.medium))
                        .padding(.horizontal,8).padding(.vertical,4).background(.white.opacity(0.12),in:Capsule())
                }.foregroundStyle(.white.opacity(0.84))
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    Text(unavailable ? "—" : String(count)).font(.system(size:34,weight:.semibold,design:.rounded))
                    Text(lang("张重置卡已使用", count == 1 ? "reset used" : "resets used")).fontWeight(.medium)
                    Spacer()
                    if !unavailable && count < entries.count {
                        Text(lang("\(entries.count-count) 条未确认","\(entries.count-count) unconfirmed"))
                            .foregroundStyle(Color.orange).font(.system(size:12))
                    }
                }.foregroundStyle(.white)
            }.padding(16).background(ink,in:RoundedRectangle(cornerRadius:16))

            if unavailable || entries.isEmpty {
                VStack(spacing:9) {
                    Spacer()
                    Image(systemName:unavailable ? "exclamationmark.circle" : "clock.arrow.circlepath")
                        .font(.system(size:30,weight:.regular)).foregroundStyle(muted)
                    Text(unavailable ? lang("暂时无法读取历史","History unavailable") :
                            lang("暂无本机重置记录","No resets recorded on this Mac"))
                        .font(.system(size:15,weight:.semibold))
                    Text(unavailable ? lang("请返回主页刷新账号和额度。","Refresh your account on the main page.") :
                            lang("守护程序使用重置卡后，会在这里显示。","Resets made by this app will appear here."))
                        .font(.system(size:12)).foregroundStyle(muted).multilineTextAlignment(.center)
                    Spacer()
                }.frame(maxWidth:.infinity)
            } else if entries.count <= 3 {
                VStack(spacing:9) {
                    ForEach(entries) { entry in historyRow(entry) }
                }
                Spacer(minLength:0)
            } else {
                ScrollView {
                    LazyVStack(spacing:9) {
                        ForEach(entries) { entry in historyRow(entry) }
                    }
                }
            }
            Divider()
            VStack(alignment:.leading,spacing:5) {
                Label(lang("关于历史记录","About this history"),systemImage:"info.circle")
                    .font(.system(size:12,weight:.medium))
                Text(lang("仅记录从 v0.5 起本机守护的用卡情况。查看账号近 30 天的记录，请到 Codex 桌面端「设置 → 用量与账单 → 用量限制重置 → 历史记录」。",
                          "Only resets handled on this Mac since v0.5 are recorded. For the last 30 days, open Codex desktop → Settings → Usage & billing → Usage limit resets → History."))
                    .font(.system(size:11.5)).lineSpacing(3).foregroundStyle(muted)
                    .fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.padding(17).frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(paper).contentShape(Rectangle())
    }

    private func historyRow(_ entry: ResetEntry) -> some View {
        let confirmed = entry.outcome == .used
        let accent = confirmed ? teal : amber
        let window = entry.windows.map { $0 == 300 ? lang("5 小时","5h") : lang("每周","Weekly") }
            .joined(separator:" + ")
        let date = Date(timeIntervalSince1970:TimeInterval(entry.timestamp))
        let label = date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute()
            .locale(Locale(identifier:lang("zh_CN","en_US"))))
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(label).font(.system(size:12,weight:.medium)).foregroundStyle(muted)
                Spacer()
                Text(confirmed ? lang("已使用 1 张","1 reset used") : lang("结果未确认","Unconfirmed"))
                    .foregroundStyle(accent).font(.system(size:11,weight:.semibold))
                    .padding(.horizontal,8).padding(.vertical,4).background(accent.opacity(0.09),in:Capsule())
            }
            HStack(spacing:8) {
                Text("\(entry.before)%").fontWeight(.semibold)
                Image(systemName:"arrow.right").foregroundStyle(muted).font(.system(size:12))
                Text(entry.after.map { "\($0)%" } ?? lang("未读取","Unknown"))
                    .fontWeight(.semibold).foregroundStyle(entry.after == nil ? muted : teal)
                Spacer(minLength:4)
                Text(window + lang(" · 低于 \(entry.threshold)%"," · Below \(entry.threshold)%"))
                    .font(.system(size:12)).foregroundStyle(muted)
            }.font(.system(size:17,design:.rounded)).monospacedDigit()
        }.padding(14).background(.white,in:RoundedRectangle(cornerRadius:13))
    }


    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "shield").font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white).frame(width: 32, height: 32)
                .background(active ? teal : ink, in: RoundedRectangle(cornerRadius: 10))
            Text(lang.title).font(.system(size: 17, weight: .semibold))
            Spacer(minLength: 2)
            let on = model.notificationState == "on"
            let blocked = model.notificationState == "blocked"
            let tip = on ? lang("关闭系统通知","Turn off notifications") :
                lang("开启系统通知 · 用卡、到期、中断或待核对","Notify on reset, expiry, interruption or review")
            Button { model.toggleNotifications?() } label: {
                Image(systemName:blocked ? "bell.badge" : on ? "bell.fill" : "bell")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(blocked ? amber : on ? teal : ink)
                    .frame(width:28,height:28).background(.white,in:Circle())
            }.buttonStyle(.plain).help(tip).accessibilityLabel(tip)
                .disabled(model.notificationState == "requesting")
            Button { model.pinned.toggle() } label: {
                Image(systemName:model.pinned ? "pin.fill" : "pin")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(model.pinned ? .white : ink)
                    .frame(width:28,height:28).background(model.pinned ? teal : Color.white, in:Circle())
            }.buttonStyle(.plain)
                .help(model.pinned ? lang("取消置顶","Unpin window") : lang("窗口置顶","Keep window on top"))
                .accessibilityAddTraits(model.pinned ? .isSelected : [])
            Button {
                lang = lang == .zh ? .en : .zh
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                    Text(lang("EN", "中文")).fontWeight(.medium)
                }.font(.system(size: 12)).frame(width: 62, height: 28)
                    .background(.white, in: Capsule())
            }.buttonStyle(.plain).help(lang("切换到英文", "Switch to Chinese"))
        }
    }

    private var bannerTitle: String {
        if model.pending { return lang("等待核对用卡记录", "Review required") }
        if !active { return lang("守护未开启", "Monitoring off") }
        if model.stale && model.failures > 0 && model.nextPoll != nil { return lang("等待重试", "Retry pending") }
        if model.stale { return lang("正在重新连接", "Reconnecting") }
        return model.committing ? lang("正在使用重置卡", "Redeeming reset") : lang("守护中", "Monitoring active")
    }

    private var bannerDetail: String {
        if model.pending { return lang("核对上次结果后才能继续", "Check the last reset to continue") }
        if !active { return lang("当前不会自动使用重置卡", "Automatic resets are off") }
        return lang("低于 \(threshold)% 自动用卡  ·  已用 \(model.used)/\(model.maximum) 张",
                    "Below \(threshold)%  ·  \(model.used)/\(model.maximum) used")
    }

    @ViewBuilder private var pollTimer: some View {
        if active && !model.committing {
            HStack(spacing:5) {
                Image(systemName:"timer").font(.system(size:11,weight:.medium))
                if let wait = model.nextPoll {
                    TimelineView(.periodic(from:wait.started,by:1)) { _ in
                        let n = wait.remaining()
                        Text(n == 0 ? lang("检查中…","Checking…") : model.failures > 0 ?
                            lang("\(n) 秒后重试","Retry in \(n)s") : lang("\(n) 秒后轮询","Next in \(n)s"))
                            .monospacedDigit()
                    }.id(wait.deadline)
                } else {
                    Text(model.lastPoll == nil ? lang("首次检查中…","First check…") : lang("检查中…","Checking…"))
                }
            }
            .font(.system(size:12,weight:.medium))
            .padding(.horizontal,9).padding(.vertical,4)
            .background(.white.opacity(0.13),in:Capsule())
        }
    }

    private func lastCheckLabel(_ result: PollResult) -> some View {
        let time = result.finished.formatted(.dateTime.hour().minute().second().locale(Locale(identifier:"en_GB")))
        let label = model.manualResult != nil
            ? (result.success ? lang("手动检查成功","Manual check OK") : lang("手动检查失败","Manual check failed"))
            : (result.success ? lang("上次轮询成功","Last check OK") : lang("上次轮询失败","Last check failed"))
        return HStack(spacing:4) {
            Image(systemName:result.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            Text(label)
            Text(time).monospacedDigit()
        }.foregroundStyle(result.success ? Color(red:0.60,green:1,blue:0.86) : Color(red:1,green:0.79,blue:0.48))
    }

    private var liveBanner: some View {
        HStack(spacing:4) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:10) {
                    Text(bannerTitle).font(.system(size:21,weight:.semibold))
                        .contentTransition(.opacity)
                    pollTimer
                }
                HStack(spacing:7) {
                    if model.manualChecking {
                        Text(lang("正在查询最新额度…","Checking current quota…"))
                    } else if let result = model.latestCheck, !model.pending || model.manualResult != nil {
                        lastCheckLabel(result)
                        if active {
                            Text("·")
                            Text(lang("已用 \(model.used)/\(model.maximum) 张","\(model.used)/\(model.maximum) used"))
                        }
                    } else {
                        Text(bannerDetail).contentTransition(.opacity)
                    }
                }.font(.system(size:12,weight:.medium)).foregroundStyle(.white.opacity(0.83))
            }.lineLimit(1).minimumScaleFactor(0.84)
            Spacer(minLength:0)
            Beacon(active:active,warning:model.pending || (active && model.stale) || spendNow)
                .padding(.trailing,5)
        }.frame(height:60)
    }

    private var backdrop: some View {
        ZStack {
            Color(red:0.080,green:0.160,blue:0.273)
            Color(red:0.016,green:0.322,blue:0.279)
                .mask(StatusWipe(progress:active ? 1 : 0))
        }
        .animation(reduceMotion ? nil : .timingCurve(0.36,0,0.20,1,duration:0.5),value:active)
    }

    private var account: some View {
        HStack(spacing: 11) {
            Image(systemName: "person.fill").font(.system(size: 14)).foregroundStyle(teal)
                .frame(width: 32, height: 32).background(teal.opacity(0.09), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(accountName).font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(accountName)
                if let data {
                    let plan = data.planLabel ?? ""
                    HStack(spacing: 7) {
                        Text("ChatGPT " + plan).lineLimit(1)
                        if !masked, let id = data.accountId {
                            Text("·")
                            Text(lang("账号", "ID") + " ···" + id.suffix(6)).monospacedDigit()
                                .help(lang("用户 ID 尾号 ", "User ID ending in ") + (data.identity?.userId.map { String($0.suffix(6)) } ?? "—"))
                        }
                        if model.stale { Text(lang("上次读取", "Last seen")).foregroundStyle(amber) }
                    }.font(.system(size: 11)).foregroundStyle(muted)
                    if !masked, let name = profile?.workspaceName, !name.isEmpty {
                        Text(lang("工作区 · ", "Workspace · ") + name)
                            .font(.system(size: 11)).foregroundStyle(muted).lineLimit(1).help(name)
                    }
                }
            }
            Spacer(minLength: 0)
            Button { masked.toggle() } label: {
                Image(systemName: masked ? "eye.slash" : "eye").foregroundStyle(muted).frame(width: 26, height: 26)
            }.buttonStyle(.plain).help(masked ? lang("显示账号", "Show account") : lang("隐藏账号", "Hide account"))
        }.padding(.horizontal, 13).padding(.vertical, 11).background(.white, in: RoundedRectangle(cornerRadius: 14))
    }

    private var checkButton: some View {
        Button {
            editing = nil
            Task { await model.checkNow() }
        } label: {
            HStack(spacing:5) {
                Image(systemName:"arrow.clockwise")
                    .font(.system(size:11,weight:.semibold))
                Text(model.busy ? lang("检查中…","Checking…") : lang("立即检查","Check now"))
                    .font(.system(size:12,weight:.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal,10).frame(height:26)
            .background(.white.opacity(0.13),in:Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.27),lineWidth:0.75))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("r",modifiers:.command)
        .disabled(model.busy || confirming)
        .help(lang("仅查询额度和重置卡，不使用卡片（⌘R）","Read quota and resets without redeeming (⌘R)"))
    }

    private var usage: some View {
        VStack(alignment: .leading, spacing: 11) {
            liveBanner
            Divider().overlay(.white.opacity(0.18))
            if let data, !data.windows.isEmpty {
                ForEach(Array(data.windows.enumerated()), id: \.offset) { index, window in
                    limitView(window, first:index == 0)
                }
            } else {
                HStack {
                    Text(model.busy ? lang("正在读取 Codex 额度…","Reading Codex usage…") :
                        lang("额度暂不可用", "Usage unavailable"))
                    Spacer()
                    checkButton
                }.frame(height:82)
            }
            Divider().overlay(.white.opacity(0.2))
            Button {
                editing = nil
                model.openHistory()
            } label: {
                HStack(spacing:7) {
                    Image(systemName:"ticket").font(.system(size:15))
                    Text(resetCount).fontWeight(.medium)
                    if let expiry = data?.cards(secondsNow()).first?.expiresAt {
                        Text(lang(lang.date(expiry) + " 到期","Expires " + lang.date(expiry)))
                            .foregroundStyle(.white.opacity(0.76)).font(.system(size:11.5))
                    }
                    Spacer(minLength:3)
                    Text(lang("历史","History")).font(.system(size:12,weight:.medium))
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
                }.lineLimit(1).minimumScaleFactor(0.82).contentShape(Rectangle())
            }.buttonStyle(.plain).help(lang("查看重置历史","View reset history"))
                .opacity(model.stale && data != nil ? 0.68 : 1)
        }.foregroundStyle(.white).padding(.horizontal,17).padding(.top,7).padding(.bottom,15)
            .background { backdrop }
            .clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
            .shadow(color:(active ? teal : ink).opacity(0.14),radius:9,y:4)
    }

    private func limitView(_ w: Limit, first: Bool) -> some View {
        let color = w.left < threshold ? Color.orange : Color.mint
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing:8) {
                Text(w.windowDurationMins == 300 ? lang("5 小时剩余额度", "5-hour quota left") : lang("每周剩余额度","Weekly quota left"))
                    .font(.system(size: 14, weight: .medium))
                if first, let plan = data?.planLabel, plan.count <= 10 {
                    Text(plan.uppercased()).font(.system(size: 11, weight: .semibold, design:.monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength:0)
                if first { checkButton }
            }
            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(w.left)").font(.system(size: 38, weight: .semibold, design:.rounded))
                    Text("%").font(.system(size: 18,weight:.medium))
                }.foregroundStyle(color)
                Spacer()
                Text(lang(lang.date(w.resetsAt) + " 刷新", "Renews " + lang.date(w.resetsAt)))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
            }
            .opacity(model.stale ? 0.68 : 1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(color).frame(width: g.size.width * CGFloat(w.left) / 100)
                }
            }.frame(height: 6)
        }
    }

    private var settings: some View {
        VStack(spacing: 6) {
            numericRow(.quota, preset:$model.preset, custom:$model.custom)
                .disabled(active)
            Divider()
            numericRow(.interval, preset:$model.interval.preset, custom:$model.interval.custom)
            if let warning = intervalWarning {
                HStack(alignment:.top,spacing:6) {
                    Image(systemName:"exclamationmark.triangle.fill")
                    Text(warning).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                }.font(.system(size:11.5)).foregroundStyle(amber)
            }
            Divider()
            durationRow.disabled(active)
            Divider()
            HStack {
                Text(lang("本次最多使用", "Session limit"))
                if !active, model.cap > 1 {
                    Text(lang("可选 1–\(model.cap) 张","1–\(model.cap) available"))
                        .font(.system(size:11)).foregroundStyle(muted)
                }
                Spacer()
                countButton("minus", -1, model.maximum <= 1)
                Text(!active && (model.stale || model.availableResets == nil) ? "—" :
                    lang("\(model.maximum) 张", model.maximum == 1 ? "1 reset" : "\(model.maximum) resets"))
                    .fontWeight(.semibold).monospacedDigit().frame(minWidth: 52)
                countButton("plus", 1, model.maximum >= model.cap)
            }.disabled(active)
        }.buttonStyle(.plain).padding(.horizontal,15).padding(.vertical,11)
            .background(.white, in: RoundedRectangle(cornerRadius: 15))
            .disabled(model.pending || confirming || model.verifyingInventory)
    }

    private func durationChoice(_ value: GuardDuration?, _ width: CGFloat) -> some View {
        let selected = value == nil ? customSpan : (!customSpan && model.duration == value)
        return Button {
            customSpan = value == nil
            model.duration = value ?? GuardDuration(amount + unit.rawValue)
            editing = customSpan ? .duration : nil
        } label: {
            Text(value?.label(lang) ?? lang("自定义","Custom")).fontWeight(.semibold)
                .foregroundStyle(selected ? teal : muted)
                .frame(width:width,height:28)
                .background(selected ? .white : Color.clear,in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var durationRow: some View {
        HStack(spacing:5) {
            Text(lang("守护时长","Duration"))
            Spacer(minLength:1)
            if active, let term = model.term {
                Image(systemName:"clock").foregroundStyle(teal)
                TimelineView(.periodic(from:term.start,by:1)) { _ in
                    Text(term.duration == .forever ? term.duration.label(lang) :
                        lang("剩余 ","Left ") + term.countdown(lang))
                        .monospacedDigit().fontWeight(.semibold)
                }.frame(height:34)
            } else {
                HStack(spacing:2) {
                    durationChoice(.standard,52)
                    if customSpan {
                        HStack(spacing:2) {
                            TextField("1",text:$amount).focused($editing,equals:.duration)
                                .textFieldStyle(.plain).multilineTextAlignment(.trailing).frame(width:51)
                                .accessibilityLabel(lang("自定义时长","Custom duration"))
                                .onChange(of:amount) { _,v in model.duration = GuardDuration(v + unit.rawValue) }
                            Menu {
                                ForEach(GuardDuration.Unit.allCases,id:\.self) { value in
                                    Button(value.label(lang)) { unit = value; model.duration = GuardDuration(amount + unit.rawValue) }
                                }
                            } label: {
                                HStack(spacing:2) { Text(unit.label(lang)); Image(systemName:"chevron.down").font(.system(size:9)) }
                            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        }.frame(width:108,height:28).foregroundStyle(model.duration == nil ? amber : teal)
                            .background(.white,in:RoundedRectangle(cornerRadius:7))
                            .overlay(RoundedRectangle(cornerRadius:7).stroke(model.duration == nil ? amber : teal))
                    } else { durationChoice(nil,63) }
                    durationChoice(.forever,61)
                }.padding(3).background(paper,in:RoundedRectangle(cornerRadius:9))
            }
        }.onChange(of:model.duration,initial:true) { _,v in
            if case let .finite(n,u) = v, v != .standard || editing == .duration {
                unit = u
                if Int(amount) != n { amount = String(n) }
                customSpan = true
            } else if v != nil { customSpan = false }
        }
    }

    private var intervalWarning: String? {
        if model.interval.seconds == nil {
            return active ?
                lang("请输入 1–300 的整数。当前仍按 \(model.appliedSeconds) 秒检查。",
                     "Enter 1–300 whole seconds. Still using \(model.appliedSeconds)s.") :
                lang("轮询间隔须为 1–300 秒的整数。","Enter a whole number of seconds from 1 to 300.")
        }
        guard model.fastPolling else { return nil }
        return lang("频繁查询更耗电，可能被限流。建议 30–60 秒。",
                    "Higher power use and rate-limit risk. Try 30–60s.")
    }

    private func numericRow(_ field: Field, preset: Binding<Int?>, custom: Binding<String>) -> some View {
        let interval = field == .interval
        let values = interval ? PollingInterval.presets : Threshold.presets
        let unit = interval ? lang("秒","s") : "%"
        let valid = interval ? model.interval.seconds != nil : model.threshold != nil
        func segment(_ selection: Int?) -> some View {
            let selected = preset.wrappedValue == selection
            return Button {
                editing = nil
                preset.wrappedValue = selection
                if !interval && !model.stale { model.note = nil }
            } label: {
                Text(selection.map { "\($0)" + unit } ?? lang("自定义","Custom"))
                    .fontWeight(.semibold).foregroundStyle(selected ? teal : muted)
                    .frame(width:selection == nil ? 76 : 48,height:28)
                    .background(selected ? Color.white : .clear,in:RoundedRectangle(cornerRadius:7))
                    .contentShape(Rectangle())
            }.accessibilityAddTraits(selected ? .isSelected : [])
        }
        return HStack(spacing:6) {
            Text(interval ? lang("轮询间隔","Check every") : lang("剩余额度低于","Quota below"))
            Spacer(minLength:1)
            HStack(spacing:2) {
                ForEach(values,id:\.self) { value in segment(value) }
                if preset.wrappedValue == nil {
                    HStack(spacing:3) {
                        TextField(interval ? "1–300" : "2–100",text:custom)
                            .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                            .focused($editing,equals:field).frame(width:45)
                            .accessibilityLabel(interval ? lang("自定义轮询秒数","Custom seconds") : lang("自定义百分比","Custom percentage"))
                            .onChange(of:custom.wrappedValue) { _,_ in if !interval && !model.stale { model.note = nil } }
                        Text(unit)
                    }.foregroundStyle(valid ? teal : amber)
                        .frame(width:76,height:28)
                        .background(.white,in:RoundedRectangle(cornerRadius:7))
                        .overlay(RoundedRectangle(cornerRadius:7).stroke(valid ? teal : amber,lineWidth:1))
                        .onAppear { if custom.wrappedValue.isEmpty { editing = field } }
                } else { segment(nil) }
            }.padding(3).background(paper,in:RoundedRectangle(cornerRadius:9))
        }
    }

    private func countButton(_ symbol: String, _ delta: Int, _ locked: Bool) -> some View {
        Button { model.maximum += delta; model.note = nil } label: {
            Image(systemName:symbol).font(.system(size: 12, weight:.semibold))
                .frame(width: 29, height: 29).background(paper,in:RoundedRectangle(cornerRadius: 8))
        }.disabled(locked).opacity(locked ? 0.45 : 1)
    }

    private var action: some View {
        Button {
            if model.pending { reconciling = true }
            else if active { model.stop() }
            else { editing = nil; Task { await model.startFromPanel() } }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: model.pending ? "list.bullet.clipboard" : active ? "stop.fill" : model.noCards ? "ticket" : "play.fill")
                    .font(.system(size: 12))
                Text(model.pending ? lang("核对用卡记录", "Review reset history") :
                    model.committing ? lang("正在兑换…", "Redeeming…") :
                    model.verifyingInventory ? lang("正在核对重置卡…","Checking resets…") :
                    !active && model.noCards ? lang("暂无可用重置卡","No resets available") :
                    active ? lang("停止守护", "Stop monitoring") : spendNow ? lang("开始守护并立即用卡…", "Start and use 1 reset…") : lang("开始守护", "Start monitoring"))
                    .font(.system(size: 15, weight:.semibold)).contentTransition(.opacity)
            }.foregroundStyle(actionDisabled ? muted : .white).frame(maxWidth:.infinity, minHeight: 43)
                .background(actionColor, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(GuardActionStyle())
            .disabled(actionDisabled)
    }
    private var actionColor: Color {
        if actionDisabled { return Color(red:0.87, green:0.90, blue:0.93) }
        if active { return Color(red:0.68,green:0.19,blue:0.16) }
        return spendNow ? amber : teal
    }
    private var actionDisabled: Bool {
        model.committing || (model.pending ? (model.busy || !model.pendingForAccount) : (!active && !model.canStart))
    }
    private var warning: Bool {
        model.pending || model.stale || model.historyError || model.duration == nil || (!active && (model.noCards || model.immediate)) || model.threshold == nil || (!active && model.uncommon)
    }
    private var hint: String {
        if model.pending && !model.pendingForAccount { return lang("请切回原账号并刷新，核对上次兑换后才能解锁。","Refresh with the original account to review and unlock.") }
        if model.historyError { return lang(Monitor.historyMessage) }
        if model.duration == nil { return lang("守护时长请输入 1 至 999999 的整数。","Enter a whole duration from 1 to 999999.") }
        if model.pending { return lang("上次兑换待核对，已锁定自动用卡。", "Automatic resets locked. Review the last reset.") }
        if model.threshold == nil { return lang("请输入 2 到 100 之间的整数百分比。", "Enter a whole percentage from 2 to 100.") }
        if active && model.failures > 0 {
            return lang("上次自动轮询失败，重试间隔暂调至 \(model.pollDelay) 秒。","Auto check failed. Retrying at \(model.pollDelay)s intervals.")
        }
        if active && model.waitingForCards && !model.stale {
            return lang("等待新卡 · 本轮最多还可用 \(model.maximum - model.used) 张。","Waiting for new resets · \(model.maximum - model.used) left in this session.")
        }
        if let note = model.note { return lang(note) }
        if let issue = data?.issue(secondsNow()) { return lang(issue) }
        if model.stale { return lang("仅查询当前 Codex 账号，不会自动用卡。", "Checking this account. No reset will be used.") }
        if active { return lang("每 \(model.appliedSeconds) 秒检查，低于 \(threshold)% 时使用最早到期的卡。", "Every \(model.appliedSeconds)s · Below \(threshold)%, earliest expiry first.") }
        if model.noCards {
            return lang("新卡到账后，点「立即检查」更新可用张数。","When you get a new reset, click Check now.")
        }
        if model.uncommon {
            return model.immediate ?
                lang("此阈值不常用，二次确认后可能立即用卡。", "Unusual threshold. Confirming may use a reset now.") :
                lang("此阈值高于 10%，开启前需要二次确认。", "Above 10%. An extra confirmation is required.")
        }
        if model.immediate { return lang("当前已低于 \(threshold)%，确认开启后可能立即用卡。", "Below \(threshold)%. Starting may use a reset immediately.") }
        return lang("低于 \(threshold)% 自动用卡，新卡也计入本次 \(model.maximum) 张上限。", "Below \(threshold)%, up to \(model.maximum) including new resets.")
    }
    private var footer: some View {
        HStack(spacing:5) {
            Spacer(minLength:1)
            if let stamp = model.updated {
                let time = stamp.formatted(.dateTime.hour().minute().second().locale(Locale(identifier:"en_GB")))
                Text(lang("更新于 ", "Updated ") + time).monospacedDigit().help(lang("上次成功读取数据的时间","Last successful data refresh"))
            }
        }.lineLimit(1).minimumScaleFactor(0.87).font(.system(size:11)).foregroundStyle(muted)
    }
}
