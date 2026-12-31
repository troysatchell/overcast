import AppKit
import FlatpageCore
import SwiftUI

@MainActor
final class FlatpageAppDelegate: NSObject, NSApplicationDelegate {
    weak var controller: FlatpageController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.shutdownCleanly()
    }
}

@main
struct FlatpageMacApp: App {
    @NSApplicationDelegateAdaptor(FlatpageAppDelegate.self) private var appDelegate
    @StateObject private var controller = FlatpageController()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(controller: controller)
                .onAppear {
                    appDelegate.controller = controller
                }
        } label: {
            Image(systemName: controller.isEnabled && !controller.isTrueColorPeek && !controller.isSnoozedNow
                  ? "doc.plaintext.fill"
                  : "doc.plaintext")
                .accessibilityLabel("Flatpage")
        }
        .menuBarExtraStyle(.window)
    }
}
