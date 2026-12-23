import AppKit
import LurchCore
import SwiftUI

final class ScamWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let paper = ScamPaper()
    func show(with text: String = "") {
        if !text.isEmpty { paper.text = text }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Is This a Scam?"
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 400, height: 420)
            w.contentView = NSHostingView(rootView: ScamView(paper: paper))
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("Scam")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }
    func windowWillClose(_ n: Notification) { paper.text = "" }
}

/// The message, only for as long as the window is open. It is never written down.
final class ScamPaper: ObservableObject {
    @Published var text = "" { didSet { if text != oldValue { read() } } }
    @Published private(set) var verdict: Scams.Verdict?
    private var turn = 0

    private func read() {
        turn += 1
        let mine = turn, t = text
        guard !t.isEmpty else { verdict = nil; return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
            guard DispatchQueue.main.sync(execute: { self.turn == mine }) else { return }
            let v = Scams.message(t, home: NSHomeDirectory())
            DispatchQueue.main.async { if self.turn == mine { self.verdict = v } }
        }
    }
}

struct ScamView: View {
    @ObservedObject var paper: ScamPaper
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $paper.text).focused($isTyping).onAppear { isTyping = true }.font(.body).scrollContentBackground(.hidden).padding(8)
                    .accessibilityLabel("The message to check")
                if paper.text.isEmpty {
                    Text("Paste a message, email or link here.").foregroundStyle(Style.faint).padding(EdgeInsets(top: 8, leading: 13, bottom: 0, trailing: 0)).allowsHitTesting(false)
                }
            }
            .background(Style.slab, in: RoundedRectangle(cornerRadius: 6))
            .frame(minHeight: 120, idealHeight: 170, maxHeight: 200)
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 8, trailing: 16))
            HStack {
                Spacer()
                if !paper.text.isEmpty { Button("Clear") { paper.text = "" } }
                PasteButton(payloadType: String.self) { s in DispatchQueue.main.async { paper.text = s.first ?? "" } }
            }
            .controlSize(.small).padding(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
            ScrollView {
                if let v = paper.verdict {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(v.title).font(.title2).fontWeight(.semibold).foregroundStyle(v.isBad ? Style.blood : Style.text)
                        ForEach(Array(v.signs.enumerated()), id: \.offset) { _, s in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).fontWeight(.semibold)
                                Text(s.line).font(.callout).foregroundStyle(Style.faint)
                            }
                        }
                        Text(v.advice).font(.callout).padding(.top, 2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 0, leading: 20, bottom: 16, trailing: 20))
                }
            }
            .frame(maxHeight: .infinity)
            Rectangle().fill(Style.line).frame(height: 1)
            Text("Checked on this Mac and not kept or sent. He knows the common tricks, in English.")
                .font(.caption).foregroundStyle(Style.faint).multilineTextAlignment(.center).padding(8)
        }
        .foregroundStyle(Style.text)
        .background(Style.soil)
        .environment(\.colorScheme, .dark)
    }
}
