import SwiftUI

// Capture the real panel at the boundaries of a simulated monitor session.
// Neither the Codex process nor the user's preferences or history are used.
@MainActor private final class Scenario: Client {
    let defaults: UserDefaults
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    lazy var monitor = Monitor(journal: Journal(directory: directory),
                              isOpen: { true }, client: { [unowned self] in self })
    let remaining = [12, 10, 8, 6, 5, 4]
    var index = 0
    var spent = false
    var frames = [String: CGImage]()
    var receipt: Message?
    let now = secondsNow()

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    func capture(_ key: String) {
        let renderer = ImageRenderer(content: Panel(model: monitor).defaultAppStorage(defaults))
        renderer.scale = 2
        frames[key] = renderer.cgImage!
    }

    func read() async throws -> Snapshot {
        let left = spent ? 100 : remaining[index]
        if spent {
            precondition(monitor.used == 1 && monitor.latestEvent == .used)
            capture("redeemed")
        } else if left == 4 && monitor.snapshot?.remaining == 4 {
            capture("below")
        }
        let limit = Limit(usedPercent: 100-left, windowDurationMins: 10080,
                          resetsAt: now + (spent ? 7 : 2) * 86400)
        let bucket = Bucket(limitId: "codex", planType: "pro", rateLimitReachedType: nil,
                            primary: limit, secondary: nil, spendControlReached: false)
        let credit = Credit(id: "mock", resetType: "codexRateLimits", status: "available",
                            expiresAt: now + 86400)
        let user = Identity.Account(type: "chatgpt", email: "alex@example.com",
                                    planType: "pro", workspaceName: nil)
        return Snapshot(identity: Identity(account: user, userId: "example", workspaceRouting: nil),
                        accountId: "demo-A142B8", rateLimitsByLimitId: nil, rateLimits: bucket,
                        rateLimitResetCredits: Inventory(availableCount: spent ? 0 : 1,
                                                        credits: spent ? [] : [credit]))
    }

    func consume(id: String, key: UUID) async throws -> String {
        precondition(!spent && id == "mock" && monitor.committing && monitor.snapshot?.remaining == 4)
        capture("redeeming")
        spent = true
        return "reset"
    }

    func advance() {
        precondition(!spent && remaining[index] >= 5 && monitor.lastPoll?.success == true)
        capture(String(remaining[index]))
        index += 1
    }

    func run() async throws -> [String: CGImage] {
        defer { try? FileManager.default.removeItem(at: directory) }
        monitor.notificationState = "on"
        monitor.notify = { [weak self] event, message in
            if event == .used { self?.receipt = message }
        }
        await monitor.check(readOnly: true)
        capture("idle")
        monitor.automaticPolling = true
        monitor.waitForPoll = { [unowned self] _ in self.advance() }
        monitor.requestStart()
        for _ in 0..<500 where monitor.running { try await Task.sleep(for: .milliseconds(10)) }
        precondition(!monitor.running && monitor.latestEvent == .finished && spent)
        precondition(monitor.history.count == 1 && monitor.history[0].after == 100)
        capture("full")
        return frames
    }
}

private let mint = Color(red: 0.32, green: 0.94, blue: 0.78)
private let amber = Color(red: 1, green: 0.71, blue: 0.33)
private let midnight = Color(red: 0.036, green: 0.086, blue: 0.139)
private let muted = Color(red: 0.59, green: 0.69, blue: 0.75)

private struct Pointer: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: .zero)
        for (x, y) in [(0, 28), (7, 21), (13, 34), (19, 31), (13, 19), (24, 19)] {
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.closeSubpath()
        return p
    }
}

private struct Shot {
    var panel: String
    var quota: Int
    var stage: Int
    var seconds: Double
    var previous: String? = nil
    var wipe: CGFloat = 1
    var cursor: CGFloat? = nil
    var click: CGFloat? = nil
    var pulse: CGFloat? = nil
}

private struct Hero: View {
    let lang: Language
    let frames: [String: CGImage]
    let shot: Shot
    let receipt: Message

    var color: Color { shot.stage == 1 ? amber : mint }
    var steps: [(String,String)] {
        [
            (lang("开始守护", "Start monitoring"), lang("每 60 秒检查一次", "Check every 60 seconds")),
            (lang("低于阈值", "Below threshold"), lang("剩余 4%，低于 5%", "4% left, below 5%")),
            (lang("兑换成功", "Reset redeemed"), lang("自动使用 1 张重置卡", "One credit used")),
            (lang("额度回满", "Quota restored"), lang("已用 1 / 1 张，本轮结束", "1 of 1 used · Session complete"))
        ]
    }

