import FlatpageCore
import Foundation

public struct IOSMarkdownNote: Identifiable, Equatable {
    public var id: String { url.path }
    public let url: URL
    public var title: String
    public var body: String
    public var modifiedAt: Date
}

/// iOS local-first Documents storage (visible in iOS Files app) for Books, Articles, Highlights, Markdown Notes & Ink Notebooks.
@MainActor
public final class IOSLibraryStore: ObservableObject {
    private struct Metadata: Codable {
        var config: OpticalConfig
        var isEnabled: Bool
        var libraryItems: [FlatpageLibraryItem]
        var highlights: [HighlightNote]
    }

    @Published public var isEnabled: Bool = true { didSet { saveMetadata() } }
    @Published public var config: OpticalConfig = OpticalConfig.preset(.cartaDay) { didSet { saveMetadata() } }
    @Published public private(set) var libraryItems: [FlatpageLibraryItem] = []
    @Published public private(set) var highlights: [HighlightNote] = []
    @Published public private(set) var notes: [IOSMarkdownNote] = []
    @Published public private(set) var notebooks: [InkNotebook] = []

    private let docsDir: URL
    private let notesDir: URL
    private let booksDir: URL
    private let notebooksDir: URL
    private let metadataURL: URL

    public init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.docsDir = base
        self.notesDir = base.appendingPathComponent("Notes", isDirectory: true)
        self.booksDir = base.appendingPathComponent("Books", isDirectory: true)
        self.notebooksDir = base.appendingPathComponent("Notebooks", isDirectory: true)
        self.metadataURL = base.appendingPathComponent("flatpage_ios_metadata.json")

        for dir in [notesDir, booksDir, notebooksDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        load()
        seedIfNeeded()
    }

    public func selectPreset(_ preset: PaperPresetID) {
        let prevBrightness = config.softwareBrightness
        var next = OpticalConfig.preset(preset)
        next.softwareBrightness = prevBrightness
        config = next
        isEnabled = true
    }

    public func importFile(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        let kind: LibraryItemKind
        switch ext {
        case "pdf": kind = .pdf
        case "epub": kind = .epub
        case "md", "markdown": kind = .markdown
        default: kind = .text
        }

        let dest = booksDir.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: url, to: dest)

