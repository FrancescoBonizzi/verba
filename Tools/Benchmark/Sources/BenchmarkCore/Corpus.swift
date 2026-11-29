import Foundation

/// A folder of recordings: `<name>.<audio>` with `<name>.txt` beside it, its reference transcribed by hand,
/// and clips of silence or background noise in `silence/`, which have no reference.
public struct Corpus: Sendable {
    public enum Failure: Error, CustomStringConvertible {
        /// `note.ogg` and `note.m4a` would share `note.txt` and count the same speech twice.
        case sameName([String])

        public var description: String {
            switch self {
            case .sameName(let files): "Recordings with the same name: \(files.joined(separator: ", "))"
            }
        }
    }

    public struct Note: Sendable {
        public let name: String
        public let audio: URL
        public let reference: String
    }

    public static let audioExtensions: Set<String> = [
        "ogg", "opus", "oga", "m4a", "mp3", "wav", "aif", "aiff", "caf", "flac",
    ]

    /// Ordered by name, so that a run is reproducible whatever order the file system lists them in.
    public let notes: [Note]
    public let silence: [URL]
    /// Recordings without a `<name>.txt`: left out of the scores, and reported.
    public let unreferenced: [URL]
    /// `.txt` files without a recording of the same name: reported, since they usually mean a misnamed file.
    public let orphanReferences: [URL]

    public init(at root: URL) throws {
        let files = try Self.files(in: root)
        let audio = files.filter { Self.audioExtensions.contains($0.pathExtension.lowercased()) }
        let texts = files.filter { $0.pathExtension.lowercased() == "txt" }
        let textsByName = Dictionary(
            texts.map { ($0.deletingPathExtension().lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        let audioNames = Set(audio.map { $0.deletingPathExtension().lastPathComponent })
        if audioNames.count < audio.count {
            let byName = Dictionary(grouping: audio) { $0.deletingPathExtension().lastPathComponent }
            throw Failure.sameName(
                byName.values.filter { $0.count > 1 }.flatMap { $0.map(\.lastPathComponent) }.sorted())
        }

        var notes: [Note] = []
        var unreferenced: [URL] = []
        for file in audio {
            let name = file.deletingPathExtension().lastPathComponent
            if let text = textsByName[name] {
                notes.append(Note(name: name, audio: file, reference: try String(contentsOf: text, encoding: .utf8)))
            } else {
                unreferenced.append(file)
            }
        }

        let silenceFolder = root.appendingPathComponent("silence", isDirectory: true)
        let silence =
            FileManager.default.fileExists(atPath: silenceFolder.path)
            ? try Self.files(in: silenceFolder).filter { Self.audioExtensions.contains($0.pathExtension.lowercased()) }
            : []

        self.notes = notes
        self.silence = silence
        self.unreferenced = unreferenced
        self.orphanReferences = texts.filter { !audioNames.contains($0.deletingPathExtension().lastPathComponent) }
    }

    /// Regular files directly in `folder`, ordered by name with numbers compared as numbers ("2" before "10").
    private static func files(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        )
        // Resolved first: a symbolic link to a recording reports itself as not a regular file.
        .filter {
            (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
    }
}