    private var label: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 33,weight:.medium)).foregroundStyle(mint)
            Text("Codex Reset Guard").font(.system(size: 28,weight:.semibold))
            Spacer()
            Text(lang("加速演示", "DEMO")).font(.system(size: 14,weight:.semibold))
                .tracking(1).foregroundStyle(muted)
                .padding(.horizontal,13).padding(.vertical,6)
                .overlay(Capsule().stroke(muted.opacity(0.38),lineWidth:1))
        }
    }

    private var gauge: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(lang("每周剩余额度", "Weekly quota left"))
                .font(.system(size: 23,weight:.medium)).foregroundStyle(muted)
            HStack(alignment:.firstTextBaseline,spacing: 6) {
                Text(String(shot.quota)).font(.system(size: 134,weight:.semibold,design:.rounded))
                    .tracking(-4)
                Text("%").font(.system(size: 56,weight:.medium,design:.rounded))
            }.foregroundStyle(shot.quota < 5 ? amber : mint).frame(height: 144)
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(shot.quota < 5 ? amber : mint).frame(width: g.size.width * CGFloat(shot.quota) / 100)
                    Rectangle().fill(.white).frame(width:2,height:22)
                        .offset(x:g.size.width*0.05 - 1)
                }.frame(height:10)
            }.frame(height:10).padding(.top,14)
            Text(lang("阈值 5%", "5% threshold")).font(.system(size: 16,weight:.medium))
                .foregroundStyle(muted).padding(.top,6)
        }
    }

    private func step(_ i: Int) -> some View {
        let done = shot.stage > i || (shot.stage == 3 && i == 3)
        let current = shot.stage == i
        let accent = done ? mint : current ? color : muted
        return HStack(spacing: 21) {
            ZStack {
                if i > 0 {
                    Rectangle().fill(shot.stage >= i ? mint : muted.opacity(0.33))
                        .frame(width: 2,height: 46).offset(y:-44)
                }
                if current {
                    Circle().fill(accent.opacity(0.12)).frame(width:58,height:58)
                    if let p = shot.pulse {
                        Circle().stroke(accent.opacity(0.65*(1-p)),lineWidth:2)
                            .frame(width:44+p*36,height:44+p*36)
                    }
                }
                Circle().fill(done || current ? accent : midnight).frame(width:42,height:42)
                    .overlay(Circle().stroke(accent.opacity(0.5),lineWidth:1.5))
                if done {
                    Image(systemName:"checkmark").font(.system(size:19,weight:.bold)).foregroundStyle(midnight)
                } else {
                    Text(String(i+1)).font(.system(size:21,weight:.semibold,design:.rounded))
                        .foregroundStyle(current ? midnight : muted)
                }
            }.frame(width:44,height:48)
            VStack(alignment:.leading,spacing:5) {
                Text(steps[i].0).font(.system(size:27,weight:.semibold))
                    .foregroundStyle(current ? accent : done ? .white : muted)
                Text(steps[i].1).font(.system(size:18))
                    .foregroundStyle(current ? .white : muted)
            }
        }.frame(height:88)
    }

    private func panel(_ name: String) -> some View {
        let image = frames[name]!
        return VStack(spacing:0) {
            HStack(spacing:8) {
                ForEach([Color.red,.orange,.green].indices,id:\.self) { i in
                    Circle().fill([Color.red,.orange,.green][i]).frame(width:11,height:11)
                }
                Spacer()
            }.padding(.leading,15).frame(height:28)
            Image(decorative:image,scale:2).resizable().interpolation(.high)
                .frame(width:400,height:CGFloat(image.height)/2)
        }
        .frame(width:400,height:756,alignment:.top)
        .background(name == "idle" || name == "full" ?
                    Color(red:0.946,green:0.957,blue:0.969) : Color(red:0.89,green:0.965,blue:0.935))
    }

    // Show the simulated notification with the text emitted by the real monitor.
    private var notification: some View {
        HStack(spacing:14) {
            Image(systemName:"checkmark.circle.fill")
                .font(.system(size:40)).foregroundStyle(mint)
            VStack(alignment:.leading,spacing:5) {
                Text(lang("额度重置成功","Reset redeemed"))
                    .font(.system(size:23,weight:.semibold)).foregroundStyle(.white)
                Text(lang(receipt)).font(.system(size:16,weight:.medium))
                    .foregroundStyle(.white.opacity(0.84))
            }
            Spacer(minLength:0)
        }.padding(.horizontal,22).frame(width:422,height:104)
            .background(Color(red:0.035,green:0.215,blue:0.206),
                        in:RoundedRectangle(cornerRadius:21,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:21,style:.continuous).stroke(mint.opacity(0.68)))
            .compositingGroup().shadow(color:.black.opacity(0.25),radius:14,y:6)
    }

    private var window: some View {
        ZStack {
            if let old = shot.previous { panel(old) }
            panel(shot.panel).mask(StatusWipe(progress:shot.wipe))
        }
        .clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
        .compositingGroup().shadow(color:.black.opacity(0.32),radius:24,y:15)
        .overlay(alignment:.bottom) {
            if shot.panel == "redeemed" || shot.previous == "redeemed" {
                let v = shot.panel == "redeemed" ? min(1,(shot.pulse ?? 1)*2.4) : 1-shot.wipe
                notification.opacity(v).offset(y:-22+(1-v)*18)
            }
        }
        .overlay(alignment:.topLeading) {
            if let p = shot.click {
                Circle().stroke(.white.opacity(1-p),lineWidth:3)
                    .frame(width:12+54*p,height:12+54*p).position(x:274,y:692)
            }
            if let p = shot.cursor {
                Pointer().fill(.black).overlay(Pointer().stroke(.white,style:StrokeStyle(lineWidth:2.3,lineJoin:.round)))
                    .frame(width:24,height:34).shadow(color:.black.opacity(0.4),radius:3,y:2)
                    .scaleEffect(1-(shot.click.map { sin($0 * .pi) * 0.2 } ?? 0),anchor:.topLeading)
                    .opacity(1-(shot.click ?? 0))
                    .offset(x:339-p*65, y:658+34*p)
            }
        }
    }

    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                label
                Spacer()
                gauge
                Spacer()
                ForEach(steps.indices,id:\.self) { i in step(i) }
            }.frame(width:442,height:704)
            Spacer(minLength:20)
            window
        }.padding(.leading,62).padding(.trailing,44)
            .frame(width:1040,height:840)
            .foregroundStyle(.white)
            .background {
                ZStack {
                    midnight
                    RadialGradient(colors:[mint.opacity(0.25),.clear],center:.init(x:0.8,y:0.44),
                                   startRadius:70,endRadius:510)
                    Canvas { ctx, size in
                        for y in stride(from:8,through:Int(size.height),by:22) {
                            for x in stride(from:470,through:Int(size.width),by:22) {
                                let a = 0.21 * min(1,Double(x - 470)/140)
                                ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:2,height:2)),with:.color(mint.opacity(a)))
                            }
                        }
                    }
                }
            }
            .environment(\.colorScheme,.dark)
    }
}

