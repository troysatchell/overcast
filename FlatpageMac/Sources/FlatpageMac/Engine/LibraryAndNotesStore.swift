import AppKit
import FlatpageCore
import Foundation

public struct MarkdownNoteFile: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public var title: String
    public var body: String
    public var modifiedAt: Date

    public var wordCount: Int {
        body.split { $0.isWhitespace || $0.isNewline }.count
    }
}

public enum UniversalSearchResultKind: String, Sendable {
    case macApp = "App"
    case note = "Note"
    case book = "Book"
    case article = "Article"
    case highlight = "Highlight"
    case bookmark = "Web"
}

public struct UniversalSearchResult: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: UniversalSearchResultKind
    public let title: String
    public let snippet: String
    public let payloadID: String // path, UUID string, or URL
}

/// Manages local user-owned files in `~/Documents/Flatpage/`:
/// Markdown notes (real `.md` files), Books (EPUB/PDF/MD/TXT), Saved Articles, Highlights, Ink Notebooks & Bookmarks.
@MainActor
public final class LibraryAndNotesStore: ObservableObject {
    private struct MetadataBlob: Codable {
        var libraryItems: [FlatpageLibraryItem]
        var highlights: [HighlightNote]
        var bookmarks: [SavedBookmark]
    }

    @Published public private(set) var libraryItems: [FlatpageLibraryItem] = []
    @Published public private(set) var highlights: [HighlightNote] = []
    @Published public private(set) var notes: [MarkdownNoteFile] = []
    @Published public private(set) var notebooks: [InkNotebook] = []
    @Published public var bookmarks: [SavedBookmark] = SavedBookmark.defaultWebApps

    public let rootDir: URL
    public let notesDir: URL
    public let booksDir: URL
    public let articlesDir: URL
    public let notebooksDir: URL
    public let galleryDir: URL
    private let metadataURL: URL
    private var cachedInstalledApps: [(name: String, path: String)] = []

    public init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
        self.rootDir = docs.appendingPathComponent("Overcast", isDirectory: true)
        self.notesDir = rootDir.appendingPathComponent("Notes", isDirectory: true)
        self.booksDir = rootDir.appendingPathComponent("Books", isDirectory: true)
        self.articlesDir = rootDir.appendingPathComponent("Articles", isDirectory: true)
        self.notebooksDir = rootDir.appendingPathComponent("Notebooks", isDirectory: true)
        self.galleryDir = rootDir.appendingPathComponent("Gallery", isDirectory: true)
        self.metadataURL = rootDir.appendingPathComponent("metadata.json")

