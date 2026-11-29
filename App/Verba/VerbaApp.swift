import AppKit
import SwiftUI

@main
struct VerbaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Verba", id: "main") {
            ContentView(model: delegate.model)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .saveItem) {
                Button("Save as Text…") { delegate.model.save() }
                    .keyboardShortcut("s")
                    .disabled(!delegate.model.canSave)
            }
        }
    }
}

/// Receives the files opened from the Dock, from Finder's "Open With" and from the Quick Action.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // NOTE: created with the delegate, because application(_:open:) arrives before
    // applicationDidFinishLaunching when the app is launched with files (seen on macOS 27.2).
    let model = TranscriptionModel()

    func application(_ application: NSApplication, open urls: [URL]) {
        model.add(urls)
    }

    /// A model installed in System Settings while Verba was open shows up when the user comes back.
    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await model.refreshInstalledLocales() }
    }

    /// Closing the window does not stop a batch: its text still reaches the clipboard.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
