import SwiftUI

// Selected fields from an interactive CLI_ONLY + GUARD_DEMO session.
// The renderer never launches a daemon or connects to a user account.
private let mint = Color(red:0.32,green:0.94,blue:0.78)
private let sky = Color(red:0.57,green:0.80,blue:1)
private let amber = Color(red:1,green:0.78,blue:0.45)
private let muted = Color(red:0.60,green:0.69,blue:0.76)

private struct Entry {
    let command: String
    let fields: [(String, String)]
    let executable = "./codex-guard "
    var verb: Substring { command.prefix { $0 != " " } }
    var text: String { executable + command }
}

private let session = [
    Entry(command:"refresh", fields:[("remaining","8"), ("resets","1")]),
    Entry(command:"start --threshold 5 --max 1 --duration 8h",
          fields:[("running","true"), ("headless","true"), ("duration","\"8h\"")]),
    Entry(command:"status", fields:[("lastPollSucceeded","true"), ("used","0"), ("remainingBudget","1")]),
    Entry(command:"stop", fields:[("running","false"), ("event","\"stopped\"")])
]

private struct Frame {
    let line: Int
    let letters: Int
    let yes: Int
    let complete: Bool
    let seconds: Double

    init(_ line: Int, _ seconds: Double, letters: Int = .max, yes: Int = -1, complete: Bool = false) {
        self.line = line
        self.seconds = seconds
        self.letters = letters
        self.yes = yes
        self.complete = complete
    }

    static var timeline: [Frame] {
        var frames = [Frame(0, 0.84,complete:true)]
        for i in 1...3 {
            for n in stride(from:1,to:session[i].text.count,by:2) {
                frames.append(Frame(i,0.04,letters:n))
            }
            frames.append(Frame(i,0.40))
            if i == 1 {
                frames.append(Frame(i,0.68,yes:0))
                for n in 1...3 { frames.append(Frame(i,n == 3 ? 0.48 : 0.12,yes:n)) }
            }
            frames.append(Frame(i,i == 2 ? 1.80 : 1.20,complete:true))
        }
        return frames
    }
}

private struct Terminal: View {
    let lang: Language
    let frame: Frame
    private var count: Int { frame.line + (frame.complete ? 1 : 0) }
    private var active: Bool { (2...3).contains(count) }
    private var state: String {
        if active { return lang("守护中","Monitoring") }
        if count == 4 { return lang("已停止","Stopped") }
        if frame.yes >= 0 { return lang("等待确认","Confirm") }
        return lang("就绪","Ready")
    }

    private var heading: some View {
        HStack(spacing:16) {
            Image(systemName:"terminal.fill").foregroundStyle(mint)
            Text(lang("独立 CLI","Standalone CLI")).fontWeight(.semibold)
            Text(lang("无需安装桌面版","No desktop app required"))
                .font(.system(size:24,weight:.medium)).foregroundStyle(muted)
            Spacer()
            Text(lang("模拟演示 · JSON 输出节选","Demo · Selected JSON fields"))
                .font(.system(size:17,weight:.medium)).foregroundStyle(muted)
        }.font(.system(size:32))
    }

    private var titleBar: some View {
        ZStack {
            Text("codex-guard").font(.system(size:18,weight:.medium,design:.monospaced))
            HStack(spacing:9) {
                ForEach([Color.red,.orange,.green].indices,id:\.self) { i in
                    Circle().fill([Color.red,.orange,.green][i]).frame(width:14,height:14)
                }
                Spacer()
                Circle().fill(active ? mint : muted).frame(width:9,height:9)
                Text(state).font(.system(size:17,weight:.medium)).foregroundStyle(active ? mint : muted)
            }
        }.padding(.horizontal,24).frame(height:54).background(.white.opacity(0.065))
    }

    private var caret: some View {
        Rectangle().fill(mint).frame(width:10,height:23).padding(.leading,3)
    }

    private func row(_ i: Int) -> some View {
        let entry = session[i]
        let visible = count > i
        let command = String(entry.text.prefix(visible ? .max : frame.letters))
        return VStack(alignment:.leading,spacing:6) {
            HStack(spacing:0) {
                Text("$ ").foregroundStyle(mint)
                Text(command.prefix(entry.executable.count)).foregroundStyle(.white)
                Text(command.dropFirst(entry.executable.count).prefix(entry.verb.count))
                    .foregroundStyle(mint)
                Text(command.dropFirst(entry.executable.count + entry.verb.count))
                    .foregroundStyle(.white)
                if !visible && frame.yes < 0 { caret }
            }.fontWeight(.medium)
            if i == 1 {
                HStack(spacing:0) {
                    Text("… Type YES to start: ").foregroundStyle(amber)
                    Text("YES".prefix(visible ? 3 : max(frame.yes,0))).foregroundStyle(mint)
                    if !visible && frame.yes >= 0 { caret }
                }.opacity(visible || frame.yes >= 0 ? 1 : 0)
            }
            HStack(spacing:0) {
                Text("{ ")
                ForEach(entry.fields.indices,id:\.self) { j in
                    let pair = entry.fields[j]
                    if j > 0 { Text(", ") }
                    Text("\"\(pair.0)\"").foregroundStyle(sky)
                    Text(": ")
                    Text(pair.1).foregroundStyle(pair.1 == "true" ? mint : amber)
                }
                Text(" }")
            }.foregroundStyle(muted).opacity(visible ? 1 : 0)
        }.opacity(frame.line >= i ? 1 : 0)
    }

    var body: some View {
        VStack(spacing:26) {
            heading
            VStack(spacing:0) {
                titleBar
                VStack(alignment:.leading,spacing:24) {
                    ForEach(session.indices,id:\.self) { i in row(i) }
                }
                .font(.system(size:21,design:.monospaced))
                .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,34).padding(.vertical,31)
            }
            .background(Color(red:0.04,green:0.075,blue:0.12))
            .clipShape(RoundedRectangle(cornerRadius:20))
            .overlay(RoundedRectangle(cornerRadius:20).stroke(mint.opacity(0.29)))
            .compositingGroup().shadow(color:.black.opacity(0.26),radius:14,y:8)
        }
        .padding(.horizontal,46).frame(width:1040,height:570)
        .background(RadialGradient(colors:[Color(red:0.065,green:0.28,blue:0.29),
                                          Color(red:0.036,green:0.086,blue:0.139)],
                                   center:.topTrailing,startRadius:0,endRadius:950))
        .foregroundStyle(.white).environment(\.colorScheme,.dark)
    }
}

@main @MainActor private struct TerminalDemo {
    static func main() throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let lang = Language(rawValue:CommandLine.arguments[2])!
        var inputs = "ffconcat version 1.0\n"
        for (i, frame) in Frame.timeline.enumerated() {
            try autoreleasepool {
                let renderer = ImageRenderer(content: Terminal(lang:lang,frame:frame))
                renderer.scale = 1.5
                let image = renderer.cgImage!
                let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                let name = String(format:"%03d.png",i)
                try data.write(to:dir.appendingPathComponent(name))
                inputs += "file '\(name)'\nduration \(frame.seconds)\n"
            }
        }
        try inputs.write(to:dir.appendingPathComponent("frames.ffconcat"),atomically:true,encoding:.utf8)
    }
}
