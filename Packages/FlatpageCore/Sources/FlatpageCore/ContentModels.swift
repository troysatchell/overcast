import Foundation

// MARK: - App Exclusion / Allowlist Rules

public enum AppRuleMode: String, CaseIterable, Codable, Sendable {
    case excludeListed  // Pause paper overlay in listed apps (default)
    case allowOnlyListed // Only enable paper overlay in listed apps
}

public struct AppRuleEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public var bundleIdentifier: String
    public var displayName: String

    public init(bundleIdentifier: String, displayName: String) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
    }

    public static let defaultExcluded: [AppRuleEntry] = [
        AppRuleEntry(bundleIdentifier: "com.figma.Desktop", displayName: "Figma"),
        AppRuleEntry(bundleIdentifier: "com.adobe.Photoshop", displayName: "Adobe Photoshop"),
        AppRuleEntry(bundleIdentifier: "com.adobe.LightroomClassicCC7", displayName: "Adobe Lightroom"),
        AppRuleEntry(bundleIdentifier: "com.apple.FinalCut", displayName: "Final Cut Pro"),
        AppRuleEntry(bundleIdentifier: "com.blackmagic-design.DaVinciResolve", displayName: "DaVinci Resolve"),
        AppRuleEntry(bundleIdentifier: "com.colliderli.iina", displayName: "IINA"),
        AppRuleEntry(bundleIdentifier: "org.videolan.vlc", displayName: "VLC"),
        AppRuleEntry(bundleIdentifier: "com.apple.Photos", displayName: "Photos")
    ]

    public static let defaultAllowlist: [AppRuleEntry] = [
        AppRuleEntry(bundleIdentifier: "com.apple.Safari", displayName: "Safari"),
        AppRuleEntry(bundleIdentifier: "com.google.Chrome", displayName: "Google Chrome"),
        AppRuleEntry(bundleIdentifier: "company.thebrowser.Browser", displayName: "Arc"),
        AppRuleEntry(bundleIdentifier: "com.apple.iBooksX", displayName: "Books"),
        AppRuleEntry(bundleIdentifier: "com.amazon.Lassen", displayName: "Kindle"),
        AppRuleEntry(bundleIdentifier: "md.obsidian", displayName: "Obsidian"),
        AppRuleEntry(bundleIdentifier: "com.apple.Preview", displayName: "Preview"),
        AppRuleEntry(bundleIdentifier: "com.readdle.PDFExpert-Mac", displayName: "PDF Expert")
    ]
}

// MARK: - Focus, Daily Limits, Website Blocker & Wind-Down Models

public struct AppLimitRule: Identifiable, Codable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public var bundleIdentifier: String
    public var appName: String
    public var dailyLimitMinutes: Int        // 0 = blocked in focus/wind-down only
    public var blockInFocus: Bool
    public var blockInWindDown: Bool
    public var alwaysBlocked: Bool

    public init(
        bundleIdentifier: String,
        appName: String,
        dailyLimitMinutes: Int = 30,
        blockInFocus: Bool = true,
        blockInWindDown: Bool = true,
        alwaysBlocked: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.dailyLimitMinutes = max(0, dailyLimitMinutes)
        self.blockInFocus = blockInFocus
        self.blockInWindDown = blockInWindDown
        self.alwaysBlocked = alwaysBlocked
    }
}

public struct BlockedSiteRule: Identifiable, Codable, Equatable, Sendable {
    public var id: String { normalizedDomain }
    public var domain: String
    public var alwaysBlocked: Bool
    public var blockInFocus: Bool
    public var blockInWindDown: Bool
    public var dailyLimitMinutes: Int // 0 = hard block when active

    public var normalizedDomain: String {
        Self.normalizeDomain(domain)
    }

    public init(
        domain: String,
        alwaysBlocked: Bool = true,
        blockInFocus: Bool = true,
        blockInWindDown: Bool = true,
        dailyLimitMinutes: Int = 0
    ) {
        self.domain = Self.normalizeDomain(domain)
        self.alwaysBlocked = alwaysBlocked
        self.blockInFocus = blockInFocus
        self.blockInWindDown = blockInWindDown
        self.dailyLimitMinutes = max(0, dailyLimitMinutes)
    }