        let item = FlatpageLibraryItem(
            title: dest.deletingPathExtension().lastPathComponent,
            author: ext.uppercased(),
            kind: kind,
            filePath: dest.path
        )
        libraryItems.removeAll { $0.filePath == dest.path }
        libraryItems.insert(item, at: 0)
        saveMetadata()
    }

    public func fetchAndSaveArticle(urlString: String) async throws -> FlatpageLibraryItem {
        var cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURL.contains("://") { cleanURL = "https://\(cleanURL)" }
        guard let url = URL(string: cleanURL) else {
            throw URLError(.badURL)
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let title = Self.extractTitle(from: html) ?? (url.host ?? "Saved Article")
        let cleanText = ReaderTextCleaner.htmlToPlainParagraphs(html)

        let safe = title.replacingOccurrences(of: "/", with: "-").prefix(64)
        let dest = booksDir.appendingPathComponent("\(safe)-\(Int(Date().timeIntervalSince1970)).md")
        try "# \(title)\n\n\(cleanText)".write(to: dest, atomically: true, encoding: .utf8)

        let item = FlatpageLibraryItem(title: title, author: url.host ?? "Web", kind: .article, filePath: dest.path, sourceURL: cleanURL)
        libraryItems.insert(item, at: 0)
        saveMetadata()
        return item
    }

    public func readText(for item: FlatpageLibraryItem) -> String {
        let url = URL(fileURLWithPath: item.filePath)
        if item.kind == .epub {
            return "EPUB imported at \(url.lastPathComponent). Export or sync chapters via Flatpage Mac or open as PDF/Markdown for full chapter paging."
        }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    public func addHighlight(item: FlatpageLibraryItem, quote: String, note: String) {
        let q = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        highlights.insert(HighlightNote(libraryItemID: item.id, itemTitle: item.title, quote: q, marginNote: note), at: 0)
        saveMetadata()
    }

    // MARK: - Notes & Notebooks

    public func createNote(title: String) -> IOSMarkdownNote {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = clean.isEmpty ? "Note \(notes.count + 1)" : clean
        let url = notesDir.appendingPathComponent("\(name.replacingOccurrences(of: "/", with: "-")).md")
        let body = "# \(name)\n\n"
        try? body.write(to: url, atomically: true, encoding: .utf8)
        reloadNotes()
        return notes.first { $0.url == url } ?? IOSMarkdownNote(url: url, title: name, body: body, modifiedAt: Date())
    }

    public func saveNote(_ note: IOSMarkdownNote) {
        try? note.body.write(to: note.url, atomically: true, encoding: .utf8)
        if let idx = notes.firstIndex(where: { $0.url == note.url }) {
            notes[idx].body = note.body
            notes[idx].modifiedAt = Date()
        }
    }

    public func saveNotebook(_ nb: InkNotebook) {
        var copy = nb
        copy.updatedAt = Date()
        let url = notebooksDir.appendingPathComponent("\(copy.id.uuidString).json")
        if let data = try? JSONEncoder().encode(copy) {
            try? data.write(to: url, options: .atomic)
        }
        if let idx = notebooks.firstIndex(where: { $0.id == copy.id }) {
            notebooks[idx] = copy
        } else {
            notebooks.insert(copy, at: 0)
        }
    }

    private func reloadNotes() {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: notesDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        notes = urls.filter { $0.pathExtension.lowercased() == "md" }.compactMap { u in
            guard let body = try? String(contentsOf: u, encoding: .utf8) else { return nil }
            let mod = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return IOSMarkdownNote(url: u, title: u.deletingPathExtension().lastPathComponent, body: body, modifiedAt: mod)
        }.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    private func reloadNotebooks() {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: notebooksDir, includingPropertiesForKeys: nil) else { return }
        notebooks = urls.filter { $0.pathExtension == "json" }.compactMap { u in
            guard let d = try? Data(contentsOf: u) else { return nil }
            return try? JSONDecoder().decode(InkNotebook.self, from: d)
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func saveMetadata() {
        let m = Metadata(config: config, isEnabled: isEnabled, libraryItems: libraryItems, highlights: highlights)
        if let data = try? JSONEncoder().encode(m) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    private func load() {
        if let data = try? Data(contentsOf: metadataURL),
           let m = try? JSONDecoder().decode(Metadata.self, from: data) {
            config = m.config
            isEnabled = m.isEnabled
            libraryItems = m.libraryItems
            highlights = m.highlights
        }
        reloadNotes()
        reloadNotebooks()
    }

    private func seedIfNeeded() {
        if libraryItems.isEmpty {
            let url = booksDir.appendingPathComponent("Walden — Solitude.md")
            let sample = """
            # Solitude

            This is a delicious evening, when the whole body is one sense, and imbibes delight through every pore.

            Sympathy with the fluttering alder and poplar leaves almost takes away my breath; yet, like the lake, my serenity is rippled but not ruffled.
            """
            try? sample.write(to: url, atomically: true, encoding: .utf8)
            libraryItems = [FlatpageLibraryItem(title: "Walden — Solitude", author: "Henry David Thoreau", kind: .markdown, filePath: url.path)]
            saveMetadata()
        }
        if notes.isEmpty {
            _ = createNote(title: "Reading Notes")
        }
        if notebooks.isEmpty {
            saveNotebook(InkNotebook(title: "Pocket Sketchbook", template: .dotGrid))
        }
    }

    private static func extractTitle(from html: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "(?is)<title[^>]*>(.*?)</title>"),
              let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else { return nil }
        let t = ReaderTextCleaner.htmlToPlainParagraphs(String(html[r])).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
