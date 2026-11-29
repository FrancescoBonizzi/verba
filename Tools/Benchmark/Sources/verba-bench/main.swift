import AVFoundation
import BenchmarkCore
import Darwin
import Foundation
import VerbaKit

/// Engines by id. Each runs in its own process invocation, so the process peak memory is that engine's.
let engines: [String: any TranscriptionEngine] = [
    "apple-speech": AppleSpeechEngine()
]

/// System processes that run an engine's model outside ours, whose memory is measured separately.
let helperProcesses: [String: [String]] = [
    "apple-speech": ["localspeechrecognition"]
]

// WARNING: after `engines`: top-level code in main.swift runs in order, and reading it earlier crashes.
let usage = """
    Usage: verba-bench run --engine <id> --corpus <folder> --locale <it_IT|en_US…> --out <folder>

    Transcribes every recording in the corpus with one engine and writes a report (Markdown and JSON) to the
    output folder, which must be outside any git repository: reports hold the transcripts.
    Engines: \(engines.keys.sorted().joined(separator: ", "))
    """

struct NoteResult: Codable {
    let name: String
    let audioSeconds: Double
    let seconds: Double
    let score: NoteScore
    let wordErrorRate: Double?
    let repeatedTrigrams: [String]
    let hypothesis: String
    let normalizedReference: [String]
    let normalizedHypothesis: [String]
}

struct SilenceResult: Codable {
    let name: String
    let audioSeconds: Double
    let seconds: Double
    let hypothesis: String
}

struct Report: Codable {
    let engine: String
    let locale: String
    let date: Date
    let audioSeconds: Double
    let wordErrorRate: Double?
    let characterErrorRate: Double?
    let wordErrorRateInterval95: [Double]?
    /// The first transcription of the process: includes loading the model.
    let coldSeconds: Double?
    let coldNote: String?
    /// Processing time over audio time, for every transcription after the first.
    let warmRealTimeFactor: Double?
    let processPeakBytes: UInt64
    let helperPeakBytes: UInt64?
    let notes: [NoteResult]
    let silence: [SilenceResult]
    let unreferenced: [String]
    let orphanReferences: [String]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func options(_ arguments: [String]) -> [String: String] {
    var result: [String: String] = [:]
    var index = 0
    while index < arguments.count {
        let key = arguments[index]
        guard key.hasPrefix("--"), index + 1 < arguments.count else { fail("Unexpected argument \(key)\n\n\(usage)") }
        result[String(key.dropFirst(2))] = arguments[index + 1]
        index += 2
    }
    return result
}

/// The repository that contains `url`, if any. Reports hold transcripts of private recordings, so they must
/// never land where a `git add` can pick them up.
func repository(containing url: URL) -> URL? {
    var folder = url.standardizedFileURL
    while true {
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) { return folder }
        let parent = folder.deletingLastPathComponent()
        if parent.path == folder.path { return nil }
        folder = parent
    }
}

func audioSeconds(_ url: URL) throws -> Double {
    let file = try AVAudioFile(forReading: url)
    return Double(file.length) / file.processingFormat.sampleRate
}

/// Resident memory of every running process with one of `names`, summed.
func residentBytes(ofProcessesNamed names: [String]) -> UInt64 {
    let capacity = Int(proc_listallpids(nil, 0)) + 64
    var pids = [pid_t](repeating: 0, count: capacity)
    let count = pids.withUnsafeMutableBufferPointer {
        proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size))
    }
    var total: UInt64 = 0
    for pid in pids.prefix(Int(max(count, 0))) where pid > 0 {
        var buffer = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
        let name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        guard names.contains(name) else { continue }
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        if status == 0 { total += info.ri_resident_size }
    }
    return total
}

func processPeakBytes() -> UInt64 {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    // NOTE: on macOS ru_maxrss is in bytes (man getrusage), not in kilobytes as on Linux.
    return UInt64(usage.ru_maxrss)
}

