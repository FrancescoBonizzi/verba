import Foundation

/// Writes one `.txt` per transcribed file into a folder the user chose.
public enum FolderOutput {
    public struct Plan: Sendable, Equatable {
        /// The file name each source gets, in the order of the sources.
        public let names: [String]
        /// The names that already exist in the folder: written only if the user confirms replacing them.
        public let existing: Set<String>
    }

    public enum Result: Sendable, Equatable {
        case written
        case skipped
        case failed(String)
    }

    /// Names `<source name>.txt`, and `<name> 2.txt`, `<name> 3.txt`… when two sources of the batch would
    /// get the same name (`note.ogg` and `note.m4a`). A numbered name never lands on a file already in the
    /// folder; the plain name can, and is then listed in `existing`.
    ///
    /// Names are compared the way the Mac's file system does: `Note.txt` and `note.txt`, or `città` in its
    /// composed and decomposed forms, are the same file.
    public static func plan(sources: [URL], existingNames: [String]) -> Plan {
        let existingKeys = Set(existingNames.map(key))
        var takenKeys = Set<String>()
        var names: [String] = []
        var existing = Set<String>()
        for source in sources {
            let base = source.deletingPathExtension().lastPathComponent
            var name = base + ".txt"
            if takenKeys.contains(key(name)) {
                var number = 2
                repeat {
                    name = "\(base) \(number).txt"
                    number += 1
                } while takenKeys.contains(key(name)) || existingKeys.contains(key(name))
            } else if existingKeys.contains(key(name)) {
                existing.insert(name)
            }
            takenKeys.insert(key(name))
            names.append(name)
        }
        return Plan(names: names, existing: existing)
    }

    /// Writes `texts[i]` as `plan.names[i]` in `folder`. A name in `plan.existing` is replaced when
    /// `replaceExisting` is true and skipped otherwise. Every other name is created only if it is still free:
    /// a file that appeared after the plan was made is never replaced, since the user was not asked about it.
    public static func write(_ texts: [String], plan: Plan, in folder: URL, replaceExisting: Bool) -> [Result] {
        zip(texts, plan.names).map { text, name in
            let destination = folder.appendingPathComponent(name)
            let confirmed = plan.existing.contains(name)
            if confirmed && !replaceExisting { return .skipped }
            do {
                try Data(text.utf8).write(to: destination, options: confirmed ? .atomic : .withoutOverwriting)
                return .written
            } catch {
                return .failed(error.localizedDescription)
            }
        }
    }

    private static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }
}
