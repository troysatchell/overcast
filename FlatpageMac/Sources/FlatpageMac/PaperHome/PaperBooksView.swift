import AppKit
import FlatpageCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Native PDFKit view tuned for calm paper reading with saved page restoration.
private struct PaperPDFReaderView: NSViewRepresentable {
    let url: URL
    let initialPageIndex: Int
    let onPageChanged: (Int) -> Void

    @MainActor
    final class Coordinator: NSObject {
        let onPageChanged: (Int) -> Void
        init(onPageChanged: @escaping (Int) -> Void) { self.onPageChanged = onPageChanged }

        @objc func pageDidChange(_ note: Notification) {
            guard let pdfView = note.object as? PDFView,
                  let doc = pdfView.document,
                  let page = pdfView.currentPage else { return }
            let idx = doc.index(for: page)
            onPageChanged(idx)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPageChanged: onPageChanged) }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = NSColor(calibratedRed: 0.945, green: 0.933, blue: 0.898, alpha: 1.0)
        if let doc = PDFDocument(url: url) {
            view.document = doc
            if initialPageIndex > 0, let page = doc.page(at: min(initialPageIndex, max(0, doc.pageCount - 1))) {
                view.go(to: page)
            }
        }
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.pageDidChange(_:)),
            name: .PDFViewPageChanged,
            object: view
        )
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url, let doc = PDFDocument(url: url) {
            nsView.document = doc
        }
    }
}

/// Built-in Paper Books & Articles Reader (EPUB, PDF, Markdown, TXT, Saved Web Articles) with Highlights & Margin Notes.
public struct PaperBooksView: View {
    @ObservedObject var store: LibraryAndNotesStore
    @Binding var selectedItemID: UUID?

    @State private var chapters: [LibraryChapter] = []
    @State private var chapterIndex: Int = 0
    @State private var fontSize: Double = 18
    @State private var useSerif: Bool = true
    @State private var showTypographyPopover: Bool = false
    @State private var showHighlightsDrawer: Bool = false
    @State private var showAddHighlightSheet: Bool = false
    @State private var draftQuote: String = ""
    @State private var draftMarginNote: String = ""
    @State private var libraryFilter: Int = 0 // 0 = Library, 1 = All Highlights

    private var paperBG: Color { Color(red: 0.955, green: 0.942, blue: 0.910) }
    private var ink: Color { Color(white: 0.13) }
    private var mutedInk: Color { Color(white: 0.44) }

    private var selectedItem: FlatpageLibraryItem? {
        guard let id = selectedItemID else { return nil }
        return store.libraryItems.first { $0.id == id }
    }

