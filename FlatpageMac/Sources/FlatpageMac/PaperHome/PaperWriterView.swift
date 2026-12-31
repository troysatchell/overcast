import AppKit
import FlatpageCore
import SwiftUI

/// Distraction-free plain Markdown Writer backed by real `.md` files in `~/Documents/Flatpage/Notes/`.
public struct PaperWriterView: View {
    @ObservedObject var store: LibraryAndNotesStore
    @Binding var selectedNotePath: String?

    @State private var draftBody: String = ""
    @State private var fontSize: Double = 16
    @State private var useMonospace: Bool = false
    @State private var showSidebar: Bool = true
    @State private var newNoteTitle: String = ""
    @State private var showNewNotePrompt: Bool = false

    private var paperBG: Color { Color(red: 0.955, green: 0.942, blue: 0.910) }
    private var ink: Color { Color(white: 0.13) }
    private var mutedInk: Color { Color(white: 0.45) }

    private var activeNote: MarkdownNoteFile? {
        if let path = selectedNotePath, let found = store.notes.first(where: { $0.url.path == path }) {
            return found
        }
        return store.notes.first
    }

    public init(store: LibraryAndNotesStore, selectedNotePath: Binding<String?>) {
        self.store = store
        self._selectedNotePath = selectedNotePath
    }

    public var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                noteSidebar
                    .frame(width: 220)
                Divider().overlay(Color.black.opacity(0.08))
            }

            VStack(spacing: 0) {
                writerToolbar
                Divider().overlay(Color.black.opacity(0.08))

                if activeNote != nil {
                    TextEditor(text: $draftBody)
                        .font(.system(size: fontSize, weight: .regular, design: useMonospace ? .monospaced : .serif))
                        .foregroundStyle(ink)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 40)
                        .padding(.vertical, 28)
                        .frame(maxWidth: 740)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onChange(of: draftBody) { _, newVal in
                            guard var note = activeNote else { return }
                            note.body = newVal
                            store.saveNote(note)
                        }
                } else {
                    VStack(spacing: 12) {
                        Text("No notes yet")
                            .font(.system(size: 16, design: .serif))
                            .foregroundStyle(mutedInk)
                        Button("Create First Note") {
                            let created = store.createNote(title: "Untitled")
                            selectedNotePath = created.url.path
                            draftBody = created.body
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(paperBG)
        .onAppear { syncDraftFromActive() }
        .onChange(of: selectedNotePath) { _, _ in syncDraftFromActive() }
        .sheet(isPresented: $showNewNotePrompt) {
            VStack(alignment: .leading, spacing: 12) {
                Text("New Markdown Note").font(.system(size: 15, weight: .semibold, design: .serif))
                TextField("Title (saved as .md)", text: $newNoteTitle)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { showNewNotePrompt = false }
                    Button("Create") {
                        let created = store.createNote(title: newNoteTitle)
                        selectedNotePath = created.url.path
                        draftBody = created.body
                        newNoteTitle = ""
                        showNewNotePrompt = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 340)
        }
    }

    private var noteSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Notes (.md)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(mutedInk)
                Spacer()
                Button {
                    showNewNotePrompt = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(ink)
                }
                .buttonStyle(.plain)
            }
            .padding(14)

            Divider().overlay(Color.black.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(store.notes) { note in
                        let isSelected = activeNote?.url == note.url
                        Button {
                            selectedNotePath = note.url.path
                            draftBody = note.body
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(note.title)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular, design: .serif))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                Text("\(note.wordCount) words")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(mutedInk)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isSelected ? Color.black.opacity(0.07) : Color.clear)
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Reveal .md in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([note.url])
                            }
                            Button("Delete Note", role: .destructive) {
                                store.deleteNote(note)
                                syncDraftFromActive()
                            }
                        }
                    }
                }
                .padding(8)
            }
        }
        .background(Color(red: 0.938, green: 0.925, blue: 0.892))
    }

    private var writerToolbar: some View {
        HStack(spacing: 14) {
            Button {
                showSidebar.toggle()
            } label: {
                Image(systemName: "sidebar.left")
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            if let note = activeNote {
                Text("\(note.title).md")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(ink)
            }

            Spacer()

            let words = draftBody.split { $0.isWhitespace || $0.isNewline }.count
            Text("\(words) words")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(mutedInk)

            Button(useMonospace ? "Mono" : "Serif") {
                useMonospace.toggle()
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(ink)
            .buttonStyle(.plain)

            Button("A−") { fontSize = max(12, fontSize - 1) }
                .font(.system(size: 11.5)).foregroundStyle(ink).buttonStyle(.plain)
            Button("A+") { fontSize = min(26, fontSize + 1) }
                .font(.system(size: 11.5)).foregroundStyle(ink).buttonStyle(.plain)

            if let note = activeNote {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([note.url])
                } label: {
                    Image(systemName: "folder")
                        .foregroundStyle(mutedInk)
                }
                .buttonStyle(.plain)
                .help("Reveal Markdown file in Finder")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func syncDraftFromActive() {
        if let note = activeNote {
            selectedNotePath = note.url.path
            draftBody = note.body
        }
    }
}
