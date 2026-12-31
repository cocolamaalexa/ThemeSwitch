import SwiftUI
import AppKit

struct NamePrompt: View {
    let title: String
    var initial: String = ""
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(title: String, initial: String = "", onSave: @escaping (String) -> Void) {
        self.title = title; self.initial = initial; self.onSave = onSave
        _name = State(initialValue: initial)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                .onSubmit { if !name.isEmpty { onSave(name); dismiss() } }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { if !name.isEmpty { onSave(name); dismiss() } }
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(width: 320)
    }
}

struct ContentView: View {
    @EnvironmentObject var store: LookStore
    @State private var showSavePrompt = false
    @State private var renameTarget: SavedLook?
    @State private var deleteTarget: SavedLook?

    var body: some View {
        HStack(spacing: 0) {
            if store.looks.isEmpty {
                EmptyStateView(onSave: { showSavePrompt = true })
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 16)], spacing: 16) {
                        ForEach(store.looks) { look in
                            LookCard(look: look, isSelected: store.selectedID == look.id,
                                     isApplied: store.appliedID == look.id)
                                .onTapGesture { store.selectedID = look.id }
                        }
                    }
                    .padding(20)
                }
                .frame(minWidth: 420, maxWidth: .infinity)
            }
            Divider()
            if let look = store.looks.first(where: { $0.id == store.selectedID }) {
                DetailView(look: look,
                           onRename: { renameTarget = look },
                           onDelete: { deleteTarget = look })
                    .frame(width: 380)
            } else if !store.looks.isEmpty {
                ContentUnavailableView("Select a look", systemImage: "photo.on.rectangle",
                                       description: Text("Pick a card to see its details."))
                    .frame(width: 380)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .navigationTitle("ThemeSwitch")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showSavePrompt = true } label: { Image(systemName: "plus") }
                    .help("Save Current Look")
            }
            ToolbarItem {
                Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .help("Undo")
                    .disabled(!store.hasBackup)
            }
        }
        .sheet(isPresented: $showSavePrompt) {
            NamePrompt(title: "Save current look") { store.saveCurrentLook(named: $0) }
        }
        .sheet(item: $renameTarget) { look in
            NamePrompt(title: "Rename look", initial: look.name) { store.rename(look, to: $0) }
        }
        .alert("Delete \(deleteTarget?.name ?? "")?", isPresented: Binding(
            get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("Delete", role: .destructive) { if let t = deleteTarget { store.delete(t) }; deleteTarget = nil }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        }
    }
}
struct LookCard: View {
    @EnvironmentObject var store: LookStore
    let look: SavedLook
    let isSelected: Bool
    let isApplied: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                if let url = store.previewURL(for: look), let img = NSImage(contentsOf: url) {
                    Image(nsImage: img).resizable().aspectRatio(16/10, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    RoundedRectangle(cornerRadius: 12).fill(.quaternary)
                        .aspectRatio(16/10, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                }
                if isApplied {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .padding(6)
                }
            }
            Text(look.name).font(.headline).lineLimit(1)
            HStack(spacing: 6) {
                ColorDot(color: Color(nsColor: store.accentSwatch(for: look)))
                ColorDot(color: Color(nsColor: store.highlightSwatch(for: look)))
                ColorDot(color: Color(nsColor: store.iconTintSwatch(for: look)))
                Spacer()
            }
        }
        .padding(12)
        .background {
            if #available(macOS 26, *) {
                RoundedRectangle(cornerRadius: 16).fill(.clear)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 16))
            } else {
                RoundedRectangle(cornerRadius: 16).fill(.quaternary.opacity(0.35))
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct ColorDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 14, height: 14)
            .overlay(Circle().stroke(.quaternary, lineWidth: 1))
    }
}

struct EmptyStateView: View {
    let onSave: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("No looks yet", systemImage: "photo.on.rectangle")
        } description: {
            Text("Save your current wallpaper and colours to create your first look.")
        } actions: {
            Button("Save Current Look", action: onSave).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DetailView: View {
    @EnvironmentObject var store: LookStore
    let look: SavedLook
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(look.name).font(.title2.bold()).lineLimit(2)
                        Spacer()
                        if store.appliedID == look.id {
                            Label("Applied", systemImage: "checkmark.circle.fill")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if let url = store.previewURL(for: look), let img = NSImage(contentsOf: url) {
                        Image(nsImage: img).resizable().aspectRatio(16/10, contentMode: .fill)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        RoundedRectangle(cornerRadius: 12).fill(.quaternary)
                            .frame(height: 180)
                            .overlay(Label("No preview", systemImage: "photo"))
                    }
                    SwatchRow(title: "Accent",
                              color: Color(nsColor: store.accentSwatch(for: look)),
                              name: store.accentPlainName(for: look))
                    SwatchRow(title: "Highlight",
                              color: Color(nsColor: store.highlightSwatch(for: look)),
                              name: store.highlightPlainName(for: look))
                    SwatchRow(title: "Icon style",
                              color: Color(nsColor: store.iconTintSwatch(for: look)),
                              name: store.iconLabel(for: look))
                    SwatchRow(title: "Icon colour",
                              color: Color(nsColor: store.iconTintSwatch(for: look)),
                              name: store.iconTintLabel(for: look))
                    if !store.statusMessage.isEmpty {
                        Text(store.statusMessage).foregroundStyle(.secondary).font(.callout)
                    }
                }.padding(20)
            }
            Divider()
            HStack(spacing: 12) {
                Button("Load") { store.load(look) }.buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                Menu {
                    Button("Rename…", action: onRename)
                    Button("Delete", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 36)
            }.padding(16)
        }
    }
}

struct SwatchRow: View {
    let title: String
    let color: Color
    let name: String
    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(color).frame(width: 22, height: 22)
                .overlay(Circle().stroke(.quaternary, lineWidth: 1))
            Text(title).font(.callout).foregroundStyle(.secondary)
            Spacer()
            Text(name).font(.callout)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct MenuBarView: View {
    @EnvironmentObject var store: LookStore
    var body: some View {
        if store.looks.isEmpty {
            Text("No saved looks yet")
        } else {
            ForEach(store.looks) { look in
                Button { store.load(look) } label: {
                    HStack(spacing: 8) {
                        if let url = store.previewURL(for: look), let img = NSImage(contentsOf: url) {
                            Image(nsImage: img).resizable().scaledToFill()
                                .frame(width: 24, height: 24)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        Text(look.name)
                        if store.appliedID == look.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }
        Divider()
        if store.hasBackup {
            Button("Undo") { store.undo() }
            Divider()
        }
        Button("Open main window") { NSApp.keyWindow?.makeKeyAndOrderFront(nil) }
    }
}