    public init(store: LibraryAndNotesStore, selectedItemID: Binding<UUID?>) {
        self.store = store
        self._selectedItemID = selectedItemID
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let item = selectedItem {
                readerHeader(for: item)
                Divider().overlay(Color.black.opacity(0.08))
                HStack(spacing: 0) {
                    readerContent(for: item)
                    if showHighlightsDrawer {
                        Divider().overlay(Color.black.opacity(0.08))
                        highlightsSidebar(for: item)
                            .frame(width: 280)
                    }
                }
            } else {
                libraryShelfView
            }
        }
        .background(paperBG)
        .onChange(of: selectedItemID) { _, _ in
            loadSelectedItem()
        }
        .onAppear {
            loadSelectedItem()
        }
        .sheet(isPresented: $showAddHighlightSheet) {
            addHighlightSheet
        }
    }

    // MARK: - Library Shelf

    private var libraryShelfView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Text("Reading Library")
                    .font(.system(size: 20, weight: .medium, design: .serif))
                    .foregroundStyle(ink)

                Picker("", selection: $libraryFilter) {
                    Text("Books & Articles").tag(0)
                    Text("All Highlights (\(store.highlights.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Spacer()

                Button {
                    importBookPanel()
                } label: {
                    Label("Import EPUB / PDF / MD", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(paperBG)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(ink))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)

            Divider().overlay(Color.black.opacity(0.08))

            if libraryFilter == 0 {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 18)], spacing: 18) {
                        ForEach(store.libraryItems) { item in
                            Button {
                                selectedItemID = item.id
                                HotkeyAndBrightnessController.performHapticClick()
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(item.kind.rawValue.uppercased())
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(mutedInk)
                                        Spacer()
                                        let hCount = store.highlights.filter { $0.libraryItemID == item.id }.count
                                        if hCount > 0 {
                                            Text("\(hCount) notes")
                                                .font(.system(size: 10))
                                                .foregroundStyle(mutedInk)
                                        }
                                    }
                                    Text(item.title)
                                        .font(.system(size: 16, weight: .medium, design: .serif))
                                        .foregroundStyle(ink)
                                        .lineLimit(2)
                                    Text(item.author.isEmpty ? "Local file" : item.author)
                                        .font(.system(size: 12))
                                        .foregroundStyle(mutedInk)
                                        .lineLimit(1)
                                    Spacer(minLength: 10)
                                    Text(item.kind == .pdf ? "Page \(item.lastPageIndex + 1)" : "Section \(item.lastChapterIndex + 1)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(mutedInk)
                                }
                                .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
                                .padding(16)
                                .background(Color(red: 0.975, green: 0.965, blue: 0.94))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.11), lineWidth: 1))
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.filePath)])
                                }
                                Button("Remove from Library", role: .destructive) {
                                    store.deleteFlatpageLibraryItem(item)
                                }
                            }
                        }
                    }
                    .padding(28)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if store.highlights.isEmpty {
                            Text("No highlights yet. Open any book and click Highlight to save a passage with margin notes.")
                                .font(.system(size: 14, design: .serif))
                                .foregroundStyle(mutedInk)
                                .padding(.top, 24)
                        }
                        ForEach(store.highlights) { h in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("\(h.itemTitle)\(h.chapterTitle.isEmpty ? "" : " · \(h.chapterTitle)")")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(mutedInk)
                                    Spacer()
                                    Button("Open Book") {
                                        selectedItemID = h.libraryItemID
                                    }
                                    .font(.system(size: 11))
                                    .buttonStyle(.plain)
                                }
                                Text("“\(h.quote)”")
                                    .font(.system(size: 15, design: .serif))
                                    .foregroundStyle(ink)
                                if !h.marginNote.isEmpty {
                                    Text(h.marginNote)
                                        .font(.system(size: 12.5).italic())
                                        .foregroundStyle(mutedInk)
                                        .padding(.leading, 10)
                                        .overlay(Rectangle().fill(Color.black.opacity(0.2)).frame(width: 2), alignment: .leading)
                                }
                            }
                            .padding(16)
                            .background(Color(red: 0.975, green: 0.965, blue: 0.94))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.1), lineWidth: 1))
                        }
                    }
                    .padding(28)
                }
            }
        }
    }

    // MARK: - Reader Header & Content

    private func readerHeader(for item: FlatpageLibraryItem) -> some View {
        HStack(spacing: 14) {
            Button {
                selectedItemID = nil
                HotkeyAndBrightnessController.performHapticClick()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Library")
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            Text(item.title)
                .font(.system(size: 14, weight: .semibold, design: .serif))
                .foregroundStyle(ink)
                .lineLimit(1)

            if item.kind != .pdf && !chapters.isEmpty {
                Menu {
                    ForEach(Array(chapters.enumerated()), id: \.offset) { idx, ch in
                        Button("\(idx + 1). \(ch.title)") {
                            chapterIndex = idx
                            store.updateReadingProgress(itemID: item.id, chapterIndex: idx)
                        }
                    }
                } label: {
                    Text("Section \(chapterIndex + 1) of \(chapters.count)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(mutedInk)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Spacer()

            Button {
                draftQuote = ""
                draftMarginNote = ""
                showAddHighlightSheet = true
            } label: {
                Label("Highlight", systemImage: "highlighter")
                    .font(.system(size: 12))
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            Button {
                showHighlightsDrawer.toggle()
            } label: {
                let count = store.highlights.filter { $0.libraryItemID == item.id }.count
                Label("Notes (\(count))", systemImage: "note.text")
                    .font(.system(size: 12))
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            Button {
                showTypographyPopover.toggle()
            } label: {
                Text("AA")
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.2), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showTypographyPopover) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Typography").font(.system(size: 12, weight: .semibold))
                    Picker("Font", selection: $useSerif) {
                        Text("Serif").tag(true)
                        Text("Sans").tag(false)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("Size \(Int(fontSize))pt").font(.system(size: 11))
                        Slider(value: $fontSize, in: 13...28, step: 1)
                    }
                }
                .padding(14)
                .frame(width: 220)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func readerContent(for item: FlatpageLibraryItem) -> some View {
        if item.kind == .pdf {
            PaperPDFReaderView(
                url: URL(fileURLWithPath: item.filePath),
                initialPageIndex: item.lastPageIndex
            ) { newPage in
                store.updateReadingProgress(itemID: item.id, pageIndex: newPage)
            }
        } else if chapters.indices.contains(chapterIndex) {
            let chapter = chapters[chapterIndex]
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("\(chapterIndex + 1)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(mutedInk)

                    Text(chapter.title)
                        .font(.system(size: fontSize + 10, weight: .medium, design: useSerif ? .serif : .default))
                        .foregroundStyle(ink)

                    ForEach(Array(chapter.plainText.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, para in
                        Text(para)
                            .font(.system(size: fontSize, weight: .regular, design: useSerif ? .serif : .default))
                            .lineSpacing(fontSize * 0.42)
                            .foregroundStyle(ink)
                            .textSelection(.enabled)
                    }

                    HStack {
                        if chapterIndex > 0 {
                            Button("← Previous Section") {
                                chapterIndex -= 1
                                store.updateReadingProgress(itemID: item.id, chapterIndex: chapterIndex)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ink)
                        }
                        Spacer()
                        if chapterIndex + 1 < chapters.count {
                            Button("Next Section →") {
                                chapterIndex += 1
                                store.updateReadingProgress(itemID: item.id, chapterIndex: chapterIndex)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ink)
                        }
                    }
                    .padding(.top, 28)
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, 44)
                .padding(.vertical, 36)
                .frame(maxWidth: .infinity)
            }
        } else {
            VStack {
                Text("Empty document").foregroundStyle(mutedInk)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func highlightsSidebar(for item: FlatpageLibraryItem) -> some View {
        let items = store.highlights.filter { $0.libraryItemID == item.id }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Highlights & Margin Notes")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer()
                Button("+ Add") {
                    draftQuote = ""
                    draftMarginNote = ""
                    showAddHighlightSheet = true
                }
                .font(.system(size: 11.5))
                .buttonStyle(.plain)
            }
            .padding(14)

            Divider().overlay(Color.black.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if items.isEmpty {
                        Text("Mark passages and attach margin notes here.")
                            .font(.system(size: 12))
                            .foregroundStyle(mutedInk)
                    }
                    ForEach(items) { h in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("“\(h.quote)”")
                                .font(.system(size: 12.5, design: .serif))
                                .foregroundStyle(ink)
                            if !h.marginNote.isEmpty {
                                Text(h.marginNote)
                                    .font(.system(size: 11.5).italic())
                                    .foregroundStyle(mutedInk)
                            }
                            HStack {
                                Text(h.chapterTitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(mutedInk)
                                Spacer()
                                Button("Delete") {
                                    store.deleteHighlight(h)
                                }
                                .font(.system(size: 10))
                                .foregroundStyle(mutedInk)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(10)
                        .background(Color(red: 0.975, green: 0.965, blue: 0.94))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.09), lineWidth: 1))
                    }
                }
                .padding(14)
            }
        }
        .background(Color(red: 0.94, green: 0.928, blue: 0.895))
    }

    private var addHighlightSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save Highlight & Margin Note")
                .font(.system(size: 15, weight: .semibold, design: .serif))
            Text("Passage").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
            TextEditor(text: $draftQuote)
                .font(.system(size: 13, design: .serif))
                .frame(height: 90)
                .border(Color.black.opacity(0.15))

            Text("Margin Note (optional)").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
            TextField("e.g. Read this one slowly", text: $draftMarginNote)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("Cancel") { showAddHighlightSheet = false }
                Button("Save Highlight") {
                    if let item = selectedItem {
                        let chTitle = chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].title : ""
                        store.addHighlight(item: item, chapterTitle: chTitle, quote: draftQuote, marginNote: draftMarginNote)
                        showHighlightsDrawer = true
                    }
                    showAddHighlightSheet = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func loadSelectedItem() {
        guard let item = selectedItem else {
            chapters = []
            return
        }
        chapters = store.loadChapters(for: item)
        chapterIndex = min(max(0, item.lastChapterIndex), max(0, chapters.count - 1))
    }

    private func importBookPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            UTType(filenameExtension: "epub") ?? .data,
            .pdf,
            UTType(filenameExtension: "md") ?? .plainText,
            .plainText
        ]
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let imported = store.importBook(from: url) {
                    selectedItemID = imported.id
                }
            }
        }
    }
}
