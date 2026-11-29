import AppKit
import UniformTypeIdentifiers
import os

/// "Transcribe with Verba" in Finder: hands the selected recordings to the app, which does the work. An
/// extension has tight time and memory limits, so the transcription itself does not belong here.
final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        // NOTE: nonisolated(unsafe) because NSExtensionContext and NSItemProvider are not Sendable; once this
        // method returns, only the task below uses them, and nothing else in the extension holds them.
        nonisolated(unsafe) let context = context
        nonisolated(unsafe) let providers = (context.inputItems as? [NSExtensionItem] ?? []).flatMap {
            $0.attachments ?? []
        }
        Task { @MainActor in
            var urls: [URL] = []
            // Every provider is awaited before the request completes: completing earlier ends the extension
            // and the files not loaded yet never reach the app.
            for provider in providers where provider.canLoadObject(ofClass: URL.self) {
                let loaded = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
                }
                guard let url = loaded else { continue }
                // WARNING: only audio. One file of a type the app does not declare makes the whole open fail
                // with kLSAppDoesNotClaimTypeErr, and no file arrives (seen on macOS 27.2).
                let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
                if type?.conforms(to: .audio) == true { urls.append(url) }
            }
            if !urls.isEmpty {
                // Verba.app/Contents/PlugIns/QuickAction.appex: the app that contains this extension, not
                // whichever copy LaunchServices would pick by bundle identifier.
                let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent()
                do {
                    _ = try await NSWorkspace.shared.open(
                        urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                } catch {
                    // The Finder shows nothing when an action fails: the log is the only trace of it.
                    Logger(subsystem: "io.github.francescobonizzi.verba.QuickAction", category: "open")
                        .error(
                            "Could not hand \(urls.count) files to Verba: \(error.localizedDescription, privacy: .public)"
                        )
                }
            }
            context.completeRequest(returningItems: [], completionHandler: nil)
        }
    }
}