func percent(_ value: Double?) -> String {
    value.map { String(format: "%.1f%%", $0 * 100) } ?? "–"
}

func megabytes(_ bytes: UInt64?) -> String {
    bytes.map { String(format: "%.0f MB", Double($0) / 1_048_576) } ?? "–"
}

func summary(_ report: Report) -> String {
    let interval = report.wordErrorRateInterval95.map { "\(percent($0[0])) – \(percent($0[1]))" } ?? "–"
    let silenceWithText = report.silence.filter { !$0.hypothesis.isEmpty }.count
    let loops = report.notes.filter { !$0.repeatedTrigrams.isEmpty }.count
    var lines = [
        "| Metric | \(report.engine) (\(report.locale)) |",
        "|---|---|",
        "| Notes / audio | \(report.notes.count) / \(String(format: "%.0f s", report.audioSeconds)) |",
        "| WER | \(percent(report.wordErrorRate)) |",
        "| WER 95% interval | \(interval) |",
        "| CER | \(percent(report.characterErrorRate)) |",
        "| Silence clips with text | \(silenceWithText) of \(report.silence.count) |",
        "| Notes with a loop | \(loops) |",
        "| Cold first transcription | \(report.coldSeconds.map { String(format: "%.2f s", $0) } ?? "–") |",
        "| Warm real-time factor | \(report.warmRealTimeFactor.map { String(format: "%.3f", $0) } ?? "–") |",
        "| Peak memory, this process | \(megabytes(report.processPeakBytes)) |",
        "| Peak memory, system helper (sampled) | \(megabytes(report.helperPeakBytes)) |",
        "",
        "| Note | Audio | WER |",
        "|---|---|---|",
    ]
    lines += report.notes.map {
        "| \($0.name) | \(String(format: "%.1f s", $0.audioSeconds)) | \(percent($0.wordErrorRate)) |"
    }
    if !report.unreferenced.isEmpty {
        lines.append("\nLeft out, no reference: \(report.unreferenced.joined(separator: ", "))")
    }
    if !report.orphanReferences.isEmpty {
        lines.append("References without a recording: \(report.orphanReferences.joined(separator: ", "))")
    }
    return lines.joined(separator: "\n")
}

func transcripts(_ report: Report) -> String {
    var lines = ["## Transcripts", ""]
    for note in report.notes {
        lines += ["### \(note.name)", "", note.hypothesis, ""]
        if !note.repeatedTrigrams.isEmpty { lines += ["Loops: \(note.repeatedTrigrams.joined(separator: "; "))", ""] }
    }
    for clip in report.silence where !clip.hypothesis.isEmpty {
        lines += ["### silence/\(clip.name)", "", clip.hypothesis, ""]
    }
    return lines.joined(separator: "\n")
}

// MARK: - Run

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.first == "run" else { fail(usage) }
let option = options(Array(arguments.dropFirst()))
guard let engineID = option["engine"], let engine = engines[engineID] else { fail(usage) }
guard let corpusPath = option["corpus"], let localeID = option["locale"], let outPath = option["out"] else {
    fail(usage)
}
let locale = Locale(identifier: localeID)
guard let normalizer = TextNormalizer(locale: locale) else { fail("Unsupported language: \(localeID)") }
let outFolder = URL(fileURLWithPath: outPath)
if let repository = repository(containing: outFolder) {
    fail("Refusing to write transcripts inside the git repository at \(repository.path). Choose a folder outside it.")
}

let corpus: Corpus
do {
    corpus = try Corpus(at: URL(fileURLWithPath: corpusPath, isDirectory: true))
} catch {
    fail("Cannot read the corpus: \(error)")
}
guard !corpus.notes.isEmpty else { fail("No recording with a reference in \(corpusPath).") }

let sampler = Task.detached {
    var peak: UInt64 = 0
    let names = helperProcesses[engineID] ?? []
    while !Task.isCancelled {
        peak = max(peak, residentBytes(ofProcessesNamed: names))
        try? await Task.sleep(for: .milliseconds(50))
    }
    return peak
}

