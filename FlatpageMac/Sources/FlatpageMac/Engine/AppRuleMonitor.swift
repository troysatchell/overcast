import AppKit
import FlatpageCore
import Foundation

/// Monitors the frontmost macOS application (zero permissions) to enforce App Exclusion & Allowlist rules.
@MainActor
public final class AppRuleMonitor: ObservableObject {
    @Published public var mode: AppRuleMode = .excludeListed
    @Published public var excludedApps: [AppRuleEntry] = AppRuleEntry.defaultExcluded
    @Published public var allowedApps: [AppRuleEntry] = AppRuleEntry.defaultAllowlist
    @Published public private(set) var frontmostBundleID: String = ""
    @Published public private(set) var frontmostAppName: String = ""
    @Published public private(set) var isPausedByAppRule: Bool = false

    public var onRuleEvaluationChanged: (() -> Void)?

    private nonisolated(unsafe) var observer: NSObjectProtocol?
    private let ownBundleID = Bundle.main.bundleIdentifier ?? "com.overcast.paper"

    public init() {
        updateFrontmost(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                self?.updateFrontmost(app)
            }
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    public func toggleCurrentAppRule() {
        guard !frontmostBundleID.isEmpty, frontmostBundleID != ownBundleID else { return }
        switch mode {
        case .excludeListed:
            if excludedApps.contains(where: { $0.bundleIdentifier == frontmostBundleID }) {
                excludedApps.removeAll { $0.bundleIdentifier == frontmostBundleID }
            } else {
                excludedApps.append(AppRuleEntry(bundleIdentifier: frontmostBundleID, displayName: frontmostAppName))
            }
        case .allowOnlyListed:
            if allowedApps.contains(where: { $0.bundleIdentifier == frontmostBundleID }) {
                allowedApps.removeAll { $0.bundleIdentifier == frontmostBundleID }
            } else {
                allowedApps.append(AppRuleEntry(bundleIdentifier: frontmostBundleID, displayName: frontmostAppName))
            }
        }
        evaluate()
    }

    public func isCurrentAppInActiveList() -> Bool {
        switch mode {
        case .excludeListed:
            return excludedApps.contains { $0.bundleIdentifier == frontmostBundleID }
        case .allowOnlyListed:
            return allowedApps.contains { $0.bundleIdentifier == frontmostBundleID }
        }
    }

    public func evaluate() {
        let shouldPause: Bool
        if frontmostBundleID.isEmpty || frontmostBundleID == ownBundleID {
            shouldPause = false
        } else {
            switch mode {
            case .excludeListed:
                shouldPause = excludedApps.contains { $0.bundleIdentifier == frontmostBundleID }
            case .allowOnlyListed:
                shouldPause = !allowedApps.contains { $0.bundleIdentifier == frontmostBundleID }
            }
        }
        if shouldPause != isPausedByAppRule {
            isPausedByAppRule = shouldPause
            onRuleEvaluationChanged?()
        }
    }

    private func updateFrontmost(_ app: NSRunningApplication?) {
        guard let app, let bid = app.bundleIdentifier else { return }
        // Don't overwrite the tracked target app when the user clicks Flatpage's own menu bar popover
        if bid == ownBundleID { return }
        frontmostBundleID = bid
        frontmostAppName = app.localizedName ?? bid
        evaluate()
    }
}
