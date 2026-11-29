import Foundation
import Testing

@testable import VerbaKit

/// Suspends whoever waits until it is opened.
private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Returns "text of <file name>" once `release` is open, telling `started` when a transcription begins. It
/// ignores cancellation on purpose, like a stream that just ends: the batch must not trust its result.
private struct FakeEngine: TranscriptionEngine {
    let id = "fake"
    let started = Gate()
    let release = Gate()

    func transcribe(fileAt url: URL, locale: Locale) async throws -> String {
        await started.open()
        await release.wait()
        return "text of \(url.lastPathComponent)"
    }
}

@MainActor
struct TranscriptionBatchTests {
    private let engine = FakeEngine()
    private let localeGate = Gate()

    private func batch(waitingForLocale: Bool = false) -> TranscriptionBatch {
        let gate = localeGate
        return TranscriptionBatch(
            engine: engine,
            resolveLocale: {
                if waitingForLocale { await gate.wait() }
                return Locale(identifier: "it-IT")
            },
            isAudio: { $0.pathExtension == "ogg" },
            messages: .init(
                localeNotInstalled: "not installed", noSpeech: "no speech", failure: { _ in "failed" },
                failureLine: { "Not transcribed: \($0)" }))
    }

    private func file(_ name: String) -> URL { URL(fileURLWithPath: "/notes/\(name)") }

    // A cancelled batch whose engine still returns text must not reach the clipboard.
    @Test func cancelledBatchFinishesNothing() async {
        let batch = batch()
        var finished: [String] = []
        batch.onFinish = { finished.append($0) }

        batch.add([file("a.ogg")])
        await engine.started.wait()
        let cancelled = batch.worker
        batch.reset()
        await engine.release.open()
        await cancelled?.value

        #expect(finished.isEmpty)
        #expect(batch.phase == .idle)
        #expect(batch.items.isEmpty)
    }

    @Test func filesAddedDuringABatchJoinIt() async {
        let batch = batch()
        var finished: [String] = []
        batch.onFinish = { finished.append($0) }

        batch.add([file("a.ogg"), file("notes.pdf")])
        await engine.started.wait()
        batch.add([file("b.ogg")])
        await engine.release.open()
        await batch.worker?.value

        #expect(finished == ["a.ogg\ntext of a.ogg\n\nb.ogg\ntext of b.ogg"])
        #expect(batch.skipped == ["notes.pdf"])
    }

    // Cancelling while the batch still looks up the model, then dropping new files: the old task must not
    // wake up and take the new files, which would stay "transcribing" forever and out of the text.
    @Test func aCancelledBatchDoesNotTakeTheNextOne() async {
        let batch = batch(waitingForLocale: true)
        var finished: [String] = []
        batch.onFinish = { finished.append($0) }

        batch.add([file("a.ogg")])
        let cancelled = batch.worker
        batch.reset()
        batch.add([file("b.ogg")])
        await engine.release.open()
        await localeGate.open()
        await cancelled?.value
        await batch.worker?.value

        #expect(finished == ["text of b.ogg"])
        #expect(batch.phase == .done)
    }
}
