import AppKit
import Observation
import UniformTypeIdentifiers
import VerbaKit

/// The app's state: the language, the current batch and the outcome of the last save. It belongs to the app,
/// not to the window: files opened from the Dock or the Quick Action arrive before any view exists, and the
/// work goes on while the window is closed.
@MainActor
@Observable
final class TranscriptionModel {
    /// Nil until the system answers which speech models are installed.
    private(set) var installedLocales: [String]?
    /// The outcome of the last save, shown under the text.
    private(set) var saveMessage: String?

    var language: TranscriptionLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey) }
    }

    /// Set by the window, so that files opened while it is closed bring it back.
    var showWindow: (() -> Void)?

    /// Lazy because its locale lookup refers back to this model.
    @ObservationIgnored private(set) lazy var batch = makeBatch()

    private static let languageKey = "language"

    init() {
        language =
            UserDefaults.standard.string(forKey: Self.languageKey).flatMap(TranscriptionLanguage.init(rawValue:))
            ?? .systemDefault()
        Task { await refreshInstalledLocales() }
    }

    private func makeBatch() -> TranscriptionBatch {
        let batch = TranscriptionBatch(
            engine: AppleSpeechEngine(),
            resolveLocale: { [weak self] in
                guard let self else { return nil }
                await refreshInstalledLocales()
                return locale(for: language)
            },
            isAudio: {
                (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .audio) ?? false
            },
            messages: .init(
                localeNotInstalled: String(
                    localized: "The speech model for this language is not installed on this Mac."),
                noSpeech: String(localized: "No speech was recognized."),
                failure: Self.message(for:),
                failureLine: { String(localized: "Not transcribed: \($0)") }))
        batch.onFinish = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        return batch
    }

    func refreshInstalledLocales() async {
        installedLocales = await AppleSpeechEngine.installedLocaleIdentifiers()
    }

    /// True while the answer is not in yet: a warning that flashes at every launch would be false.
    func isInstalled(_ language: TranscriptionLanguage) -> Bool {
        installedLocales == nil || locale(for: language) != nil
    }

    private func locale(for language: TranscriptionLanguage) -> Locale? {
        language.locale(region: Locale.current.region?.identifier, installed: installedLocales ?? [])
    }

    var canSave: Bool { batch.phase == .done && batch.transcribedCount > 0 }

    func add(_ urls: [URL]) {
        if batch.phase == .done { saveMessage = nil }
        batch.add(urls)
        NSApp.activate()
        if !NSApp.windows.contains(where: \.isVisible) { showWindow?() }
    }

    func reset() {
        saveMessage = nil
        batch.reset()
    }

    private nonisolated static func message(for error: Error) -> String {
        switch error {
        case AppleSpeechEngine.Failure.localeNotInstalled:
            String(localized: "The speech model for this language is not installed on this Mac.")
        // -39 is eofErr: the engine stopped because the audio ends well before the length the file declares.
        case let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == -39:
            String(localized: "The file ends before it should: it may be damaged.")
        case let error as NSError where error.domain == "com.apple.coreaudio.avfaudio":
            String(localized: "This file cannot be read as audio.")
        default:
            error.localizedDescription
        }
    }

    // MARK: - Saving

    func save() {
        guard canSave else { return }
        saveMessage = nil
        let items = batch.items
        if items.count == 1, let item = items.first, case .done(let text) = item.state {
            saveOneFile(
                text, suggestedName: item.url.deletingPathExtension().lastPathComponent + ".txt", near: item.url)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Save the transcripts")
        alert.informativeText = String(localized: "Save all of them in one file, or one file per recording?")
        alert.addButton(withTitle: String(localized: "One File per Recording"))
        alert.addButton(withTitle: String(localized: "One File"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: saveOneFilePerRecording()
        case .alertSecondButtonReturn:
            saveOneFile(batch.text, suggestedName: String(localized: "Transcripts") + ".txt", near: items.first?.url)
        default: break
        }
    }

    private func saveOneFile(_ text: String, suggestedName: String, near source: URL?) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.directoryURL = source?.deletingLastPathComponent()
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // The panel has already asked before replacing a file; atomic, so a failure never leaves it truncated.
            try Data(text.utf8).write(to: url, options: .atomic)
            saveMessage = String(localized: "Saved as \(url.lastPathComponent).")
        } catch {
            saveMessage = error.localizedDescription
        }
    }

    private func saveOneFilePerRecording() {
        let transcribed = batch.items.compactMap { item -> (URL, String)? in
            if case .done(let text) = item.state { (item.url, text) } else { nil }
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Save Here")
        panel.message = String(localized: "Choose the folder for the transcripts.")
        panel.directoryURL = transcribed.first?.0.deletingLastPathComponent()
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        let existingNames = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let plan = FolderOutput.plan(sources: transcribed.map(\.0), existingNames: existingNames)
        var replace = false
        if !plan.existing.isEmpty {
            let alert = NSAlert()
            alert.messageText = String(localized: "Some files already exist")
            alert.informativeText = plan.existing.sorted().joined(separator: "\n")
            // Skip is the default button: Return alone must never overwrite the user's files.
            alert.addButton(withTitle: String(localized: "Skip"))
            alert.addButton(withTitle: String(localized: "Replace")).hasDestructiveAction = true
            replace = alert.runModal() == .alertSecondButtonReturn
        }
        let results = FolderOutput.write(transcribed.map(\.1), plan: plan, in: folder, replaceExisting: replace)
        let written = results.filter { $0 == .written }.count
        var lines = [String(localized: "\(written) files saved in \(folder.lastPathComponent).")]
        let skippedCount = results.filter { $0 == .skipped }.count
        if skippedCount > 0 { lines.append(String(localized: "\(skippedCount) existing files left as they were.")) }
        for case .failed(let reason) in results { lines.append(reason) }
        saveMessage = lines.joined(separator: " ")
    }
}