        ensureDirectories()
        loadAll()
        seedWelcomeContentIfEmpty()
        refreshInstalledApps()
    }

    private func ensureDirectories() {
        let fm = FileManager.default
        for dir in [rootDir, notesDir, booksDir, articlesDir, notebooksDir, galleryDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    public func loadAll() {
        if let data = try? Data(contentsOf: metadataURL),
           let blob = try? JSONDecoder().decode(MetadataBlob.self, from: data) {
            libraryItems = blob.libraryItems
            highlights = blob.highlights
            bookmarks = blob.bookmarks.isEmpty ? SavedBookmark.defaultWebApps : blob.bookmarks
        }
        reloadNotesFromDisk()
        reloadNotebooksFromDisk()
    }

    public func saveMetadata() {
        let blob = MetadataBlob(libraryItems: libraryItems, highlights: highlights, bookmarks: bookmarks)
        if let data = try? JSONEncoder().encode(blob) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    // MARK: - Markdown Notes (Real .md files on disk!)

    public func reloadNotesFromDisk() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: notesDir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            notes = []
            return
        }
        notes = urls
            .filter { $0.pathExtension.lowercased() == "md" || $0.pathExtension.lowercased() == "txt" }
            .compactMap { url -> MarkdownNoteFile? in
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                let title = url.deletingPathExtension().lastPathComponent
                return MarkdownNoteFile(url: url, title: title, body: text, modifiedAt: mod)
            }
            .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    @discardableResult
    public func createNote(title: String? = nil, initialBody: String? = nil) -> MarkdownNoteFile {
        let rawTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Note \(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "."))"
        let safeName = rawTitle.replacingOccurrences(of: "/", with: "-")
        var url = notesDir.appendingPathComponent("\(safeName).md")
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = notesDir.appendingPathComponent("\(safeName) \(suffix).md")
            suffix += 1
        }
        let body = initialBody ?? "# \(rawTitle)\n\n"
        try? body.write(to: url, atomically: true, encoding: .utf8)
        reloadNotesFromDisk()
        return notes.first(where: { $0.url == url }) ?? MarkdownNoteFile(url: url, title: safeName, body: body, modifiedAt: Date())
    }

    public func saveNote(_ note: MarkdownNoteFile) {
        try? note.body.write(to: note.url, atomically: true, encoding: .utf8)
        if let idx = notes.firstIndex(where: { $0.url == note.url }) {
            notes[idx].body = note.body
            notes[idx].modifiedAt = Date()
        }
    }

    public func deleteNote(_ note: MarkdownNoteFile) {
        try? FileManager.default.removeItem(at: note.url)
        notes.removeAll { $0.url == note.url }
    }

    // MARK: - Books, Articles & EPUB Import

    @discardableResult
    public func importBook(from sourceURL: URL) -> FlatpageLibraryItem? {
        let ext = sourceURL.pathExtension.lowercased()
        let kind: LibraryItemKind
        switch ext {
        case "epub": kind = .epub
        case "pdf": kind = .pdf
        case "md", "markdown": kind = .markdown
        case "txt": kind = .text
        default: return nil
        }

        let destURL = booksDir.appendingPathComponent(sourceURL.lastPathComponent)
        if sourceURL.standardizedFileURL != destURL.standardizedFileURL {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try? FileManager.default.removeItem(at: destURL)
            }
            try? FileManager.default.copyItem(at: sourceURL, to: destURL)
        }

        let title = destURL.deletingPathExtension().lastPathComponent
        let item = FlatpageLibraryItem(title: title, author: "", kind: kind, filePath: destURL.path)
        libraryItems.removeAll { $0.filePath == destURL.path }
        libraryItems.insert(item, at: 0)
        saveMetadata()
        return item
    }

    @discardableResult
    public func saveArticleToLibrary(title: String, sourceURL: String, cleanText: String) -> FlatpageLibraryItem {
        let safeTitle = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .prefix(80)
        let filename = "\(safeTitle.isEmpty ? "Saved Article" : String(safeTitle))-\(Int(Date().timeIntervalSince1970)).md"
        let url = articlesDir.appendingPathComponent(filename)
        let markdown = "# \(title)\n\n> Source: \(sourceURL)\n\n\(cleanText)\n"
        try? markdown.write(to: url, atomically: true, encoding: .utf8)

        let host = URL(string: sourceURL)?.host ?? "Web"
        let item = FlatpageLibraryItem(title: title.isEmpty ? host : title, author: host, kind: .article, filePath: url.path, sourceURL: sourceURL)
        libraryItems.insert(item, at: 0)
        saveMetadata()
        return item
    }

    public func updateReadingProgress(itemID: UUID, chapterIndex: Int? = nil, scrollFraction: Double? = nil, pageIndex: Int? = nil) {
        guard let idx = libraryItems.firstIndex(where: { $0.id == itemID }) else { return }
        if let chapterIndex { libraryItems[idx].lastChapterIndex = chapterIndex }
        if let scrollFraction { libraryItems[idx].lastScrollFraction = scrollFraction }
        if let pageIndex { libraryItems[idx].lastPageIndex = pageIndex }
        libraryItems[idx].lastOpenedAt = Date()
        saveMetadata()
    }

    public func deleteFlatpageLibraryItem(_ item: FlatpageLibraryItem) {
        libraryItems.removeAll { $0.id == item.id }
        highlights.removeAll { $0.libraryItemID == item.id }
        saveMetadata()
    }

    public func addHighlight(item: FlatpageLibraryItem, chapterTitle: String, quote: String, marginNote: String) {
        let trimmed = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let h = HighlightNote(
            libraryItemID: item.id,
            itemTitle: item.title,
            chapterTitle: chapterTitle,
            quote: trimmed,
            marginNote: marginNote.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        highlights.insert(h, at: 0)
        saveMetadata()
    }

    public func deleteHighlight(_ highlight: HighlightNote) {
        highlights.removeAll { $0.id == highlight.id }
        saveMetadata()
    }

    /// Loads readable chapters for `.epub`, `.md`, `.txt`, and `.article` library items.
    public func loadChapters(for item: FlatpageLibraryItem) -> [LibraryChapter] {
        let url = URL(fileURLWithPath: item.filePath)
        switch item.kind {
        case .epub:
            return EPUBReaderParser.extractChapters(from: url)
        case .markdown, .text, .article:
            let content = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            return Self.splitMarkdownIntoChapters(content, fallbackTitle: item.title)
        case .pdf:
            return []
        }
    }

    private static func splitMarkdownIntoChapters(_ text: String, fallbackTitle: String) -> [LibraryChapter] {
        let lines = text.components(separatedBy: .newlines)
        var chapters: [LibraryChapter] = []
        var currentTitle = fallbackTitle
        var buffer: [String] = []

        for line in lines {
            if line.hasPrefix("## ") || (line.hasPrefix("# ") && !buffer.isEmpty) {
                let body = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty {
                    chapters.append(LibraryChapter(title: currentTitle, plainText: body))
                }
                currentTitle = line.replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                buffer = []
            } else {
                buffer.append(line)
            }
        }
        let trailing = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trailing.isEmpty || chapters.isEmpty {
            chapters.append(LibraryChapter(title: currentTitle, plainText: trailing))
        }
        return chapters
    }

    // MARK: - Ink Notebooks

    public func reloadNotebooksFromDisk() {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: notebooksDir, includingPropertiesForKeys: nil) else {
            notebooks = []
            return
        }
        notebooks = urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url -> InkNotebook? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(InkNotebook.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    @discardableResult
    public func createNotebook(title: String = "Untitled Notebook", template: PaperPageTemplate = .dotGrid) -> InkNotebook {
        let nb = InkNotebook(title: title, template: template)
        saveNotebook(nb)
        return nb
    }

    public func saveNotebook(_ notebook: InkNotebook) {
        var updated = notebook
        updated.updatedAt = Date()
        let url = notebooksDir.appendingPathComponent("\(updated.id.uuidString).json")
        if let data = try? JSONEncoder().encode(updated) {
            try? data.write(to: url, options: .atomic)
        }
        if let idx = notebooks.firstIndex(where: { $0.id == updated.id }) {
            notebooks[idx] = updated
        } else {
            notebooks.insert(updated, at: 0)
        }
    }

    // MARK: - Universal Search (Apps, Notes, Books, Articles, Highlights, Bookmarks)

    public func refreshInstalledApps() {
        let fm = FileManager.default
        let appDirs = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        var found: [(String, String)] = []
        for dir in appDirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for url in items where url.pathExtension == "app" {
                found.append((url.deletingPathExtension().lastPathComponent, url.path))
            }
        }
        cachedInstalledApps = found.sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    public func search(query: String) -> [UniversalSearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var results: [UniversalSearchResult] = []

        for app in cachedInstalledApps where app.name.lowercased().contains(q) {
            results.append(UniversalSearchResult(id: "app:\(app.path)", kind: .macApp, title: app.name, snippet: "Mac application", payloadID: app.path))
        }
        for note in notes where note.title.lowercased().contains(q) || note.body.lowercased().contains(q) {
            let preview = note.body.replacingOccurrences(of: "\n", with: " ").prefix(90)
            results.append(UniversalSearchResult(id: "note:\(note.url.path)", kind: .note, title: note.title, snippet: String(preview), payloadID: note.url.path))
        }
        for item in libraryItems where item.title.lowercased().contains(q) || item.author.lowercased().contains(q) {
            let kind: UniversalSearchResultKind = item.kind == .article ? .article : .book
            results.append(UniversalSearchResult(id: "lib:\(item.id.uuidString)", kind: kind, title: item.title, snippet: item.author.isEmpty ? item.kind.rawValue.uppercased() : item.author, payloadID: item.id.uuidString))
        }
        for h in highlights where h.quote.lowercased().contains(q) || h.marginNote.lowercased().contains(q) || h.itemTitle.lowercased().contains(q) {
            results.append(UniversalSearchResult(id: "hl:\(h.id.uuidString)", kind: .highlight, title: h.itemTitle, snippet: "“\(h.quote.prefix(95))”", payloadID: h.libraryItemID.uuidString))
        }
        for bm in bookmarks where bm.title.lowercased().contains(q) || bm.url.lowercased().contains(q) {
            results.append(UniversalSearchResult(id: "bm:\(bm.id.uuidString)", kind: .bookmark, title: bm.title, snippet: bm.url, payloadID: bm.url))
        }
        return Array(results.prefix(20))
    }

    // MARK: - Starter Content

    private func seedWelcomeContentIfEmpty() {
        if libraryItems.isEmpty {
            let waldenURL = booksDir.appendingPathComponent("Walden — Solitude.md")
            let waldenText = """
            # Walden

            ## Solitude

            This is a delicious evening, when the whole body is one sense, and imbibes delight through every pore. I go and come with a strange liberty in Nature, a part of herself. As I walk along the stony shore of the pond in my shirt-sleeves, though it is cool as well as cloudy and windy, and I see nothing special to attract me, all the elements are unusually congenial to me.

            The bullfrogs trump to usher in the night, and the note of the whip-poor-will is borne on the rippling wind from over the water. Sympathy with the fluttering alder and poplar leaves almost takes away my breath; yet, like the lake, my serenity is rippled but not ruffled.

            These small waves raised by the evening wind are as remote from storm as the smooth reflecting surface. Though it is now dark, the wind still blows and roars in the wood, the waves still dash, and some creatures lull the rest with their notes.

            ## Reading

            With a little more deliberation in the choice of their pursuits, all men would perhaps become essentially students and observers, for certainly their nature and destiny are interesting to all alike.

            Books must be read as deliberately and reservedly as they were written. It is not enough even to be able to speak the language of that nation by which they are written.

            A written word is the choicest of relics. It is something at once more intimate with us and more universal than any other work of art.
            """
            try? waldenText.write(to: waldenURL, atomically: true, encoding: .utf8)
            let item = FlatpageLibraryItem(title: "Walden", author: "Henry David Thoreau", kind: .markdown, filePath: waldenURL.path)
            libraryItems.append(item)
            highlights.append(
                HighlightNote(
                    libraryItemID: item.id,
                    itemTitle: "Walden",
                    chapterTitle: "Solitude",
                    quote: "Sympathy with the fluttering alder and poplar leaves almost takes away my breath; yet, like the lake, my serenity is rippled but not ruffled.",
                    marginNote: "Read this one slowly."
                )
            )
            saveMetadata()
        }

        if notes.isEmpty {
            _ = createNote(
                title: "Walden notes",
                initialBody: """
                # Walden notes

                Read “Solitude” tonight. Slow going, in a good way.

                - the pond as a mirror for the sky
                - “rippled but not ruffled”
                - phone stays in the other room
                """
            )
        }

        if notebooks.isEmpty {
            _ = createNotebook(title: "Reading Sketchbook", template: .dotGrid)
        }
    }
}

// MARK: - Native EPUB Extractor (Zero External Dependencies)

public enum EPUBReaderParser {
    public static func extractChapters(from epubURL: URL) -> [LibraryChapter] {
        let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let extractDir = cacheRoot
            .appendingPathComponent("OvercastEPUB", isDirectory: true)
            .appendingPathComponent(epubURL.lastPathComponent.replacingOccurrences(of: ".", with: "_"), isDirectory: true)

        if !FileManager.default.fileExists(atPath: extractDir.path) {
            try? FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            proc.arguments = ["-oq", epubURL.path, "-d", extractDir.path]
            try? proc.run()
            proc.waitUntilExit()
        }

        // Locate OPF via META-INF/container.xml
        let containerURL = extractDir.appendingPathComponent("META-INF/container.xml")
        var opfRelativePath: String?
        if let xml = try? String(contentsOf: containerURL, encoding: .utf8),
           let regex = try? NSRegularExpression(pattern: "full-path=\"([^\"]+)\""),
           let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
           let range = Range(match.range(at: 1), in: xml) {
            opfRelativePath = String(xml[range])
        }

        var orderedHTMLFiles: [URL] = []
        if let opfRel = opfRelativePath {
            let opfURL = extractDir.appendingPathComponent(opfRel)
            let opfBase = opfURL.deletingLastPathComponent()
            if let opfText = try? String(contentsOf: opfURL, encoding: .utf8) {
                var manifest: [String: String] = [:]
                if let itemRegex = try? NSRegularExpression(pattern: "<item[^>]+>") {
                    for m in itemRegex.matches(in: opfText, range: NSRange(opfText.startIndex..., in: opfText)) {
                        guard let r = Range(m.range, in: opfText) else { continue }
                        let tag = String(opfText[r])
                        if let id = extractAttr("id", from: tag), let href = extractAttr("href", from: tag) {
                            manifest[id] = href
                        }
                    }
                }
                if let spineRegex = try? NSRegularExpression(pattern: "<itemref[^>]+idref=\"([^\"]+)\"") {
                    for m in spineRegex.matches(in: opfText, range: NSRange(opfText.startIndex..., in: opfText)) {
                        guard let r = Range(m.range(at: 1), in: opfText) else { continue }
                        let idref = String(opfText[r])
                        if let href = manifest[idref] {
                            let decoded = href.removingPercentEncoding ?? href
                            orderedHTMLFiles.append(opfBase.appendingPathComponent(decoded))
                        }
                    }
                }
            }
        }

        // Fallback: enumerate all .xhtml/.html files in alphabetical order
        if orderedHTMLFiles.isEmpty,
           let enumerator = FileManager.default.enumerator(at: extractDir, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                if ext == "xhtml" || ext == "html" || ext == "htm" {
                    orderedHTMLFiles.append(fileURL)
                }
            }
            orderedHTMLFiles.sort { $0.path < $1.path }
        }

        var chapters: [LibraryChapter] = []
        for (index, htmlURL) in orderedHTMLFiles.enumerated() {
            guard let html = try? String(contentsOf: htmlURL, encoding: .utf8) else { continue }
            let clean = ReaderTextCleaner.htmlToPlainParagraphs(html)
            guard clean.count > 20 else { continue }
            let title = extractHTMLTitle(html) ?? "Section \(index + 1)"
            chapters.append(LibraryChapter(title: title, plainText: clean))
        }

        return chapters.isEmpty
            ? [LibraryChapter(title: epubURL.deletingPathExtension().lastPathComponent, plainText: "Could not extract text from this EPUB file.")]
            : chapters
    }

    private static func extractAttr(_ name: String, from tag: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "\(name)=\"([^\"]+)\""),
              let m = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let r = Range(m.range(at: 1), in: tag) else { return nil }
        return String(tag[r])
    }

    private static func extractHTMLTitle(_ html: String) -> String? {
        for pattern in ["(?is)<h1[^>]*>(.*?)</h1>", "(?is)<h2[^>]*>(.*?)</h2>", "(?is)<title[^>]*>(.*?)</title>"] {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let r = Range(m.range(at: 1), in: html) {
                let cleaned = ReaderTextCleaner.htmlToPlainParagraphs(String(html[r])).trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty && cleaned.count < 80 { return cleaned }
            }
        }
        return nil
    }
}
