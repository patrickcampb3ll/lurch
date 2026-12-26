import AppKit
import LurchCore
import Combine
import ServiceManagement
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSPopoverDelegate {
    private let engine = Engine()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var watching: AnyCancellable?

    func applicationDidFinishLaunching(_ n: Notification) {
        // New icons go to the far left, which on a full menu bar is behind the notch. Ask for a place
        // further right (points from the right edge) the first time; after that macOS keeps the user's own.
        let place = "NSStatusItem Preferred Position Lurch"
        if UserDefaults.standard.object(forKey: place) == nil { UserDefaults.standard.set(400, forKey: place) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Lurch"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingController(rootView: PanelView(engine: engine))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        watching = engine.$issues.sink { [weak self] in self?.setIcon(trouble: !$0.isEmpty) }

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // One category per set of buttons.
        engine.onIssue = { [weak self] in self?.notify($0) }
        engine.onDeed = { [weak self] in self?.notify(title: "Taken care of", body: $0, id: UUID().uuidString, category: "") }
        engine.onWish = { [weak self] title, body, i in self?.notify(title: title, body: body, id: i.id, category: Self.category(i.alert.actions)) }
        engine.onOver = { center.removeDeliveredNotifications(withIdentifiers: [$0]) }
        center.setNotificationCategories(Set(Self.buttonSets.map { set in
            UNNotificationCategory(identifier: Self.category(set), actions: set.map {
                UNNotificationAction(identifier: $0.rawValue, title: $0.rawValue,
                                     options: $0 == .stopTab || $0 == .quitApp || $0 == .stopIt ? .destructive : [])
            }, intentIdentifiers: [])
        }))
        if UserDefaults.standard.bool(forKey: "notify") { center.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        // scripts and first-time setup can start the app with: --args -openAtLogin YES
        if UserDefaults.standard.bool(forKey: "openAtLogin") {
            do { try SMAppService.mainApp.register() } catch { NSLog("open at login: \(error.localizedDescription)") }
        }
        // Asks for the Downloads folder now, not while nobody is here to answer.
        if UserDefaults.standard.bool(forKey: "onHisOwn") {
            DispatchQueue.global().async { NSLog("downloads folder readable: \(Chrome.downloading != nil)") }
        }
        NSApp.mainMenu = Self.menu
        engine.start()
        TestHooks.start(engine)
    }

    /// Never seen, but without it Command-V, C, A and W do nothing in his windows.
    private static var menu: NSMenu {
        let all = NSMenu(), edit = NSMenu(title: "Edit"), item = NSMenuItem()
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w")] {
            edit.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key)
        }
        item.submenu = edit
        all.addItem(NSMenuItem())       // the first one is the app's own
        all.addItem(item)
        return all
    }

    private static let buttonSets: [[Action]] = [
        [.restartChrome, .stopTab, .ignore], [.stopTab, .ignore], [.restartChrome, .ignore],
        [.ignore],
        [.stopIt, .allow, .showInFinder], [.showInFinder, .allow], [.allowOnce, .refuse], [.allow, .putBack],
        [.ignore, .freeze], [.allow, .secure], [.allow, .quitApp], [.allow, .clearIt],
        [.allow], [.allow, .showMe], [.ignore, .showMe], [.ignore, .updateLurch],
        [.activityMonitor, .quitApp, .ignore], [.activityMonitor, .ignore],
    ]
    private static func category(_ a: [Action]) -> String { a.map(\.rawValue).sorted().joined(separator: "|") }

    private func setIcon(trouble: Bool) { item.button?.image = MenuBarIcon.image(trouble: trouble) }

    @objc private func toggle() {
        if popover.isShown { popover.performClose(nil) } else { open() }
    }

    private func open() {
        guard let b = item.button, !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    }

    func popoverDidClose(_ n: Notification) { engine.clearMessage() }

    /// Opening the app again shows the panel, in case the icon can't be seen.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        open()
        return false
    }

    func applicationWillTerminate(_ n: Notification) { engine.stop() }

    private func notify(_ issue: Issue) {
        notify(title: issue.alert.title, body: issue.alert.brief, id: issue.id, category: Self.category(issue.alert.actions))
    }

    private func notify(title: String, body: String, id: String, category: String) {
        guard UserDefaults.standard.bool(forKey: "notify") else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.categoryIdentifier = category
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil)) {
            if let e = $0 { NSLog("notification not shown: \(e.localizedDescription)") }
        }
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let id = r.notification.request.identifier, choice = r.actionIdentifier
        await MainActor.run {
            if let a = Action(rawValue: choice) { engine.perform(a, issueID: id) }
            else if choice == UNNotificationDefaultActionIdentifier { open() }
        }
    }
}

