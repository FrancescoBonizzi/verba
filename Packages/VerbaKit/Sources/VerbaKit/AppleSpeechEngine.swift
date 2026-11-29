import AVFoundation
import Foundation
import Speech
import Synchronization

/// Apple's on-device `SpeechTranscriber`. Its model is managed by the system and runs in a system process,
/// not in ours.
public struct AppleSpeechEngine: TranscriptionEngine {
    public enum Failure: Error, CustomStringConvertible {
        case localeNotInstalled(Locale)
        case noCompatibleAudioFormat

        public var description: String {
            switch self {
            case .localeNotInstalled(let locale):
                "The Apple speech model for \(locale.identifier) is not installed on this Mac."
            case .noCompatibleAudioFormat:
                "The speech model accepts no audio format this file can be converted to."
            }
        }
    }

    public let id = "apple-speech"

    public init() {}

    /// BCP 47 identifiers of the locales whose model is installed, such as `it-IT`. Reading this downloads
    /// nothing.
    public static func installedLocaleIdentifiers() async -> [String] {
        await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) }
    }

    public func transcribe(fileAt url: URL, locale: Locale) async throws -> String {
        // WARNING: only installedLocales is read. AssetInventory.status(forModules:) reports `supported` even
        // for an installed locale (seen on macOS 27.2 with it_IT), and reserve(locale:) or
        // assetInstallationRequest(supporting:) can start a download, which Verba never does on its own.
        let wanted = locale.identifier(.bcp47)
        guard await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == wanted }) else {
            throw Failure.localeNotInstalled(locale)
        }

        let file = try AVAudioFile(forReading: url)
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        guard
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(
                compatibleWith: [transcriber], considering: file.processingFormat)
        else { throw Failure.noCompatibleAudioFormat }
        let reader = try AudioChunkReader(file: file, outputFormat: format)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.prepareToAnalyze(in: format)

        // The results must be consumed while the analyzer runs, or it waits for a reader.
        let collector = Task {
            var segments: [String] = []
            for try await result in transcriber.results where result.isFinal {
                segments.append(String(result.text.characters))
            }
            return segments
        }

        // NOTE: not analyzeSequence(from: AVAudioFile): on a real WhatsApp voice note AVAudioFile hit eofErr
        // 960 frames (20 ms) before the length it reported, and the analyzer threw, losing the whole note.
        let input = AsyncThrowingStream(unfolding: { try reader.next().map { AnalyzerInput(buffer: $0) } })
        // WARNING: cancelling the caller does not stop the stream (the analyzer reads it from its own task), and
        // a stream that just ended would be finalized as the end of the recording: the start of a cancelled
        // note would come back as a complete transcript. The reader is stopped by hand, and cancellation is
        // checked before anything is returned.
        let segments = try await withTaskCancellationHandler {
            do {
                try await analyzer.start(inputSequence: input)
                try Task.checkCancellation()
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                try Task.checkCancellation()
            } catch {
                await analyzer.cancelAndFinishNow()
                collector.cancel()
                throw error
            }
            let segments = try await collector.value
            try Task.checkCancellation()
            return segments
        } onCancel: {
            reader.cancel()
        }
        return segments.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Reads an audio file one second at a time, converted to the format the model wants, so a long recording
/// is never decoded whole into memory.
// NOTE: @unchecked Sendable because AsyncThrowingStream(unfolding:) needs a Sendable closure; the stream
// calls it once at a time, never concurrently, so the file and the converter are never shared; the only
// state touched from another thread, `cancelled`, is behind a Mutex.
private final class AudioChunkReader: @unchecked Sendable {
    private let file: AVAudioFile
    private let outputFormat: AVAudioFormat
    private let converter: AVAudioConverter?
    private var finished = false
    private let cancelled = Mutex(false)

    init(file: AVAudioFile, outputFormat: AVAudioFormat) throws {
        self.file = file
        self.outputFormat = outputFormat
        if file.processingFormat == outputFormat {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: file.processingFormat, to: outputFormat) else {
                throw AppleSpeechEngine.Failure.noCompatibleAudioFormat
            }
            self.converter = converter
        }
    }

    /// Makes the next read throw `CancellationError`; callable from any thread.
    func cancel() {
        cancelled.withLock { $0 = true }
    }

    /// The next chunk, or nil at the end of the file.
    func next() throws -> AVAudioPCMBuffer? {
        if cancelled.withLock({ $0 }) { throw CancellationError() }
        guard !finished else { return nil }
        // A new buffer for every chunk: the analyzer may still hold the previous one.
        let format = file.processingFormat
        guard let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate))
        else { throw AppleSpeechEngine.Failure.noCompatibleAudioFormat }
        do {
            try file.read(into: input)
        } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == -39 {
            // -39 is eofErr: at the end AVAudioFile throws it with nothing read (frameLength 0, seen on
            // macOS 27.2), sometimes up to one Opus packet (120 ms) before the length it reports. Further from
            // the end it would mean a broken file, and transcribing only its start must not look like success.
            let missing = Double(file.length - file.framePosition) / format.sampleRate
            guard missing <= 0.12 else { throw error }
        }
        if input.frameLength == 0 { finished = true }

        guard let converter else { return finished ? nil : input }
        let ratio = outputFormat.sampleRate / format.sampleRate
        let capacity = AVAudioFrameCount((Double(input.frameCapacity) * ratio).rounded(.up)) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
            throw AppleSpeechEngine.Failure.noCompatibleAudioFormat
        }
        // At the end the converter is called once more with no input, to flush what its resampler holds.
        let endOfStream = finished
        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if endOfStream {
                inputStatus.pointee = .endOfStream
                return nil
            }
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return input
        }
        if status == .error { throw conversionError ?? AppleSpeechEngine.Failure.noCompatibleAudioFormat }
        if output.frameLength == 0 { return finished ? nil : try next() }
        return output
    }
}
