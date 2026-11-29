import AVFoundation
import AppKit
import Observation
import UniformTypeIdentifiers
import VerbaKit

/// What the window shows: the batch of files being transcribed, and what happened to each one. It belongs to
/// the app, not to the window: files opened from the Dock or the Quick Action arrive before any view exists,
/// and the work goes on while the window is closed.
@MainActor
@Observable
final class TranscriptionModel {
    enum Phase {
        case idle
        case transcribing
        case done
    }

    struct Item: Identifiable {
        enum State {
            case waiting
            case transcribing
            case done(String)
            case failed(String)
        }

        let id = UUID()
        let url: URL
        var state: State
    }

    private(set) var phase = Phase.idle
    private(set) var items: [Item] = []
    /// Files of the batch that are not audio, by name.
    private(set) var skipped: [String] = []
    private(set) var installedLocales: [String] = []
    /// The outcome of the last save, shown under the text.
    private(set) var saveMessage: String?

    var language: TranscriptionLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey) }
    }

    /// Set by the window, so that files opened while it is closed bring it back.
    var showWindow: (() -> Void)?

    private static let languageKey = "language"
    private let engine = AppleSpeechEngine()
    private var worker: Task<Void, Never>?

    init() {
        language =
            UserDefaults.standard.string(forKey: Self.languageKey).flatMap(TranscriptionLanguage.init(rawValue:))
            ?? .systemDefault()
        Task { await refreshInstalledLocales() }
    }

    func refreshInstalledLocales() async {
        installedLocales = await AppleSpeechEngine.installedLocaleIdentifiers()
    }

    func isInstalled(_ language: TranscriptionLanguage) -> Bool {
        language.locale(region: Locale.current.region?.identifier, installed: installedLocales) != nil
    }

    var completedCount: Int {
        items.filter {
            switch $0.state {
            case .done, .failed: true
            case .waiting, .transcribing: false
            }
        }.count
    }

    var transcribedCount: Int {
        items.filter { if case .done = $0.state { true } else { false } }.count
    }

    var currentFileName: String? {
        items.first { if case .transcribing = $0.state { true } else { false } }?.url.lastPathComponent
    }

    var canSave: Bool { phase == .done && transcribedCount > 0 }

    /// The text that went to the clipboard.
    var combinedText: String {
        BatchTranscript.text(of: transcripts, failureLine: { String(localized: "Not transcribed: \($0)") })
    }

    private var transcripts: [FileTranscript] {
        items.compactMap { item in
            switch item.state {
            case .done(let text): FileTranscript(source: item.url, outcome: .text(text))
            case .failed(let reason): FileTranscript(source: item.url, outcome: .failed(reason))
            case .waiting, .transcribing: nil
            }
        }
    }

    // MARK: - Batch

    /// Adds files to the batch. While a batch runs they join it; after it is done they start a new one.
    func add(_ urls: [URL]) {
        if phase == .done { reset() }
        for url in urls {
            if Self.isAudio(url) {
                items.append(Item(url: url, state: .waiting))
            } else {
                skipped.append(url.lastPathComponent)
            }
        }
        if phase == .idle && items.isEmpty && !skipped.isEmpty {
            // Nothing to transcribe: show the skipped files instead of an empty batch.
            phase = .done
        } else if worker == nil && !items.isEmpty {
            phase = .transcribing
            worker = Task { await run() }
        }
        NSApp.activate()
        if !NSApp.windows.contains(where: \.isVisible) { showWindow?() }
    }

    func cancel() {
        worker?.cancel()
        reset()
    }

    func reset() {
        worker?.cancel()
        worker = nil
        items = []
        skipped = []
        saveMessage = nil
        phase = .idle
    }

    private func run() async {
        await refreshInstalledLocales()
        while let id = items.first(where: { if case .waiting = $0.state { true } else { false } })?.id {
            update(id, to: .transcribing)
            guard let url = items.first(where: { $0.id == id })?.url else { return }
            guard
                let locale = language.locale(region: Locale.current.region?.identifier, installed: installedLocales)
            else {
                update(
                    id,
                    to: .failed(String(localized: "The speech model for this language is not installed on this Mac.")))
                continue
            }
            do {
                let text = try await engine.transcribe(fileAt: url, locale: locale)
                update(id, to: text.isEmpty ? .failed(String(localized: "No speech was recognized.")) : .done(text))
            } catch is CancellationError {
                return
            } catch {
                update(id, to: .failed(Self.message(for: error)))
            }
            // A cancelled batch was already cleared: nothing of it may reach the clipboard.
            if Task.isCancelled { return }
        }
        worker = nil
        phase = .done
        if transcribedCount > 0 {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(combinedText, forType: .string)
        }
    }

    private func update(_ id: UUID, to state: Item.State) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = state
    }

    private static func isAudio(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .audio) ?? false
    }

    private static func message(for error: Error) -> String {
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
            saveOneFile(combinedText, suggestedName: String(localized: "Transcripts") + ".txt", near: items.first?.url)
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
        let transcribed = items.compactMap { item -> (URL, String)? in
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
