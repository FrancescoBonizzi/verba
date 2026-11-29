import Foundation

/// The outcome of transcribing one file of a batch.
public struct FileTranscript: Sendable, Equatable {
    public enum Outcome: Sendable, Equatable {
        case text(String)
        /// Why the file was not transcribed, already worded for the user.
        case failed(String)
    }

    public let source: URL
    public let outcome: Outcome

    public init(source: URL, outcome: Outcome) {
        self.source = source
        self.outcome = outcome
    }
}

/// The text of a whole batch, as it goes to the clipboard and to a single saved file.
public enum BatchTranscript {
    /// One file gives its text alone. Several give each file's name and then its text; a file that failed
    /// keeps its place with `failureLine`, so that the gap is visible wherever the text is pasted.
    public static func text(of transcripts: [FileTranscript], failureLine: (String) -> String) -> String {
        if transcripts.count == 1, case .text(let text) = transcripts[0].outcome { return text }
        return transcripts.map { transcript in
            let body =
                switch transcript.outcome {
                case .text(let text): text
                case .failed(let reason): failureLine(reason)
                }
            return transcript.source.lastPathComponent + "\n" + body
        }
        .joined(separator: "\n\n")
    }
}
