import Foundation

/// Errors of one note against its reference, in words and in characters.
public struct NoteScore: Sendable, Codable, Equatable {
    public let referenceWords: Int
    public let wordErrors: Int
    public let referenceCharacters: Int
    public let characterErrors: Int

    public init(referenceWords: Int, wordErrors: Int, referenceCharacters: Int, characterErrors: Int) {
        self.referenceWords = referenceWords
        self.wordErrors = wordErrors
        self.referenceCharacters = referenceCharacters
        self.characterErrors = characterErrors
    }

    /// Scores already-normalized words. Characters are those of the words joined by single spaces.
    public init(reference: [String], hypothesis: [String]) {
        let referenceText = Array(reference.joined(separator: " "))
        self.init(
            referenceWords: reference.count,
            wordErrors: Self.editDistance(reference, hypothesis),
            referenceCharacters: referenceText.count,
            characterErrors: Self.editDistance(referenceText, Array(hypothesis.joined(separator: " ")))
        )
    }

    /// Substitutions + deletions + insertions (Levenshtein).
    static func editDistance<Element: Equatable>(_ reference: [Element], _ hypothesis: [Element]) -> Int {
        if reference.isEmpty { return hypothesis.count }
        var previous = Array(0...reference.count)
        var current = previous
        for (row, word) in hypothesis.enumerated() {
            current[0] = row + 1
            for column in 1...reference.count {
                let substitution = previous[column - 1] + (reference[column - 1] == word ? 0 : 1)
                current[column] = min(substitution, previous[column] + 1, current[column - 1] + 1)
            }
            swap(&previous, &current)
        }
        return previous[reference.count]
    }
}

/// Corpus-level error rates: total errors over total reference length, so a long note weighs more than a
/// short one (an average of per-note rates would let a three-word note count as much as a minute of speech).
public struct ErrorRates: Sendable, Codable, Equatable {
    public let wordErrorRate: Double
    public let characterErrorRate: Double

    public init?(_ scores: [NoteScore]) {
        let words = scores.reduce(0) { $0 + $1.referenceWords }
        let characters = scores.reduce(0) { $0 + $1.referenceCharacters }
        guard words > 0, characters > 0 else { return nil }
        wordErrorRate = Double(scores.reduce(0) { $0 + $1.wordErrors }) / Double(words)
        characterErrorRate = Double(scores.reduce(0) { $0 + $1.characterErrors }) / Double(characters)
    }
}

/// A 95% percentile bootstrap interval of the corpus word error rate, resampling whole notes.
public enum Bootstrap {
    public static func wordErrorRateInterval(
        _ scores: [NoteScore], iterations: Int = 2000, seed: UInt64 = 0x5EED
    ) -> ClosedRange<Double>? {
        guard !scores.isEmpty else { return nil }
        var generator = SplitMix64(seed: seed)
        var rates: [Double] = []
        rates.reserveCapacity(iterations)
        for _ in 0..<iterations {
            var words = 0
            var errors = 0
            for _ in scores.indices {
                let score = scores[Int.random(in: scores.indices, using: &generator)]
                words += score.referenceWords
                errors += score.wordErrors
            }
            if words > 0 { rates.append(Double(errors) / Double(words)) }
        }
        guard !rates.isEmpty else { return nil }
        rates.sort()
        let low = rates[Int(Double(rates.count - 1) * 0.025)]
        let high = rates[Int(Double(rates.count - 1) * 0.975)]
        return low...high
    }
}

/// Signs of an engine inventing text: a loop that repeats a phrase.
public enum Hallucination {
    /// The 3-grams that occur at least three times in `hypothesis` and more often than in `reference`.
    public static func repeatedTrigrams(hypothesis: [String], reference: [String]) -> [String] {
        let inHypothesis = trigramCounts(hypothesis)
        let inReference = trigramCounts(reference)
        return inHypothesis.filter { $0.value >= 3 && $0.value > inReference[$0.key, default: 0] }
            .keys.sorted()
    }

    private static func trigramCounts(_ words: [String]) -> [String: Int] {
        guard words.count >= 3 else { return [:] }
        var counts: [String: Int] = [:]
        for start in 0...(words.count - 3) {
            counts[words[start..<start + 3].joined(separator: " "), default: 0] += 1
        }
        return counts
    }
}

/// A seeded generator, so the same corpus always gives the same interval.
/// https://prng.di.unimi.it/splitmix64.c
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
