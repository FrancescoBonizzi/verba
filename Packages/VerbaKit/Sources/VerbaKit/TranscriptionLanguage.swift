import Foundation

/// The languages Verba transcribes. The user picks one explicitly: guessing the language of a short voice
/// note goes wrong too often.
public enum TranscriptionLanguage: String, CaseIterable, Sendable {
    case italian = "it"
    case english = "en"

    /// Italian when the user's first preferred language is Italian, English otherwise.
    public static func systemDefault(preferredLanguages: [String] = Locale.preferredLanguages) -> Self {
        preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier } == "it"
            ? .italian : .english
    }

    /// The installed model locale to use for this language, or nil when none is installed.
    ///
    /// Chosen here rather than with `SpeechTranscriber.supportedLocale(equivalentTo:)`, which answered
    /// `en-US` and then `en-ZA` for "en" in two runs on the same Mac (macOS 27.2): a voice note must not change
    /// model from one run to the next.
    /// - Parameters:
    ///   - region: the user's region, as in `Locale.current.region`; English prefers `en-<region>`.
    ///   - installed: BCP 47 identifiers of the installed models, such as `it-IT`.
    public func locale(region: String?, installed: [String]) -> Locale? {
        let preferred: [String] =
            switch self {
            case .italian: ["it-IT"]
            case .english: (region.map { ["en-\($0)"] } ?? []) + ["en-US", "en-GB"]
            }
        let installedForLanguage = installed.filter {
            Locale(identifier: $0).language.languageCode?.identifier == rawValue
        }
        let chosen =
            preferred.first { installedForLanguage.contains($0) } ?? installedForLanguage.sorted().first
        return chosen.map { Locale(identifier: $0) }
    }
}