    public static func normalizeDomain(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = s.range(of: "://") {
            s = String(s[range.upperBound...])
        }
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        if let colon = s.firstIndex(of: ":") {
            s = String(s[..<colon])
        }
        if s.hasPrefix("www.") {
            s = String(s.dropFirst(4))
        }
        return s
    }

    /// Matches exact domain AND all subdomains (e.g. `x.com` matches `mobile.x.com`, `api.x.com`).
    public func matches(urlString: String) -> Bool {
        let host = Self.normalizeDomain(urlString)
        guard !host.isEmpty, !normalizedDomain.isEmpty else { return false }
        return host == normalizedDomain || host.hasSuffix(".\(normalizedDomain)")
    }
}

public struct WindDownSchedule: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int
    public var warningMinutesBefore: Int

    public init(
        isEnabled: Bool = false,
        startHour: Int = 22,
        startMinute: Int = 30,
        endHour: Int = 7,
        endMinute: Int = 0,
        warningMinutesBefore: Int = 15
    ) {
        self.isEnabled = isEnabled
        self.startHour = min(max(startHour, 0), 23)
        self.startMinute = min(max(startMinute, 0), 59)
        self.endHour = min(max(endHour, 0), 23)
        self.endMinute = min(max(endMinute, 0), 59)
        self.warningMinutesBefore = min(max(warningMinutesBefore, 0), 60)
    }

    public func isActive(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isEnabled else { return false }
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let start = startHour * 60 + startMinute
        let end = endHour * 60 + endMinute
        if start < end {
            return now >= start && now < end
        } else {
            // Spans midnight (e.g. 22:30 -> 07:00)
            return now >= start || now < end
        }
    }

    public func minutesUntilStart(at date: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard isEnabled, !isActive(at: date, calendar: calendar) else { return nil }
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let start = startHour * 60 + startMinute
        var diff = start - now
        if diff < 0 { diff += 1440 }
        return diff <= warningMinutesBefore ? diff : nil
    }
}

public struct FocusSessionState: Codable, Equatable, Sendable {
    public var isActive: Bool
    public var isStrict: Bool
    public var startedAt: Date?
    public var endsAt: Date?
    public var label: String

    public init(isActive: Bool = false, isStrict: Bool = false, startedAt: Date? = nil, endsAt: Date? = nil, label: String = "Deep Work") {
        self.isActive = isActive
        self.isStrict = isStrict
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.label = label
    }

    public func remainingSeconds(at now: Date = Date()) -> TimeInterval {
        guard isActive, let endsAt else { return 0 }
        return max(0, endsAt.timeIntervalSince(now))
    }
}

// MARK: - Paper Home Content Models (Books, Highlights, Notes, Notebooks, Bookmarks)

public enum LibraryItemKind: String, Codable, Sendable {
    case epub
    case pdf
    case markdown
    case text
    case article
}

public struct LibraryChapter: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var plainText: String

    public init(id: String = UUID().uuidString, title: String, plainText: String) {
        self.id = id
        self.title = title
        self.plainText = plainText
    }
}

public struct FlatpageLibraryItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var author: String
    public var kind: LibraryItemKind
    public var filePath: String
    public var sourceURL: String?
    public var lastChapterIndex: Int
    public var lastScrollFraction: Double
    public var lastPageIndex: Int
    public var addedAt: Date
    public var lastOpenedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        author: String = "",
        kind: LibraryItemKind,
        filePath: String,
        sourceURL: String? = nil,
        lastChapterIndex: Int = 0,
        lastScrollFraction: Double = 0,
        lastPageIndex: Int = 0,
        addedAt: Date = Date(),
        lastOpenedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.kind = kind
        self.filePath = filePath
        self.sourceURL = sourceURL
        self.lastChapterIndex = lastChapterIndex
        self.lastScrollFraction = lastScrollFraction
        self.lastPageIndex = lastPageIndex
        self.addedAt = addedAt
        self.lastOpenedAt = lastOpenedAt
    }
}

