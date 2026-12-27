import AppKit
import LurchCore
import SwiftUI

/// The steps after Show Me. It stays above Chrome until it is closed or the matter is put right, and never takes the
/// keyboard, so what is copied here can be pasted there at once.
final class GuideWindow {
    private final class Sheet: NSPanel { override var canBecomeKey: Bool { false } }
    /// The first click counts, though the window is never the active one.
    private final class Host: NSHostingView<GuideView> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
    private var window: NSPanel?
    private var id: String?

    func show(_ g: Scams.Guide, for id: String) {
        window?.close()
        let host = Host(rootView: GuideView(guide: g) { [weak self] in self?.close(for: id) })
        let w = Sheet(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.contentView = host
        w.isReleasedWhenClosed = false
        w.hidesOnDeactivate = false
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isMovableByWindowBackground = true
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.title = "Show Me"
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let f = screen?.visibleFrame { w.setFrameTopLeftPoint(NSPoint(x: f.maxX - w.frame.width - 16, y: f.maxY - 16)) }
        w.orderFrontRegardless()
        (window, self.id) = (w, id)
    }

    func close(for id: String) {
        guard id == self.id else { return }
        window?.close()
        (window, self.id) = (nil, nil)
    }
}

struct GuideView: View {
    let guide: Scams.Guide
    let close: () -> Void
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(guide.title).fontWeight(.semibold)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").foregroundStyle(Style.faint) }.buttonStyle(.plain).accessibilityLabel("Close")
            }
            ForEach(Array(guide.steps.enumerated()), id: \.offset) { n, s in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(n + 1).").foregroundStyle(Style.faint).monospacedDigit()
                    Text(s)
                }
                .font(.callout)
            }
            if let a = guide.address {
                HStack {
                    Text(a).font(.caption.monospaced()).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    Button(isCopied ? "Copied" : "Copy Address") {
                        NSPasteboard.general.clearContents()
                        isCopied = NSPasteboard.general.setString(a, forType: .string)
                    }
                    .controlSize(.small)
                }
                .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 8))
                .background(Style.slab, in: RoundedRectangle(cornerRadius: 6))
            }
            if let w = guide.way { Text("Or go there yourself: \(w).").font(.caption).foregroundStyle(Style.faint) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 360)
        .foregroundStyle(Style.text)
        .background(Style.soil, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Style.line))
        .environment(\.colorScheme, .dark)
    }
}
