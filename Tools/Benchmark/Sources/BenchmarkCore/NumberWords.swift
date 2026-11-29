/// Spells integers as words, so that "23" from one engine and "ventitré" from another, or from the
/// reference, compare as the same words.
enum NumberWords {
    /// The words for `number`, or nil when it is out of the range spelled here (0 up to 999 999 999).
    static func words(for number: Int, language: TextNormalizer.Language) -> [String]? {
        guard (0..<1_000_000_000).contains(number) else { return nil }
        switch language {
        case .italian: return italian(number)
        case .english: return english(number)
        }
    }

    /// Whether `word` is made only of Italian number parts ("ventitré", "milleduecento") or is an English
    /// number word: used to drop the "e"/"and" between two numbers.
    static func isNumberWord(_ word: String, language: TextNormalizer.Language) -> Bool {
        switch language {
        case .italian: return segments(word, into: italianParts)
        case .english: return englishWords.contains(word)
        }
    }

    // MARK: - Italian

    private static let italianUnits = [
        "zero", "uno", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci", "undici",
        "dodici", "tredici", "quattordici", "quindici", "sedici", "diciassette", "diciotto", "diciannove",
    ]
    private static let italianTens = [
        "", "", "venti", "trenta", "quaranta", "cinquanta", "sessanta", "settanta", "ottanta", "novanta",
    ]

    private static func italian(_ number: Int) -> [String] {
        if number == 0 { return ["zero"] }
        var words: [String] = []
        let millions = number / 1_000_000
        let rest = number % 1_000_000
        if millions == 1 {
            words += ["un", "milione"]
        } else if millions > 1 {
            words += [withFinalAccent(italianCompound(millions)), "milioni"]
        }
        if rest > 0 { words.append(withFinalAccent(italianCompound(rest))) }
        return words
    }

    /// 1…999 999 as one word: "milleduecento", "ventunomila".
    private static func italianCompound(_ number: Int) -> String {
        let thousands = number / 1000
        let rest = number % 1000
        var word = ""
        if thousands == 1 {
            word = "mille"
        } else if thousands > 1 {
            word = italianBelowThousand(thousands) + "mila"
        }
        if rest > 0 { word += italianBelowThousand(rest) }
        return word
    }

    private static func italianBelowThousand(_ number: Int) -> String {
        let hundreds = number / 100
        let rest = number % 100
        var word = ""
        if hundreds > 0 { word += (hundreds == 1 ? "" : italianUnits[hundreds]) + "cento" }
        if rest >= 20 {
            var tens = italianTens[rest / 10]
            let unit = rest % 10
            // "ventuno", "trentotto": the tens lose their vowel before a unit that starts with one.
            if unit == 1 || unit == 8 { tens.removeLast() }
            word += tens + (unit > 0 ? italianUnits[unit] : "")
        } else if rest > 0 {
            word += italianUnits[rest]
        }
        return word
    }

    /// "ventitre" → "ventitré"; "tre" alone has no accent.
    private static func withFinalAccent(_ word: String) -> String {
        word != "tre" && word.hasSuffix("tre") ? String(word.dropLast(3)) + "tré" : word
    }

    private static let italianParts: [String] =
        italianUnits + italianTens.filter { !$0.isEmpty }
        + italianTens.filter { !$0.isEmpty }.map { String($0.dropLast()) }
        + ["un", "tré", "cento", "mille", "mila", "milione", "milioni"]

    /// Whether `word` splits entirely into `parts`.
    private static func segments(_ word: String, into parts: [String]) -> Bool {
        let characters = Array(word)
        guard !characters.isEmpty else { return false }
        var reachable = [Bool](repeating: false, count: characters.count + 1)
        reachable[0] = true
        for start in 0..<characters.count where reachable[start] {
            for part in parts {
                let end = start + part.count
                if end <= characters.count && String(characters[start..<end]) == part { reachable[end] = true }
            }
        }
        return reachable[characters.count]
    }

    // MARK: - English

    private static let englishUnits = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ]
    private static let englishTens = [
        "", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
    ]
    private static let englishWords = Set(
        englishUnits + englishTens.filter { !$0.isEmpty } + ["hundred", "thousand", "million"]
    )

    private static func english(_ number: Int) -> [String] {
        if number == 0 { return ["zero"] }
        var words: [String] = []
        let millions = number / 1_000_000
        let thousands = number / 1000 % 1000
        let rest = number % 1000
        if millions > 0 { words += englishBelowThousand(millions) + ["million"] }
        if thousands > 0 { words += englishBelowThousand(thousands) + ["thousand"] }
        if rest > 0 { words += englishBelowThousand(rest) }
        return words
    }

    private static func englishBelowThousand(_ number: Int) -> [String] {
        let hundreds = number / 100
        let rest = number % 100
        var words: [String] = []
        if hundreds > 0 { words += [englishUnits[hundreds], "hundred"] }
        if rest >= 20 {
            words.append(englishTens[rest / 10])
            if rest % 10 > 0 { words.append(englishUnits[rest % 10]) }
        } else if rest > 0 {
            words.append(englishUnits[rest])
        }
        return words
    }
}
