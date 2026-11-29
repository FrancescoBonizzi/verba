import Foundation
import Testing

@testable import BenchmarkCore

struct TextNormalizerTests {
    let italian = TextNormalizer(language: .italian)

    @Test func splitsElisionsKeepsAccentsAndDropsFillers() {
        #expect(italian.words("L'ora è già, ehm, passata. E poi?") == ["l", "ora", "è", "già", "passata", "e", "poi"])
    }

    // An engine that writes digits and a reference that spells them must not differ by those words.
    @Test func digitsAndSpelledNumbersCompareEqual() {
        #expect(italian.words("23 1200") == italian.words("ventitré e milleduecento"))
        #expect(
            italian.words("21, 28, 103, 1.200 e 2000000") == [
                "ventuno", "ventotto", "centotré", "milleduecento", "due", "milioni",
            ])
        let english = TextNormalizer(language: .english)
        #expect(english.words("105 dollars") == english.words("one hundred and five dollars"))
    }

    // A writer's elision or a spoken "e" inside a number is not a transcription error.
    @Test func comparesNumbersWhateverTheirSpelling() {
        #expect(italian.words("centotto e ventunmila") == italian.words("centootto ventunomila"))
        #expect(italian.words("duemila e cinquecento euro") == italian.words("2500 euro"))
        #expect(italian.words("un caffè") == ["un", "caffè"])
    }

    @Test func keepsTheConjunctionOutsideNumbers() {
        #expect(italian.words("pane e latte") == ["pane", "e", "latte"])
    }
}

struct ScoringTests {
    @Test func countsSubstitutionsDeletionsAndInsertions() {
        let score = NoteScore(reference: ["a", "b", "c", "d"], hypothesis: ["a", "x", "c", "d", "e"])
        #expect(score.wordErrors == 2)
        #expect(score.referenceWords == 4)
    }

    // Averaging per-note rates would give 25% here and let a two-word note weigh as much as the rest.
    @Test func weighsNotesByTheirLength() {
        let rates = ErrorRates([
            NoteScore(referenceWords: 2, wordErrors: 1, referenceCharacters: 10, characterErrors: 1),
            NoteScore(referenceWords: 8, wordErrors: 0, referenceCharacters: 40, characterErrors: 0),
        ])
        #expect(rates?.wordErrorRate == 0.1)
    }

    @Test func flagsOnlyRepetitionsTheSpeakerDidNotMake() {
        let loop = Array(repeating: ["ciao", "a", "tutti"], count: 3).flatMap { $0 }
        #expect(
            Hallucination.repeatedTrigrams(hypothesis: loop, reference: ["ciao", "a", "tutti"]) == ["ciao a tutti"])
        #expect(Hallucination.repeatedTrigrams(hypothesis: loop, reference: loop).isEmpty)
    }
}

struct CorpusTests {
    // A recording without its reference would otherwise count as all deletions, and a misnamed .txt would
    // go unnoticed.
    @Test func pairsRecordingsWithReferencesByName() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("silence"), withIntermediateDirectories: true)
        for name in ["10.ogg", "2.ogg", "2.txt", "1.ogg", "1.txt", "11.txt", "silence/noise.wav"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(name))
        }

        let corpus = try Corpus(at: root)

        #expect(corpus.notes.map(\.name) == ["1", "2"])
        #expect(corpus.unreferenced.map(\.lastPathComponent) == ["10.ogg"])
        #expect(corpus.orphanReferences.map(\.lastPathComponent) == ["11.txt"])
        #expect(corpus.silence.map(\.lastPathComponent) == ["noise.wav"])
    }

    @Test func refusesTwoRecordingsWithTheSameName() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["note.ogg", "note.m4a", "note.txt"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(name))
        }
        #expect(throws: Corpus.Failure.self) { try Corpus(at: root) }
    }
}

struct OutputFolderTests {
    // A report written through a link into a repository would leave transcripts one `git add` away.
    @Test func seesARepositoryThroughASymbolicLink() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repo")
        try FileManager.default.createDirectory(
            at: repository.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: repository.appendingPathComponent("docs"), withIntermediateDirectories: true)
        let link = root.appendingPathComponent("out")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: repository.appendingPathComponent("docs"))

        #expect(OutputFolder.repository(containing: link.appendingPathComponent("not-yet-created")) != nil)
        #expect(OutputFolder.repository(containing: root.appendingPathComponent("elsewhere")) == nil)
    }
}
