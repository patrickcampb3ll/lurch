import AppKit
import LurchCore
import SwiftUI

final class UndoWindow {
    private var window: NSWindow?
    func show(_ k: Keeper) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Undo What an Agent Did"
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 460, height: 320)
            w.contentView = NSHostingView(rootView: UndoView(keeper: k))
            w.center()
            w.setFrameAutosaveName("Undo")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct UndoView: View {
    @ObservedObject var keeper: Keeper
    @AppStorage("copies") private var isOn = false
    @State private var asked: String?
    @State private var changes = ""

    var body: some View {
        let projects = Dictionary(grouping: keeper.copies, by: \.folder).sorted { ($0.value.map(\.at).max() ?? .distantPast) > ($1.value.map(\.at).max() ?? .distantPast) }
        VStack(spacing: 0) {
            Toggle("Copy a project when an agent starts working in it", isOn: $isOn).toggleStyle(.switch).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .onChange(of: isOn) { if $0 { keeper.askForFolders() } }
            Rectangle().fill(Style.line).frame(height: 1)
            if let s = keeper.said { Text(s).font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(EdgeInsets(top: 12, leading: 16, bottom: 0, trailing: 16)) }
            if projects.isEmpty {
                Text(isOn ? "No copies yet. The first is made when an agent works in a folder with a Git project." : "Turn this on to be able to go back. macOS then asks about your Documents and Desktop folders, because projects are often there.")
                    .foregroundStyle(Style.faint).multilineTextAlignment(.center).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(projects, id: \.key) { folder, list in
                            Text((folder as NSString).lastPathComponent).font(.headline).help(folder).padding(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))
                            ForEach(list.sorted { $0.at > $1.at }) { row($0) }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            ForEach(keeper.trouble.sorted { $0.key < $1.key }, id: \.key) { folder, why in
                Text("\((folder as NSString).lastPathComponent) wasn't copied. \(why)").font(.caption).foregroundStyle(Style.blood).padding(.horizontal, 12).padding(.bottom, 6)
            }
            Rectangle().fill(Style.line).frame(height: 1)
            Text("Five copies of each project, for a week, on this Mac only. They take little room, and hold everything in the folder, also keys.")
                .font(.caption).foregroundStyle(Style.faint).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(8)
        }
        .foregroundStyle(Style.text)
        .background(Style.soil)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func row(_ c: Copies.Copy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.at, format: .dateTime.weekday().day().month().hour().minute())
                    Text(c.agent.map { "While \($0) was working" } ?? "Right before you went back").font(.caption).foregroundStyle(Style.faint)
                }
                Spacer()
                if keeper.working == c.id { ProgressView().controlSize(.small) }
                else if asked != c.id {
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: keeper.place(c))]) }
                    Button("Go Back…") { asked = c.id; changes = "Looking at what changed…"; keeper.changes(since: c) { if asked == c.id { changes = $0 } } }.disabled(keeper.working != nil)
                }
            }
            if asked == c.id, keeper.working == nil {
                Text("\(changes) Going back also undoes what you changed there yourself. How it is now is copied first, so you can return to it.")
                    .font(.callout).foregroundStyle(Style.faint).fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); Button("Cancel") { asked = nil }; Button("Go Back") { asked = nil; keeper.goBack(to: c) } }
            }
        }
        .controlSize(.small)
        .padding(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
}
