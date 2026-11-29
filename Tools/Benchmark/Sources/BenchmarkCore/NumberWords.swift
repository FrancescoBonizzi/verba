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

    /// Whether `word` is a number word ("ventitré", "milleduecento", "milioni", "twenty"): used to drop the
    /// "e"/"and" between two numbers.
    static func isNumberWord(_ word: String, language: TextNormalizer.Language) -> Bool {
        switch language {
        case .italian: return word == "milione" || word == "milioni" || italianValue(word) != nil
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

    /// One spelling per Italian number below a million, whatever elision the writer chose: "centotto" and
    /// "centootto", "ventunmila" and "ventunomila" become the same word.
    static func canonicalItalian(_ value: Int) -> String {
        value == 0 ? "zero" : withFinalAccent(italianCompound(value))
    }

    /// The value of a one-word Italian number below a million ("duemilacinquecento" → 2500), or nil.
    static func italianValue(_ word: String) -> Int? {
        guard let parts = italianParts(of: Array(word)) else { return nil }
        var total = 0
        var current = 0
        for part in parts {
            switch part {
            case "cento", "cent": current = max(current, 1) * 100
            case "mille":
                guard total == 0, current == 0 else { return nil }
                total = 1000
            case "mila":
                guard total == 0, current > 1 else { return nil }
                total = current * 1000
                current = 0
            default: current += italianPartValues[part] ?? 0
            }
        }
        return total + current
    }

    private static let italianPartValues: [String: Int] = {
        var values: [String: Int] = ["un": 1, "tré": 3]
        for (value, unit) in italianUnits.enumerated() { values[unit] = value }
        for (index, tens) in italianTens.enumerated() where !tens.isEmpty {
            values[tens] = index * 10
            values[String(tens.dropLast())] = index * 10
        }
        return values
    }()

    private static let italianParts = Array(italianPartValues.keys) + ["cento", "cent", "mille", "mila"]

    /// `characters` split entirely into number parts, or nil.
    private static func italianParts(of characters: [Character]) -> [String]? {
        guard !characters.isEmpty else { return nil }
        // reached[end] is the part that ends there on some full split of the prefix.
        var reached = [String?](repeating: nil, count: characters.count + 1)
        reached[0] = ""
        for start in 0..<characters.count where reached[start] != nil {
            for part in italianParts {
                let end = start + part.count
                if end <= characters.count, reached[end] == nil, String(characters[start..<end]) == part {
                    reached[end] = part
                }
            }
        }
        var parts: [String] = []
        var end = characters.count
        while end > 0 {
            guard let part = reached[end] else { return nil }
            parts.insert(part, at: 0)
            end -= part.count
        }
        return parts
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