let clock = ContinuousClock()
var timings: [(name: String, audio: Double, seconds: Double)] = []

@MainActor
func timedTranscription(_ url: URL) async throws -> (text: String, audio: Double, seconds: Double) {
    let audio = try audioSeconds(url)
    let start = clock.now
    let text = try await engine.transcribe(fileAt: url, locale: locale)
    let elapsed = clock.now - start
    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    timings.append((url.lastPathComponent, audio, seconds))
    return (text, audio, seconds)
}

var noteResults: [NoteResult] = []
var silenceResults: [SilenceResult] = []
do {
    for note in corpus.notes {
        let result = try await timedTranscription(note.audio)
        let reference = normalizer.words(note.reference)
        let hypothesis = normalizer.words(result.text)
        let score = NoteScore(reference: reference, hypothesis: hypothesis)
        noteResults.append(
            NoteResult(
                name: note.name, audioSeconds: result.audio, seconds: result.seconds, score: score,
                wordErrorRate: ErrorRates([score])?.wordErrorRate,
                repeatedTrigrams: Hallucination.repeatedTrigrams(hypothesis: hypothesis, reference: reference),
                hypothesis: result.text, normalizedReference: reference, normalizedHypothesis: hypothesis))
        FileHandle.standardError.write(Data("\(note.name): \(String(format: "%.2f s", result.seconds))\n".utf8))
    }
    for clip in corpus.silence {
        let result = try await timedTranscription(clip)
        silenceResults.append(
            SilenceResult(
                name: clip.lastPathComponent, audioSeconds: result.audio, seconds: result.seconds,
                // Normalized, so that a lone punctuation mark does not count as invented text.
                hypothesis: normalizer.words(result.text).isEmpty ? "" : result.text))
    }
} catch {
    fail("Transcription failed: \(error)")
}

sampler.cancel()
let helperPeak = await sampler.value
let warm = timings.dropFirst()
let warmAudio = warm.reduce(0) { $0 + $1.audio }
let scores = noteResults.map(\.score)
let rates = ErrorRates(scores)

let report = Report(
    engine: engineID,
    locale: localeID,
    date: Date(),
    audioSeconds: noteResults.reduce(0) { $0 + $1.audioSeconds },
    wordErrorRate: rates?.wordErrorRate,
    characterErrorRate: rates?.characterErrorRate,
    wordErrorRateInterval95: Bootstrap.wordErrorRateInterval(scores).map { [$0.lowerBound, $0.upperBound] },
    coldSeconds: timings.first?.seconds,
    coldNote: timings.first?.name,
    warmRealTimeFactor: warmAudio > 0 ? warm.reduce(0) { $0 + $1.seconds } / warmAudio : nil,
    processPeakBytes: processPeakBytes(),
    helperPeakBytes: (helperProcesses[engineID] ?? []).isEmpty ? nil : helperPeak,
    notes: noteResults,
    silence: silenceResults,
    unreferenced: corpus.unreferenced.map(\.lastPathComponent),
    orphanReferences: corpus.orphanReferences.map(\.lastPathComponent)
)

let stamp = ISO8601DateFormatter().string(from: report.date).replacingOccurrences(of: ":", with: "-")
let baseName = "\(engineID)-\(localeID)-\(stamp)"
do {
    try FileManager.default.createDirectory(at: outFolder, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(report).write(to: outFolder.appendingPathComponent("\(baseName).json"))
    let markdown = "# \(baseName)\n\n" + summary(report) + "\n\n" + transcripts(report) + "\n"
    try Data(markdown.utf8).write(to: outFolder.appendingPathComponent("\(baseName).md"))
} catch {
    fail("Cannot write the report: \(error)")
}

// Only numbers and note names on stdout; the transcripts stay in the report files.
print(summary(report))
print("\nReport: \(outFolder.appendingPathComponent(baseName).path).{md,json}")
