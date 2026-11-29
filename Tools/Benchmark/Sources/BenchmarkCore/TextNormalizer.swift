import Foundation

/// Turns a transcript into the words that are compared, identically for the reference and for every engine:
/// Unicode NFC, lowercase, punctuation removed with the apostrophe turned into a space (`l'ora` → `l ora`),
/// accents kept (`e` and `è` differ), digits spelled as words, the `e`/`and` between two numbers dropped,
/// Italian numbers respelled one way with thousands joined to the hundreds after them, fillers and
/// interjections removed. Ordinals and decimals are not converted.
public struct TextNormalizer: Sendable {
    public enum Language: String, Sendable, Codable {
        case italian = "it"
        case english = "en"
    }

    public let language: Language

    public init(language: Language) {
        self.language = language
    }

    /// The normalizer for `locale`, or nil when its language is not one the benchmark handles.
    public init?(locale: Locale) {
        guard let code = locale.language.languageCode?.identifier, let language = Language(rawValue: code) else {
            return nil
        }
        self.init(language: language)
    }

    public func words(_ text: String) -> [String] {
        var text = text.precomposedStringWithCanonicalMapping
            .lowercased(with: Locale(identifier: language.rawValue))
        text = joiningDigitGroups(text)

        // Apostrophes become spaces ("l'ora" → "l ora"), like every other punctuation mark; letters keep their
        // accents, so "e" and "è" stay different words.
        let scalars = text.unicodeScalars.map { scalar -> Character in
            scalar.properties.isAlphabetic || scalar.properties.numericType == .decimal ? Character(scalar) : " "
        }
        let tokens = String(scalars).split(separator: " ").map(String.init)

        let spelled = tokens.flatMap { token -> [String] in
            guard token.allSatisfy(\.isASCII), let number = Int(token),
                let words = NumberWords.words(for: number, language: language)
            else { return [token] }
            return words
        }
        let words = droppingConjunctionsBetweenNumbers(spelled.filter { !fillers.contains($0) })
        return language == .italian ? canonicalItalianNumbers(words) : words
    }

    /// "centootto" and "centotto", or "duemila e cinquecento" and "2500", must compare equal: every Italian
    /// number word is respelled one way, and thousands are joined to the hundreds that follow them.
    private func canonicalItalianNumbers(_ words: [String]) -> [String] {
        var result: [String] = []
        var previousValue: Int?
        for word in words {
            // "un" is first of all the article: respelled as "uno" it would turn every "un" into a number.
            guard word != "un", let value = NumberWords.italianValue(word) else {
                result.append(word)
                previousValue = nil
                continue
            }
            if let previous = previousValue, previous >= 1000, previous % 1000 == 0, value < 1000 {
                result[result.count - 1] = NumberWords.canonicalItalian(previous + value)
                previousValue = nil
            } else {
                result.append(NumberWords.canonicalItalian(value))
                previousValue = value
            }
        }
        return result
    }

    private var fillers: Set<String> {
        switch language {
        // Interjections too: whether "eh" or "ah" is written down is a transcriber's style, not content (Apple
        // drops them, a hand-made reference keeps them).
        case .italian: ["ehm", "ehmm", "uhm", "mmh", "mhm", "mm", "mmm", "hmm", "eh", "ah", "oh"]
        case .english: ["um", "umm", "uh", "uhm", "erm", "hmm", "mm", "mmm"]
        }
    }

    /// "1.200" (Italian) or "1,200" (English) is one number, not two.
    private func joiningDigitGroups(_ text: String) -> String {
        let separator = language == .italian ? "\\." : ","
        guard let pattern = try? NSRegularExpression(pattern: "(?<=\\d)\(separator)(?=\\d{3}(?!\\d))") else {
            preconditionFailure("the digit-group pattern is a constant and compiles")
        }
        return pattern.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }

    /// "ventitré e milleduecento" and "23 1200" must compare equal: engines that write digits drop the
    /// conjunction, so it is dropped on both sides.
    private func droppingConjunctionsBetweenNumbers(_ words: [String]) -> [String] {
        let conjunction = language == .italian ? "e" : "and"
        return words.indices.compactMap { index in
            let word = words[index]
            if word == conjunction, index > 0, index < words.count - 1,
                NumberWords.isNumberWord(words[index - 1], language: language),
                NumberWords.isNumberWord(words[index + 1], language: language)
            {
                return nil
            }
            return word
        }
    }
}
