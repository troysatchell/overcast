import AppKit
import CoreGraphics
import FlatpageCore
import Foundation
import SwiftUI

public struct PaperNotificationCard: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let source: String
    public let title: String
    public let body: String
    public let timestamp: Date
    public var unreadCount: Int

    public init(id: UUID = UUID(), source: String, title: String, body: String, timestamp: Date = Date(), unreadCount: Int = 1) {
        self.id = id
        self.source = source
        self.title = title
        self.body = body
        self.timestamp = timestamp
        self.unreadCount = unreadCount
    }
}

public struct BlockedContext: Equatable, Sendable {
    public let identifier: String     // bundleID or domain
    public let title: String          // App name or domain
    public let reason: String         // "Your 30 min for today is used up" / "Blocked in focus" / "Wind-down until 7:00 AM"
    public let canGrantFiveMore: Bool // Once per day per app (never in strict focus / always blocked)
    public let isWebsite: Bool
}

/// Complete Phos Focus, Daily Limits, Website Blocker, Wind-Down, Honest Screen Time & Keychain 10-Min Cooldown Engine.
@MainActor
public final class FocusLimitsEngine: ObservableObject {
    private struct PersistedLimitsState: Codable {
        var appLimits: [AppLimitRule]
        var blockedSites: [BlockedSiteRule]
        var windDown: WindDownSchedule
        var focusSession: FocusSessionState
        var lockTerminalAndActivityMonitor: Bool
        var watchdogEnabled: Bool
        var hostsBlockingActive: Bool
        var usageDateKey: String
        var dailyActiveSeconds: [String: TimeInterval]
        var fiveMoreUsedToday: Set<String>
    }

    @Published public var appLimits: [AppLimitRule] = [
        AppLimitRule(bundleIdentifier: "com.apple.MobileSMS", appName: "Messages", dailyLimitMinutes: 0, blockInFocus: true, blockInWindDown: true, alwaysBlocked: false),
        AppLimitRule(bundleIdentifier: "com.tinyspeck.slackmacgap", appName: "Slack", dailyLimitMinutes: 0, blockInFocus: true, blockInWindDown: true, alwaysBlocked: false),
        AppLimitRule(bundleIdentifier: "com.hnc.Discord", appName: "Discord", dailyLimitMinutes: 30, blockInFocus: true, blockInWindDown: true, alwaysBlocked: false)
    ]

    @Published public var blockedSites: [BlockedSiteRule] = [
        BlockedSiteRule(domain: "x.com", alwaysBlocked: false, blockInFocus: true, blockInWindDown: true),
        BlockedSiteRule(domain: "youtube.com", alwaysBlocked: false, blockInFocus: true, blockInWindDown: true, dailyLimitMinutes: 30),
        BlockedSiteRule(domain: "reddit.com", alwaysBlocked: false, blockInFocus: true, blockInWindDown: true),
        BlockedSiteRule(domain: "instagram.com", alwaysBlocked: false, blockInFocus: true, blockInWindDown: true)
    ]

    @Published public var windDown: WindDownSchedule = WindDownSchedule()
    @Published public var focusSession: FocusSessionState = FocusSessionState()
    @Published public var lockTerminalAndActivityMonitor: Bool = false
    @Published public var watchdogEnabled: Bool = false
    @Published public var hostsBlockingActive: Bool = false

    // Honest active screen time (only increments while user idle < 60s)
    @Published public private(set) var dailyActiveSeconds: [String: TimeInterval] = [:]
    @Published public private(set) var fiveMoreUsedToday: Set<String> = []
    @Published public private(set) var fiveMoreExpiresAt: [String: Date] = [:]

    // Keychain Passcode & 10-Minute Cooldown State
    @Published public private(set) var isPasscodeConfigured: Bool = false
    @Published public private(set) var cooldownRemainingSeconds: TimeInterval = 0
    @Published public private(set) var isUnlockedForLoosening: Bool = false
    @Published public private(set) var activeShield: BlockedContext?
    @Published public var notificationsPaused: Bool = false
    @Published public private(set) var recentNotifications: [PaperNotificationCard] = []