@main @MainActor private struct Walkthrough {
    static func timeline() -> [Shot] {
        let curve = UnitCurve.bezier(startControlPoint:.init(x:0.36,y:0),endControlPoint:.init(x:0.2,y:1))
        var shots = [Shot(panel:"idle",quota:12,stage:0,seconds:0.84,cursor:0)]
        for i in 1...12 {
            shots.append(Shot(panel:"idle",quota:12,stage:0,seconds:0.04,
                              cursor:curve.value(at:Double(i)/12)))
        }
        for i in 0...12 {
            let p = Double(i)/12
            shots.append(Shot(panel:"12",quota:12,stage:0,seconds:i == 12 ? 0.88 : 0.04,
                              previous:"idle",wipe:curve.value(at:p),cursor:1,click:p,pulse:p))
        }
        for n in [10,8,6,5] {
            shots.append(Shot(panel:String(n),quota:n,stage:0,seconds:n == 5 ? 0.72 : 0.32))
        }
        for (i, name) in ["below", "redeemed"].enumerated() {
            for j in 0...10 {
                shots.append(Shot(panel:name,quota:4,stage:i+1,seconds:j == 10 ? 0.76 : 0.04,
                                  pulse:Double(j)/10))
            }
            if i == 0 { shots.append(Shot(panel:"redeeming",quota:4,stage:1,seconds:0.96)) }
        }
        for i in 1...22 {
            let p = Double(i)/22
            let n = 4 + Int((96*UnitCurve.easeInOut.value(at:p)).rounded(.down))
            shots.append(Shot(panel:"full",quota:n,stage:i == 22 ? 3 : 2,seconds:0.04,
                              previous:"redeemed",wipe:min(1,curve.value(at:p*1.6))))
        }
        for i in 1...10 {
            shots.append(Shot(panel:"full",quota:100,stage:3,seconds:0.04,pulse:Double(i)/10))
        }
        return shots
    }

    static func main() async throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let lang = Language(rawValue:CommandLine.arguments[2])!
        let suite = "guard.demo." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(lang.rawValue,forKey:"language")
        let scenario = Scenario(defaults)
        let frames = try await scenario.run()
        guard let receipt = scenario.receipt else { fatalError("Missing simulated receipt") }
        var inputs = "ffconcat version 1.0\n"
        for (i, shot) in timeline().enumerated() {
            try autoreleasepool {
                let renderer = ImageRenderer(content:Hero(lang:lang,frames:frames,shot:shot,receipt:receipt))
                renderer.scale = 1.25
                let image = renderer.cgImage!
                let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                let name = String(format:"%03d.png",i)
                try data.write(to:dir.appendingPathComponent(name))
                inputs += "file '\(name)'\nduration \(shot.seconds)\n"
            }
        }
        try inputs.write(to:dir.appendingPathComponent("frames.ffconcat"),atomically:true,encoding:.utf8)
    }
}