public struct HighlightNote: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var libraryItemID: UUID
    public var itemTitle: String
    public var chapterTitle: String
    public var quote: String
    public var marginNote: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        libraryItemID: UUID,
        itemTitle: String,
        chapterTitle: String = "",
        quote: String,
        marginNote: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.libraryItemID = libraryItemID
        self.itemTitle = itemTitle
        self.chapterTitle = chapterTitle
        self.quote = quote
        self.marginNote = marginNote
        self.createdAt = createdAt
    }
}

public struct InkPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var pressure: Double

    public init(x: Double, y: Double, pressure: Double = 0.5) {
        self.x = x
        self.y = y
        self.pressure = pressure
    }
}

public struct InkStroke: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var nib: String // "fountain", "fineliner", "pencil", "highlighter"
    public var width: Double
    public var opacity: Double
    public var points: [InkPoint]

    public init(id: UUID = UUID(), nib: String = "fountain", width: Double = 2.4, opacity: Double = 0.92, points: [InkPoint] = []) {
        self.id = id
        self.nib = nib
        self.width = width
        self.opacity = opacity
        self.points = points
    }
}

public enum PaperPageTemplate: String, CaseIterable, Codable, Sendable {
    case blank
    case lined
    case dotGrid
    case marginNotes

    public var displayName: String {
        switch self {
        case .blank: return "Blank"
        case .lined: return "Ruled"
        case .dotGrid: return "Dot Grid"
        case .marginNotes: return "Cornell"
        }
    }
}

public struct InkNotebook: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var template: PaperPageTemplate
    public var strokes: [InkStroke]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        template: PaperPageTemplate = .dotGrid,
        strokes: [InkStroke] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.template = template
        self.strokes = strokes
        self.updatedAt = updatedAt
    }
}

public struct SavedBookmark: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var url: String
    public var isPinnedWebApp: Bool

    public init(id: UUID = UUID(), title: String, url: String, isPinnedWebApp: Bool = false) {
        self.id = id
        self.title = title
        self.url = url
        self.isPinnedWebApp = isPinnedWebApp
    }

    public static let defaultWebApps: [SavedBookmark] = [
        SavedBookmark(title: "Claude", url: "https://claude.ai", isPinnedWebApp: true),
        SavedBookmark(title: "Wikipedia", url: "https://en.wikipedia.org", isPinnedWebApp: true),
        SavedBookmark(title: "Substack", url: "https://substack.com", isPinnedWebApp: true),
        SavedBookmark(title: "WhatsApp", url: "https://web.whatsapp.com", isPinnedWebApp: true)
    ]
}

// MARK: - Lightweight HTML -> Clean Reader Text Extractor

public enum ReaderTextCleaner {
    /// Strips scripts, styles, and tags from XHTML/HTML into clean readable paragraphs.
    public static func htmlToPlainParagraphs(_ html: String) -> String {
        var text = html
        // Remove <script> and <style> blocks
        let stripPatterns = [
            "(?is)<script[^>]*>.*?</script>",
            "(?is)<style[^>]*>.*?</style>",
            "(?is)<nav[^>]*>.*?</nav>",
            "(?is)<!--.*?-->"
        ]
        for pattern in stripPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..., in: text)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            }
        }
        // Convert block endings into paragraph breaks
        let breakPatterns = [
            "(?i)</(p|div|h1|h2|h3|h4|h5|h6|li|blockquote|section|article|tr)>",
            "(?i)<br\\s*/?>"
        ]
        for pattern in breakPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..., in: text)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "\n\n")
            }
        }
        // Strip remaining tags
        if let tagRegex = try? NSRegularExpression(pattern: "(?s)<[^>]+>") {
            let range = NSRange(text.startIndex..., in: text)
            text = tagRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        // Decode common HTML entities
        let entities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&ldquo;", "“"),
            ("&rdquo;", "”"),
            ("&lsquo;", "‘"),
            ("&rsquo;", "’"),
            ("&hellip;", "…")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        // Normalize whitespace lines cleanly
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n\n")
    }
}