/// For scripts/check-app.sh. Does nothing unless the app is started with these arguments.
enum TestHooks {
    static func start(_ engine: Engine) {
        if Gatekeeper.testFolder != nil, let a = Switch.text("gateOn") { NSLog("gate: \(engine.gate.set(a, true) ?? "no")") }
        // Only in a test: anyone can start the app with arguments.
        if let own = Switch.text("supportDir").map({ ($0 as NSString).deletingLastPathComponent }), let wanted = Switch.text("autoAction").flatMap(Action.init(rawValue:)) {
            var left = Switch.text("autoTimes").flatMap(Int.init) ?? .max
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                if left > 0, !engine.working, let i = engine.issues.first(where: { $0.alert.actions.contains(wanted) && ($0.show?.contains(own) ?? true) }) {
                    left -= 1
                    engine.perform(wanted, issueID: i.id)
                }
            }
        }
        // Tells what to do by a file in the test's folder, once for each word.
        if let own = Switch.text("supportDir"), Switch.isOn("obey") {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                let order = own + "/order"
                guard let w = try? String(contentsOfFile: order, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty else { return }
                try? "".write(toFile: order, atomically: false, encoding: .utf8)
                switch w {
                case "freeze": engine.freezer.freeze()
                case "thaw": engine.freezer.thaw()
                case "undo": if let c = engine.keeper.copies.last(where: { $0.agent != nil }) { engine.keeper.goBack(to: c) }
                case "clear": engine.say(nil)
                case "bait": engine.baiter.set(true) { engine.say($0) }
                case "no bait": engine.baiter.set(false) { engine.say($0) }
                case "keys":        // whether Command-A reaches the paste box, and so Command-V too
                    let w = ScamWindow()
                    w.show(with: "some words")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!
                        let box = NSApp.keyWindow?.firstResponder as? NSTextView
                        let took = NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false
                        engine.say("keys \(took) \(box?.selectedRange().length ?? -1)")
                        w.close()
                    }
                case "check": engine.checkForUpdates()
                case "quit": NSApp.terminate(nil)
                default: if w.hasPrefix("update ") { engine.update(to: String(w.dropFirst(7))) }
                }
            }
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in try? [engine.keeper.said, engine.message].compactMap { $0 }.joined(separator: "\n").write(toFile: own + "/said", atomically: true, encoding: .utf8) }
        }
        if let path = Switch.text("renderScam") {
            let paper = ScamPaper()
            paper.text = Switch.text("scamText") ?? ""
            Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in
                MainActor.assumeIsolated { render(ScamView(paper: paper).frame(width: 480, height: 520), to: path) }
            }
        }
        if let path = Switch.text("renderUndo") {
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { render(UndoView(keeper: engine.keeper).frame(width: 560, height: 420), to: path) }
            }
        }
        if let path = Switch.text("renderCheckup") {
            engine.inspector.look()
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
                guard let r = engine.inspector.report else { return }
                t.invalidate()
                MainActor.assumeIsolated { render(CheckupView(inspector: engine.inspector, scrolls: false).frame(width: 560), to: path) }
                try? r.summary.write(toFile: path + ".txt", atomically: true, encoding: .utf8)      // not the clipboard: it is the user's
            }
        }
        if let path = Switch.text("renderTimeline") {
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { render(TimelineView(chronicle: engine.chronicle).frame(width: 620, height: 460), to: path) }
            }
        }
        if let path = Switch.text("renderPanel") {
            var had = false
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                guard !had || engine.issues.isEmpty == false else { return }
                had = !engine.issues.isEmpty
                MainActor.assumeIsolated { render(PanelView(engine: engine), to: path + (had ? "-alert.png" : "-calm.png")) }
            }
        }
    }

    @MainActor private static func render(_ view: some View, to path: String) {
        let v = NSHostingView(rootView: view)
        v.appearance = NSAppearance(named: .darkAqua)
        v.frame = CGRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = v
        for _ in 0..<3 {        // the panel measures itself, and then has another height
            v.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            w.setContentSize(v.fittingSize)
        }
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "ctl" {
    exit(Door.knock(Array(CommandLine.arguments.dropFirst(2).prefix { $0 != "-supportDir" })))
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "gate" { exit(Gatekeeper.ask()) }

if let path = Switch.text("renderIcon") {
    MainActor.assumeIsolated {
        let r = ImageRenderer(content: AppIconView())
        if let i = r.cgImage {
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path))
        }
        // Both menu bar icons side by side, to look at.
        let menu = ImageRenderer(content: HStack(spacing: 6) {
            Image(nsImage: MenuBarIcon.image(trouble: false))
            Image(nsImage: MenuBarIcon.image(trouble: true))
        }.foregroundStyle(.white).padding(6).background(.black))
        menu.scale = CGFloat(max(2, UserDefaults.standard.integer(forKey: "menuScale")))
        if let i = menu.cgImage {
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path + ".menu.png"))
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