    public var onGoHomeRequested: (() -> Void)?

    private let keychain = KeychainLockStore()
    private let stateURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Overcast", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("focus_limits.json")
    }()

    private nonisolated(unsafe) var tickTimer: Timer?
    private var shieldWindow: NSWindow?
    private var usageDateKey: String = FocusLimitsEngine.todayKey()
    private var lastWindDownWarningDateKey: String = ""
    private let ownBundleID = Bundle.main.bundleIdentifier ?? "com.overcast.paper"

    private static let browserBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "com.brave.Browser",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "org.mozilla.firefox"
    ]

    public init() {
        loadState()
        refreshKeychainStatus()
        startTicker()
    }

    deinit {
        tickTimer?.invalidate()
    }

    // MARK: - Keychain Passcode & 10-Minute Wait Cooldown

    public var canLoosenRulesNow: Bool {
        if !isPasscodeConfigured { return true }
        return isUnlockedForLoosening
    }

    public func configurePasscode(_ passcode: String) -> Bool {
        guard passcode.count >= 4 else { return false }
        let backup = encodeRulesSnapshot()
        let ok = keychain.setPasscode(passcode, rulesBackup: backup)
        refreshKeychainStatus()
        return ok
    }

    /// Starts the mandatory 10-minute cooldown before loosening rules (Phos / PNAS self-nudge pattern).
    public func startTenMinuteCooldown() {
        guard var payload = keychain.load() else { return }
        let now = Date()
        // If already counting down, do not reset
        if let unlockAt = payload.cooldownUnlockAt, unlockAt > now { return }
        payload.cooldownUnlockAt = now.addingTimeInterval(600) // 10 minutes
        payload.cooldownExpiresAt = now.addingTimeInterval(600 + 900) // 15-min unlock window after wait
        _ = keychain.save(payload)
        refreshKeychainStatus()
        postPaperNotification(source: "Limits & Focus", title: "10-minute wait started", body: "Rules can be loosened once the timer finishes.")
    }

    public func verifyAndUnlockLoosening(passcode: String) -> Bool {
        guard let payload = keychain.load() else {
            isUnlockedForLoosening = true
            return true
        }
        guard keychain.verifyPasscode(passcode) else { return false }
        let now = Date()
        if let unlockAt = payload.cooldownUnlockAt,
           let expiresAt = payload.cooldownExpiresAt,
           now >= unlockAt && now <= expiresAt {
            isUnlockedForLoosening = true
            return true
        }
        return false
    }

    public func removePasscode(currentPasscode: String) -> Bool {
        guard verifyAndUnlockLoosening(passcode: currentPasscode) else { return false }
        keychain.clear()
        isUnlockedForLoosening = false
        refreshKeychainStatus()
        return true
    }

    public func lockRulesImmediately() {
        guard var payload = keychain.load() else { return }
        payload.cooldownUnlockAt = nil
        payload.cooldownExpiresAt = nil
        payload.rulesSnapshotJSON = encodeRulesSnapshot()
        _ = keychain.save(payload)
        isUnlockedForLoosening = false
        refreshKeychainStatus()
    }

    private func refreshKeychainStatus() {
        guard let payload = keychain.load() else {
            isPasscodeConfigured = false
            cooldownRemainingSeconds = 0
            isUnlockedForLoosening = true
            return
        }
        isPasscodeConfigured = true
        let now = Date()
        if let unlockAt = payload.cooldownUnlockAt {
            if now < unlockAt {
                cooldownRemainingSeconds = unlockAt.timeIntervalSince(now)
                isUnlockedForLoosening = false
            } else if let expiresAt = payload.cooldownExpiresAt, now <= expiresAt {
                cooldownRemainingSeconds = 0
            } else {
                cooldownRemainingSeconds = 0
                isUnlockedForLoosening = false
            }
        } else {
            cooldownRemainingSeconds = 0
            isUnlockedForLoosening = false
        }
    }

    // MARK: - Focus Sessions

    public func startFocusSession(minutes: Int, strict: Bool, label: String = "Focus Session") {
        let dur = TimeInterval(max(1, minutes) * 60)
        focusSession = FocusSessionState(
            isActive: true,
            isStrict: strict,
            startedAt: Date(),
            endsAt: Date().addingTimeInterval(dur),
            label: label
        )
        notificationsPaused = true
        saveState()
        postPaperNotification(source: "Focus", title: "\(label) started", body: "\(minutes) min · \(strict ? "Strict mode" : "Standard")")
    }

    /// Returns true if ended; in strict mode requires valid passcode (if configured).
    public func endFocusSession(passcode: String? = nil) -> Bool {
        if focusSession.isStrict && isPasscodeConfigured {
            guard let passcode, keychain.verifyPasscode(passcode) else { return false }
        }
        focusSession.isActive = false
        focusSession.endsAt = nil
        notificationsPaused = false
        dismissShield()
        saveState()
        postPaperNotification(source: "Focus", title: "Focus session complete", body: "Welcome back. Catch up calmly.")
        return true
    }

    // MARK: - Rule Mutations (Adding is always allowed; loosening checks canLoosenRulesNow)

    public func addOrTightenAppLimit(_ rule: AppLimitRule) {
        if let idx = appLimits.firstIndex(where: { $0.bundleIdentifier == rule.bundleIdentifier }) {
            let existing = appLimits[idx]
            let isTightening = rule.alwaysBlocked
                || (rule.dailyLimitMinutes > 0 && (existing.dailyLimitMinutes == 0 || rule.dailyLimitMinutes <= existing.dailyLimitMinutes))
                || (rule.blockInFocus && !existing.blockInFocus)
                || (rule.blockInWindDown && !existing.blockInWindDown)
            if isTightening || canLoosenRulesNow {
                appLimits[idx] = rule
            }
        } else {
            appLimits.append(rule)
        }
        saveState()
    }

    @discardableResult
    public func removeAppLimit(bundleID: String) -> Bool {
        guard canLoosenRulesNow else { return false }
        appLimits.removeAll { $0.bundleIdentifier == bundleID }
        saveState()
        return true
    }

    public func addBlockedSite(_ domain: String, alwaysBlocked: Bool = true, blockInFocus: Bool = true, blockInWindDown: Bool = true) {
        let rule = BlockedSiteRule(domain: domain, alwaysBlocked: alwaysBlocked, blockInFocus: blockInFocus, blockInWindDown: blockInWindDown)
        guard !rule.normalizedDomain.isEmpty else { return }
        if let idx = blockedSites.firstIndex(where: { $0.normalizedDomain == rule.normalizedDomain }) {
            blockedSites[idx] = rule
        } else {
            blockedSites.append(rule)
        }
        saveState()
    }

    @discardableResult
    public func removeBlockedSite(domain: String) -> Bool {
        guard canLoosenRulesNow else { return false }
        let norm = BlockedSiteRule.normalizeDomain(domain)
        blockedSites.removeAll { $0.normalizedDomain == norm }
        saveState()
        return true
    }

    /// Checks whether a URL is currently blocked (used by Calm Browser AND multi-browser monitor).
    public func activeBlockReason(forURL urlString: String) -> String? {
        let now = Date()
        let inFocus = focusSession.isActive && focusSession.remainingSeconds(at: now) > 0
        let inWindDown = windDown.isActive(at: now)

        for rule in blockedSites where rule.matches(urlString: urlString) {
            if rule.alwaysBlocked {
                return "\(rule.normalizedDomain) is always blocked."
            }
            if inFocus && rule.blockInFocus {
                return "\(rule.normalizedDomain) is blocked during Focus."
            }
            if inWindDown && rule.blockInWindDown {
                return "\(rule.normalizedDomain) is paused for Wind-Down."
            }
        }
        return nil
    }

    public func minutesUsedToday(for bundleID: String) -> Int {
        Int((dailyActiveSeconds[bundleID] ?? 0) / 60.0)
    }

    public func minutesRemainingToday(for rule: AppLimitRule) -> Int? {
        guard rule.dailyLimitMinutes > 0 else { return nil }
        return max(0, rule.dailyLimitMinutes - minutesUsedToday(for: rule.bundleIdentifier))
    }

    public func grantFiveMoreMinutes(for identifier: String) {
        guard !fiveMoreUsedToday.contains(identifier) else { return }
        fiveMoreUsedToday.insert(identifier)
        fiveMoreExpiresAt[identifier] = Date().addingTimeInterval(300)
        dismissShield()
        saveState()
    }

    // MARK: - Optional System-Wide /etc/hosts Blocker & LaunchAgent Watchdog (Explicit User Opt-In)

    /// Syncs active always-blocked domains to `/etc/hosts` via macOS native admin prompt (covers Firefox & all browsers).
    public func syncSystemHostsBlock(enable: Bool) -> Bool {
        let domains = enable ? blockedSites.filter { $0.alwaysBlocked }.map(\.normalizedDomain) : []
        var blockLines = ""
        if enable && !domains.isEmpty {
            blockLines += "# BEGIN OVERCAST BLOCK\n"
            for d in domains {
                blockLines += "127.0.0.1 \(d)\n127.0.0.1 www.\(d)\n::1 \(d)\n::1 www.\(d)\n"
            }
            blockLines += "# END OVERCAST BLOCK\n"
        }

        let pyScript = """
        import pathlib
        p = pathlib.Path('/etc/hosts')
        txt = p.read_text()
        start = '# BEGIN OVERCAST BLOCK'
        end = '# END OVERCAST BLOCK'
        if start in txt and end in txt:
            i = txt.index(start)
            j = txt.index(end) + len(end)
            txt = txt[:i].rstrip() + '\\n' + txt[j:].lstrip()
        block = \(String(reflecting: blockLines))
        if block:
            txt = txt.rstrip() + '\\n\\n' + block
        p.write_text(txt)
        """
        let cmd = "python3 -c \(shellQuote(pyScript)) && dscacheutil -flushcache"
        let appleScript = "do shell script \(appleScriptQuote(cmd)) with administrator privileges"
        var err: NSDictionary?
        if let script = NSAppleScript(source: appleScript) {
            script.executeAndReturnError(&err)
            if err == nil {
                hostsBlockingActive = enable && !domains.isEmpty
                saveState()
                return true
            }
        }
        return false
    }

    /// Installs or removes a user LaunchAgent so Flatpage reopens cleanly if force-quit while limits are active.
    public func setWatchdogEnabled(_ enabled: Bool) {
        if !enabled && !canLoosenRulesNow { return }
        let agentsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let plistURL = agentsDir.appendingPathComponent("com.overcast.paper.watchdog.plist")

        if enabled {
            try? FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
            let execPath = Bundle.main.executablePath ?? "/Applications/Overcast.app/Contents/MacOS/Overcast"
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key><string>com.overcast.paper.watchdog</string>
                <key>ProgramArguments</key><array><string>\(execPath)</string></array>
                <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
                <key>ThrottleInterval</key><integer>4</integer>
            </dict>
            </plist>
            """
            try? plist.write(to: plistURL, atomically: true, encoding: .utf8)
            watchdogEnabled = true
        } else {
            try? FileManager.default.removeItem(at: plistURL)
            watchdogEnabled = false
        }
        saveState()
    }

    public func postPaperNotification(source: String, title: String, body: String) {
        let card = PaperNotificationCard(source: source, title: title, body: body)
        recentNotifications.insert(card, at: 0)
        if recentNotifications.count > 25 {
            recentNotifications = Array(recentNotifications.prefix(25))
        }
    }

    public func clearNotifications() {
        recentNotifications.removeAll()
    }

    // MARK: - Enforcement Loop (5s Heartbeat, Idle-Aware Honest Screen Time)

    private func startTicker() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    private func tick() {
        let now = Date()

        // Daily midnight rollover
        let key = Self.todayKey(now)
        if key != usageDateKey {
            usageDateKey = key
            dailyActiveSeconds.removeAll()
            fiveMoreUsedToday.removeAll()
            fiveMoreExpiresAt.removeAll()
            saveState()
        }

        // Refresh cooldown countdown
        refreshKeychainStatus()

        // Check focus session expiration
        if focusSession.isActive && focusSession.remainingSeconds(at: now) <= 0 {
            focusSession.isActive = false
            focusSession.endsAt = nil
            notificationsPaused = false
            postPaperNotification(source: "Focus", title: "Focus session finished", body: "Great work. Your blocked apps are available again.")
            saveState()
        }

        // Check 15-minute wind-down warning
        if let mins = windDown.minutesUntilStart(at: now), mins <= windDown.warningMinutesBefore, lastWindDownWarningDateKey != key {
            lastWindDownWarningDateKey = key
            postPaperNotification(source: "Wind-Down", title: "Wind-down in \(mins) min", body: "Marked apps and sites will pause until morning.")
        }

        // Honest active screen time (ignore stretches where user is idle > 60s)
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier else {
            return
        }

        let anyEvent = CGEventType(rawValue: UInt32.max)!
        let idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
        if idleSeconds < 60.0 && bundleID != ownBundleID {
            dailyActiveSeconds[bundleID, default: 0] += 5.0
        }

        evaluateEnforcement(frontApp: frontApp, bundleID: bundleID, now: now)
    }

    private func evaluateEnforcement(frontApp: NSRunningApplication, bundleID: String, now: Date) {
        if bundleID == ownBundleID { return }

        let inFocus = focusSession.isActive && focusSession.remainingSeconds(at: now) > 0
        let inWindDown = windDown.isActive(at: now)

        // Optional Terminal / Activity Monitor protection during strict focus or wind-down
        if lockTerminalAndActivityMonitor && (inFocus && focusSession.isStrict || inWindDown) {
            if bundleID == "com.apple.Terminal" || bundleID == "com.apple.ActivityMonitor" {
                presentShield(
                    BlockedContext(
                        identifier: bundleID,
                        title: frontApp.localizedName ?? bundleID,
                        reason: "Locked during strict Focus / Wind-Down.",
                        canGrantFiveMore: false,
                        isWebsite: false
                    ),
                    targetApp: frontApp
                )
                return
            }
        }

        // 1. Check App Limit Rules
        if let rule = appLimits.first(where: { $0.bundleIdentifier == bundleID }) {
            let hasFiveMoreGrace = (fiveMoreExpiresAt[bundleID] ?? .distantPast) > now
            if rule.alwaysBlocked {
                presentShield(
                    BlockedContext(identifier: bundleID, title: rule.appName, reason: "\(rule.appName) is always blocked.", canGrantFiveMore: false, isWebsite: false),
                    targetApp: frontApp
                )
                return
            }
            if inFocus && rule.blockInFocus {
                let minsLeft = max(1, Int(ceil(focusSession.remainingSeconds(at: now) / 60.0)))
                presentShield(
                    BlockedContext(identifier: bundleID, title: rule.appName, reason: "Blocked in Focus · \(minsLeft) min remaining.", canGrantFiveMore: false, isWebsite: false),
                    targetApp: frontApp
                )
                return
            }
            if inWindDown && rule.blockInWindDown {
                presentShield(
                    BlockedContext(identifier: bundleID, title: rule.appName, reason: "Wind-Down active until \(String(format: "%d:%02d", windDown.endHour, windDown.endMinute)).", canGrantFiveMore: false, isWebsite: false),
                    targetApp: frontApp
                )
                return
            }
            if rule.dailyLimitMinutes > 0 && !hasFiveMoreGrace {
                let used = dailyActiveSeconds[bundleID] ?? 0
                if used >= Double(rule.dailyLimitMinutes * 60) {
                    presentShield(
                        BlockedContext(
                            identifier: bundleID,
                            title: rule.appName,
                            reason: "Your \(rule.dailyLimitMinutes) min for today is used up.",
                            canGrantFiveMore: !fiveMoreUsedToday.contains(bundleID),
                            isWebsite: false
                        ),
                        targetApp: frontApp
                    )
                    return
                }
            }
        }

        // 2. Check Browser Active Tab URL against Blocked Sites (Safari, Chrome, Brave, Arc, Edge, Vivaldi)
        if Self.browserBundleIDs.contains(bundleID) && !blockedSites.isEmpty {
            if let url = Self.fetchActiveBrowserURL(bundleID: bundleID),
               let reason = activeBlockReason(forURL: url) {
                let domain = BlockedSiteRule.normalizeDomain(url)
                presentShield(
                    BlockedContext(identifier: domain, title: domain, reason: reason, canGrantFiveMore: false, isWebsite: true),
                    targetApp: frontApp
                )
                return
            }
        }
    }

    private func presentShield(_ context: BlockedContext, targetApp: NSRunningApplication) {
        if activeShield == context, shieldWindow?.isVisible == true { return }
        activeShield = context

        let screen = NSScreen.main ?? NSScreen.screens.first
        let rect = screen?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let win = shieldWindow ?? {
            let w = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver - 1
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isOpaque = true
            w.backgroundColor = NSColor(calibratedRed: 0.94, green: 0.93, blue: 0.89, alpha: 1.0)
            shieldWindow = w
            return w
        }()

        win.setFrame(rect, display: true)
        win.contentView = NSHostingView(rootView: BlockerShieldView(
            context: context,
            onGoHome: { [weak self] in
                targetApp.hide()
                self?.dismissShield()
                self?.onGoHomeRequested?()
            },
            onFiveMoreMinutes: { [weak self] in
                self?.grantFiveMoreMinutes(for: context.identifier)
            }
        ))
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func dismissShield() {
        shieldWindow?.orderOut(nil)
        activeShield = nil
    }

    private static func fetchActiveBrowserURL(bundleID: String) -> String? {
        let source: String
        switch bundleID {
        case "com.apple.Safari":
            source = "tell application \"Safari\" to if (count of windows) > 0 then return URL of current tab of front window"
        case "com.google.Chrome":
            source = "tell application \"Google Chrome\" to if (count of windows) > 0 then return URL of active tab of front window"
        case "com.brave.Browser":
            source = "tell application \"Brave Browser\" to if (count of windows) > 0 then return URL of active tab of front window"
        case "company.thebrowser.Browser":
            source = "tell application \"Arc\" to if (count of windows) > 0 then return URL of active tab of front window"
        case "com.microsoft.edgemac":
            source = "tell application \"Microsoft Edge\" to if (count of windows) > 0 then return URL of active tab of front window"
        case "com.vivaldi.Vivaldi":
            source = "tell application \"Vivaldi\" to if (count of windows) > 0 then return URL of active tab of front window"
        default:
            return nil
        }
        var err: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&err)
        return err == nil ? result.stringValue : nil
    }

    // MARK: - Persistence & Helpers

    private func encodeRulesSnapshot() -> Data? {
        struct Snapshot: Codable {
            let appLimits: [AppLimitRule]
            let blockedSites: [BlockedSiteRule]
            let windDown: WindDownSchedule
        }
        return try? JSONEncoder().encode(Snapshot(appLimits: appLimits, blockedSites: blockedSites, windDown: windDown))
    }

    public func saveState() {
        let state = PersistedLimitsState(
            appLimits: appLimits,
            blockedSites: blockedSites,
            windDown: windDown,
            focusSession: focusSession,
            lockTerminalAndActivityMonitor: lockTerminalAndActivityMonitor,
            watchdogEnabled: watchdogEnabled,
            hostsBlockingActive: hostsBlockingActive,
            usageDateKey: usageDateKey,
            dailyActiveSeconds: dailyActiveSeconds,
            fiveMoreUsedToday: fiveMoreUsedToday
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
        if var payload = keychain.load() {
            payload.rulesSnapshotJSON = encodeRulesSnapshot()
            _ = keychain.save(payload)
        }
    }

    private func loadState() {
        if let data = try? Data(contentsOf: stateURL),
           let state = try? JSONDecoder().decode(PersistedLimitsState.self, from: data) {
            appLimits = state.appLimits
            blockedSites = state.blockedSites
            windDown = state.windDown
            focusSession = state.focusSession
            lockTerminalAndActivityMonitor = state.lockTerminalAndActivityMonitor
            watchdogEnabled = state.watchdogEnabled
            hostsBlockingActive = state.hostsBlockingActive
            if state.usageDateKey == Self.todayKey() {
                usageDateKey = state.usageDateKey
                dailyActiveSeconds = state.dailyActiveSeconds
                fiveMoreUsedToday = state.fiveMoreUsedToday
            }
        } else if let payload = keychain.load(), let backup = payload.rulesSnapshotJSON {
            // Tamper recovery: if local file was deleted while Keychain lock existed, restore rules!
            struct Snapshot: Codable {
                let appLimits: [AppLimitRule]
                let blockedSites: [BlockedSiteRule]
                let windDown: WindDownSchedule
            }
            if let snap = try? JSONDecoder().decode(Snapshot.self, from: backup) {
                appLimits = snap.appLimits
                blockedSites = snap.blockedSites
                windDown = snap.windDown
            }
        }
    }

    private static func todayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptQuote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

private struct BlockerShieldView: View {
    let context: BlockedContext
    let onGoHome: () -> Void
    let onFiveMoreMinutes: () -> Void

    @State private var breathingCountdown: Int = 0
    @State private var breathingTimer: Timer?

    var body: some View {
        ZStack {
            Color(red: 0.945, green: 0.933, blue: 0.898).ignoresSafeArea()

            VStack(spacing: 24) {
                Image(systemName: context.isWebsite ? "globe.badge.chevron.backward" : "hourglass")
                    .font(.system(size: 36, weight: .ultraLight))
                    .foregroundStyle(Color(white: 0.22))

                VStack(spacing: 8) {
                    Text(context.title)
                        .font(.system(size: 28, weight: .medium, design: .serif))
                        .foregroundStyle(Color(white: 0.12))
                    Text(context.reason)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color(white: 0.36))
                }

                if breathingCountdown > 0 {
                    VStack(spacing: 8) {
                        Text("Take a slow breath first… \(breathingCountdown)s")
                            .font(.system(size: 14, weight: .medium, design: .serif))
                            .foregroundStyle(Color(white: 0.28))
                        ProgressView(value: Double(10 - breathingCountdown), total: 10.0)
                            .frame(width: 200)
                            .tint(Color(white: 0.22))
                    }
                    .padding(.vertical, 8)
                }

                HStack(spacing: 14) {
                    Button(action: onGoHome) {
                        Text("Go Home")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color(red: 0.96, green: 0.95, blue: 0.92))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.14)))
                    }
                    .buttonStyle(.plain)

                    if context.canGrantFiveMore && breathingCountdown == 0 {
                        Button {
                            startBreathingPause()
                        } label: {
                            Text("5 more minutes")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color(white: 0.20))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color(white: 0.25), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if context.canGrantFiveMore {
                    Text("Once a day. Take a breath first.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(white: 0.48))
                }
            }
            .padding(48)
        }
        .onDisappear { breathingTimer?.invalidate() }
    }

    private func startBreathingPause() {
        breathingCountdown = 10
        breathingTimer?.invalidate()
        breathingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if breathingCountdown > 1 {
                    breathingCountdown -= 1
                } else {
                    breathingTimer?.invalidate()
                    breathingCountdown = 0
                    onFiveMoreMinutes()
                }
            }
        }
    }
}
