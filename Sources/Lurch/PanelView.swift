import LurchCore
import ServiceManagement
import SwiftUI

struct PanelView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var office: Office
    @ObservedObject var gate: Gatekeeper
    @ObservedObject var freezer: Freezer
    @ObservedObject var baiter: Baiter
    @ObservedObject var inspector: Inspector
    @AppStorage("trail") private var trail = true
    @AppStorage("scams") private var scams = true
    @AppStorage("onHisOwn") private var onHisOwn = false
    @AppStorage("online") private var online = true
    @AppStorage("notify") private var notify = true
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    private static let timeline = TimelineWindow()
    private static let undo = UndoWindow()
    private static let scam = ScamWindow()
    private static let checkup = CheckupWindow()

    init(engine: Engine) { self.engine = engine; office = engine.office; gate = engine.gate; freezer = engine.freezer; baiter = engine.baiter; inspector = engine.inspector }

    private let shown = 3
    @State private var height: CGFloat = 300
    /// Longer than this, it scrolls.
    private var most: CGFloat { min(460, (NSScreen.main?.visibleFrame.height ?? 800) - 220) }

    var body: some View {
        VStack(spacing: 0) {
            banner
            header.padding(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
            ScrollView {
              VStack(alignment: .leading, spacing: 12) {
                if !freezer.frozen.isEmpty {
                    HStack {
                        Image(systemName: "snowflake")
                        Text("\(freezer.agents.joined(separator: ", ")) \(freezer.agents.count == 1 ? "is" : "are") frozen").font(.callout).fontWeight(.semibold).lineLimit(1)
                        Spacer()
                        Button("Let Go") { freezer.thaw() }.controlSize(.small)
                    }
                    .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 10))
                    .background(Style.slab, in: RoundedRectangle(cornerRadius: 6))
                }
                ForEach(engine.issues.prefix(shown)) { IssueView(issue: $0, engine: engine, wish: office.wishes[$0.id]) }
                if engine.issues.count > shown {
                    Text("and \(engine.issues.count - shown) more").font(.caption).foregroundStyle(Style.faint)
                }
                if let m = engine.message {
                    HStack(spacing: 6) {
                        if engine.working { ProgressView().controlSize(.small) }
                        Text(m).font(.callout).foregroundStyle(Style.faint)
                    }
                }
                if let o = engine.obstacle { Text(o).font(.caption).foregroundStyle(Style.faint) }
                if !engine.deeds.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Done on my own").font(.caption).foregroundStyle(Style.faint)
                        ForEach(Array(engine.deeds.enumerated()), id: \.offset) { _, d in
                            HStack(alignment: .firstTextBaseline) {
                                Text(d.detail).font(.callout).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                if let f = engine.settled[d.detail] { Button("Allow") { engine.allowNextTime(f, d.detail) }.controlSize(.mini) }
                                Text(d.date, style: .time).font(.caption).foregroundStyle(Style.faint)
                            }
                        }
                    }
                }
                if !inspector.wasOpened {
                    HStack {
                        Text("See what your AI agents could reach.").font(.callout).foregroundStyle(Style.faint)
                        Spacer()
                        Button("Checkup…") { Self.checkup.show(inspector) }.controlSize(.small)
                    }
                }
                rule
                VStack(spacing: 8) {
                    programs
                    agents
                    if !gate.on.isEmpty { row("hand.raised", "Ask me first", gate.on.sorted().joined(separator: ", ")) }
                    if baiter.out > 0 { row("key", "Bait", baiter.out == 1 ? "1 fake key out" : "\(baiter.out) fake keys out") }
                    if let a = office.admin {
                        row("person.badge.key", "Admin agent", !office.logIsIntact ? "\(a.agent), log was changed" : a.agent + (office.alone ? ", small decisions" : ", asks first"))
                    }
                    if Auditor.isOn {
                        row("network", "Network", engine.audit.network)
                        if let e = engine.audit.extensions { row("puzzlepiece.extension", "Extensions", e) }
                        row("arrow.down.circle", "Updates", engine.audit.updates)
                    }
                    row("cpu", "Busiest", engine.busiest.map { "\($0.name), \(Int($0.percent.rounded()))%" } ?? "Measuring…")
                    row("memorychip", "Most memory", engine.biggest.map { "\($0.name), \(Alert.gb($0.bytes))" } ?? "Measuring…")
                    row("internaldrive", "Swap", Alert.gb(engine.swap))
                    if engine.uptime > 0 { row("clock", "Since a restart", Uptime.text(engine.uptime)) }
                    if let p = engine.power, p.watts > 0 {
                        row("battery.50", "Battery", String(format: "%.0f W, %.1f hours left", p.watts, p.leftWattHours / p.watts))
                    }
                }
                if !engine.worst.isEmpty {
                    rule
                    VStack(alignment: .leading, spacing: 6) {
                        Text("This week").font(.caption).foregroundStyle(Style.faint)
                        ForEach(engine.worst, id: \.name) { w in
                            HStack {
                                Text(w.name).lineLimit(1)
                                Spacer()
                                Text(w.count == 1 ? "1 alert" : "\(w.count) alerts").foregroundStyle(Style.faint)
                            }
                        }
                    }
                }
            }
              .padding(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
              .background(GeometryReader { g in Color.clear.preference(key: Height.self, value: g.size.height) })
            }
            .frame(height: min(height, most))
            .onPreferenceChange(Height.self) { height = $0 }
        }
        .frame(width: 330)
        .foregroundStyle(Style.text)
        .background(Style.soil)
        .environment(\.colorScheme, .dark)
        .tint(Style.faint)
    }

    private var banner: some View {
        Graveyard(trouble: !engine.issues.isEmpty)
            .frame(height: 110)
            .overlay(alignment: .topLeading) {
                Text("Lurch")
                    .font(.system(size: 21, weight: .regular, design: .serif))
                    .tracking(3)
                    .foregroundStyle(Style.text)
                    .padding(16)
            }
    }

    private var rule: some View { Rectangle().fill(Style.line).frame(height: 1) }

    private var header: some View {
        HStack {
            Text(engine.issues.isEmpty ? "All quiet" : "You rang?").font(.headline)
            Spacer()
            Menu {
                Button("Is This a Scam?…") { Self.scam.show() }
                Button("Restart Chrome Now") { engine.restartChrome() }
                    .disabled(engine.working || !engine.chromeIsOpen)
                Toggle("Act on His Own", isOn: $onHisOwn)
                Toggle("Watch for Scams", isOn: $scams)
                Toggle("Look Up Updates Online", isOn: $online)
                Button("Check for Updates") { engine.checkForUpdates() }.disabled(engine.working)
                Divider()
                if freezer.frozen.isEmpty { Button("Freeze All Agents") { engine.freeze() } } else { Button("Let All Agents Go On") { freezer.thaw() } }
                Button("What Your Agents Did…") { Self.timeline.show(engine.chronicle) }
                Button("Checkup…") { Self.checkup.show(inspector) }
                Button("Undo What an Agent Did…") { Self.undo.show(engine.keeper) }
                Toggle("Set Out Bait", isOn: Binding(get: { baiter.isOn }, set: { baiter.set($0) { engine.say($0) } }))
                Menu("Ask Me First") {
                    ForEach(gate.choices, id: \.agent) { p in
                        Toggle(p.agent, isOn: Binding(get: { gate.on.contains(p.agent) }, set: { engine.say(gate.set(p.agent, $0)) }))
                    }
                    Divider()
                    Toggle("Look for the Cause in Its Session", isOn: $trail)
                }
                Menu("Admin Agent") {
                    Button(office.admin == nil ? "✓ None" : "None") { office.appoint(nil) }.disabled(office.admin == nil)
                    ForEach(choices, id: \.agent) { a in
                        Button((office.admin == a ? "✓ " : "") + a.agent) { if office.admin != a { office.appoint(a) } }
                    }
                    if office.admin != nil {
                        Divider()
                        Toggle("Let It Make Small Decisions", isOn: Binding(get: { office.alone }, set: { office.trust($0) }))
                        Button("Show the Log") { NSWorkspace.shared.activateFileViewerSelecting([office.log]) }
                    }
                }
                Divider()
                Toggle("Notifications", isOn: $notify)
                Toggle("Open at Login", isOn: $atLogin)
                Divider()
                Button("Pay for Lurch, $19…", action: pay)
                Button("Quit Lurch") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").foregroundStyle(Style.text)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(Style.text)
            .accessibilityLabel("Settings")
        }
        // Asks for the Downloads folder now, while someone is here to answer.
        .onChange(of: onHisOwn) { on in if on { DispatchQueue.global().async { _ = Chrome.downloading } } }
        .onChange(of: atLogin) { on in
            do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {}
            atLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func pay() {
        if let u = URL(string: "https://paypal.me/patrickcampb3ll/19USD") { NSWorkspace.shared.open(u) }
    }

    private var choices: [Admin] {
        let here = engine.programs.candidates
        return here + [office.admin].compactMap { $0 }.filter { !here.contains($0) }
    }

    @ViewBuilder private var programs: some View {
        let p = engine.programs
        if p.unverified.isEmpty {
            row("shield", "Programs", p.running == 0 ? "Checking…" : "\(p.running), all from known makers")
        } else {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(p.unverified.prefix(8), id: \.self) { path in
                        Text(path).font(.caption).foregroundStyle(Style.faint).lineLimit(1).truncationMode(.middle).help(path)
                    }
                    if p.unverified.count > 8 {
                        Text("and \(p.unverified.count - 8) more").font(.caption).foregroundStyle(Style.faint)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            } label: {
                row("shield", "Programs", "\(p.running), \(p.unverified.count) unsigned")
            }
        }
    }

    @ViewBuilder private var agents: some View {
        let all = engine.programs.agents
        if !all.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(all, id: \.name) { a in
                        Text("\(a.name): " + (a.started == 0 ? "nothing started" : "\(a.started) started, mostly \(a.most.joined(separator: ", "))"))
                            .font(.caption).foregroundStyle(Style.faint).lineLimit(1).truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                Button("Show the Timeline") { Self.timeline.show(engine.chronicle) }.controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                row("sparkles", "AI agents", "\(all.filter(\.isRunning).count) here, \(all.map(\.started).reduce(0, +)) programs started")
            }
        }
    }

    private func row(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 18).foregroundStyle(Style.faint)
            Text(label)
            Spacer()
            Text(value).foregroundStyle(Style.faint).monospacedDigit().lineLimit(1)
        }
    }
}

