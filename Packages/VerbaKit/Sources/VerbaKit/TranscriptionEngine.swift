import Foundation

/// Turns a recording into text. Every engine Verba can use sits behind this, so the benchmark and the app
/// call them the same way.
public protocol TranscriptionEngine: Sendable {
    /// A stable short name, used on the command line and in reports.
    var id: String { get }

    /// Transcribes the whole audio file at `url` in `locale`.
    func transcribe(fileAt url: URL, locale: Locale) async throws -> String
}
