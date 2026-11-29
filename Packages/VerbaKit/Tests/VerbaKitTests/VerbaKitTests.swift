import Foundation
import Testing

@testable import VerbaKit

struct TranscriptionLanguageTests {
    @Test func defaultsToTheSystemLanguage() {
        #expect(TranscriptionLanguage.systemDefault(preferredLanguages: ["it-IT", "en-US"]) == .italian)
        #expect(TranscriptionLanguage.systemDefault(preferredLanguages: ["fr-FR"]) == .english)
    }

    // The framework's own mapping picked it-CH, en-NZ, en-US and en-ZA on the same Mac: the model must not
    // depend on which one it answers today.
    @Test func picksAStableInstalledLocale() {
        #expect(
            TranscriptionLanguage.italian.locale(region: "IT", installed: ["it-CH", "it-IT"])?.identifier == "it-IT")
        #expect(
            TranscriptionLanguage.english.locale(region: "GB", installed: ["en-US", "en-GB", "it-IT"])?.identifier
                == "en-GB")
        #expect(TranscriptionLanguage.english.locale(region: "IT", installed: ["it-IT"]) == nil)
    }
}

struct BatchTranscriptTests {
    // A failed file must leave a visible gap, not disappear from what the user pastes.
    @Test func keepsTheFilesThatFailed() {
        let text = BatchTranscript.text(
            of: [
                FileTranscript(source: URL(fileURLWithPath: "/a/one.ogg"), outcome: .text("ciao")),
                FileTranscript(source: URL(fileURLWithPath: "/a/two.m4a"), outcome: .failed("broken")),
            ],
            failureLine: { "Not transcribed: \($0)" })
        #expect(text == "one.ogg\nciao\n\ntwo.m4a\nNot transcribed: broken")
    }
}

// A class for its deinit: Swift Testing creates one instance per test, so each test cleans its own folder.
final class FolderOutputTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func sources(_ names: String...) -> [URL] {
        names.map { URL(fileURLWithPath: "/notes/\($0)") }
    }

    // The Mac's file system ignores case and Unicode composition: comparing plain strings would write two
    // transcripts to one file.
    @Test func neverGivesTwoSourcesTheSameFile() {
        let decomposed = "citta\u{0300}.ogg"
        let plan = FolderOutput.plan(
            sources: sources("Nota.ogg", "nota.m4a", "nota 2.ogg", "città.m4a", decomposed), existingNames: [])
        #expect(plan.names == ["Nota.txt", "nota 2.txt", "nota 2 2.txt", "città.txt", "citta\u{0300} 2.txt"])
    }

    @Test func numbersAroundFilesAlreadyInTheFolder() {
        let plan = FolderOutput.plan(
            sources: sources("nota.ogg", "nota.m4a"), existingNames: ["NOTA.txt", "nota 2.txt"])
        #expect(plan.names == ["nota.txt", "nota 3.txt"])
        #expect(plan.existing == ["nota.txt"])
    }

    // Between the question and the write, a new file may appear: the user never agreed to replace it.
    @Test func replacesOnlyWhatTheUserConfirmed() throws {
        try Data("old".utf8).write(to: folder.appendingPathComponent("a.txt"))
        let plan = FolderOutput.plan(sources: sources("a.ogg", "b.ogg"), existingNames: ["a.txt"])
        try Data("appeared".utf8).write(to: folder.appendingPathComponent("b.txt"))

        let results = FolderOutput.write(["new a", "new b"], plan: plan, in: folder, replaceExisting: true)

        #expect(results[0] == .written)
        #expect(try String(contentsOf: folder.appendingPathComponent("a.txt"), encoding: .utf8) == "new a")
        #expect(results[1] != .written)
        #expect(try String(contentsOf: folder.appendingPathComponent("b.txt"), encoding: .utf8) == "appeared")
    }

    @Test func skipsExistingFilesWhenAsked() throws {
        try Data("old".utf8).write(to: folder.appendingPathComponent("a.txt"))
        let plan = FolderOutput.plan(sources: sources("a.ogg"), existingNames: ["a.txt"])

        #expect(FolderOutput.write(["new"], plan: plan, in: folder, replaceExisting: false) == [.skipped])
        #expect(try String(contentsOf: folder.appendingPathComponent("a.txt"), encoding: .utf8) == "old")
    }
}