private struct Height: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct IssueView: View {
    let issue: Issue
    let engine: Engine
    var wish: Office.Wish?
    @State private var isOpen = false

    private func buttons(_ all: [Action]) -> some View {
        HStack(spacing: 6) {
            ForEach(all, id: \.self) { a in
                Button(a.rawValue) { engine.perform(a, issueID: issue.id) }.disabled(engine.working)
            }
        }
        .controlSize(.small)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(issue.alert.title).font(.callout).fontWeight(.semibold)
                Spacer()
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(Style.faint)
            }
            .contentShape(Rectangle())
            .onTapGesture { isOpen.toggle() }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows the details")
            if isOpen {
                Text(issue.alert.body).font(.caption)
                Text(issue.alert.advice).font(.caption).foregroundStyle(Style.faint)
                if !issue.alert.more.isEmpty { HStack { Spacer(); buttons(issue.alert.more) } }
            }
            if let w = wish {
                Text("\(w.who) would choose \(w.action.rawValue): “\(w.why)”").font(.callout).italic()
            }
            HStack(alignment: .center) {
                if !isOpen { Text(issue.alert.brief).font(.caption).foregroundStyle(Style.faint) }
                Spacer()
                buttons(issue.alert.main).fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 10))
        .background(Style.slab, in: RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) { Rectangle().fill(Style.blood).frame(width: 2).padding(.vertical, 7) }
    }
}
