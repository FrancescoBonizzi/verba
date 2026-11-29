import Foundation
import Observation

/// The files being transcribed together and what happened to each one. Files added while a batch runs join
/// it; a cancelled batch leaves nothing behind, not even in `onFinish`.
@MainActor
@Observable
public final class TranscriptionBatch {
    public enum Phase: Sendable {
        case idle
        case transcribing
        case done
    }

    public struct Item: Identifiable, Sendable {
        public enum State: Sendable {
            case waiting
            case transcribing
            case done(String)
            case failed(String)
        }

        public let id = UUID()
        public let url: URL
        public internal(set) var state: State
    }

    /// The sentences shown to the user, worded by the app in its own language.
    public struct Messages: Sendable {
        public let localeNotInstalled: String
        public let noSpeech: String
        public let failure: @Sendable (Error) -> String
        public let failureLine: @Sendable (String) -> String

        public init(
            localeNotInstalled: String, noSpeech: String, failure: @escaping @Sendable (Error) -> String,
            failureLine: @escaping @Sendable (String) -> String
        ) {
            self.localeNotInstalled = localeNotInstalled
            self.noSpeech = noSpeech
            self.failure = failure
            self.failureLine = failureLine
        }
    }

    public private(set) var phase = Phase.idle
    public private(set) var items: [Item] = []
    /// Files that are not audio, by name.
    public private(set) var skipped: [String] = []
    /// Receives the batch's text when it ends with something transcribed; never for a cancelled batch.
    public var onFinish: ((String) -> Void)?

    private let engine: any TranscriptionEngine
    private let resolveLocale: @MainActor () async -> Locale?
    private let isAudio: (URL) -> Bool
    private let messages: Messages
    /// Internal for tests, which wait for a batch to end.
    private(set) var worker: Task<Void, Never>?

    public init(
        engine: any TranscriptionEngine, resolveLocale: @escaping @MainActor () async -> Locale?,
        isAudio: @escaping (URL) -> Bool, messages: Messages
    ) {
        self.engine = engine
        self.resolveLocale = resolveLocale
        self.isAudio = isAudio
        self.messages = messages
    }

    public var completedCount: Int {
        items.filter {
            switch $0.state {
            case .done, .failed: true
            case .waiting, .transcribing: false
            }
        }.count
    }

    public var transcribedCount: Int {
        items.filter { if case .done = $0.state { true } else { false } }.count
    }

    public var currentFileName: String? {
        items.first { if case .transcribing = $0.state { true } else { false } }?.url.lastPathComponent
    }

    /// The text of the batch, as it goes to the clipboard and to a single saved file.
    public var text: String {
        let transcripts = items.compactMap { item -> FileTranscript? in
            switch item.state {
            case .done(let text): FileTranscript(source: item.url, outcome: .text(text))
            case .failed(let reason): FileTranscript(source: item.url, outcome: .failed(reason))
            case .waiting, .transcribing: nil
            }
        }
        return BatchTranscript.text(of: transcripts, failureLine: messages.failureLine)
    }

    /// Adds files: they join a running batch, and start a new one after a batch is done.
    public func add(_ urls: [URL]) {
        if phase == .done { reset() }
        for url in urls {
            if isAudio(url) {
                items.append(Item(url: url, state: .waiting))
            } else {
                skipped.append(url.lastPathComponent)
            }
        }
        if worker == nil && !items.isEmpty {
            phase = .transcribing
            worker = Task { await run() }
        } else if phase == .idle && !skipped.isEmpty {
            // Nothing to transcribe: show the skipped files instead of an empty window.
            phase = .done
        }
    }

    /// Stops the batch and forgets it.
    public func reset() {
        worker?.cancel()
        worker = nil
        items = []
        skipped = []
        phase = .idle
    }

    private func run() async {
        // WARNING: every await is followed by a cancellation check. After a reset, a new batch may already be
        // running: a cancelled task that went on would take its files and leave them half done.
        let locale = await resolveLocale()
        if Task.isCancelled { return }
        while let id = items.first(where: { if case .waiting = $0.state { true } else { false } })?.id,
            let url = items.first(where: { $0.id == id })?.url
        {
            guard let locale else {
                update(id, to: .failed(messages.localeNotInstalled))
                continue
            }
            update(id, to: .transcribing)
            let state: Item.State
            do {
                let text = try await engine.transcribe(fileAt: url, locale: locale)
                state = text.isEmpty ? .failed(messages.noSpeech) : .done(text)
            } catch {
                state = .failed(messages.failure(error))
            }
            if Task.isCancelled { return }
            update(id, to: state)
        }
        worker = nil
        phase = .done
        if transcribedCount > 0 { onFinish?(text) }
    }

    private func update(_ id: UUID, to state: Item.State) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = state
    }
}
