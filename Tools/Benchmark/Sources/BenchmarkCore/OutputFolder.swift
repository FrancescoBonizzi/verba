import Foundation

/// Where a report may be written. Reports hold transcripts of private recordings, so they must never land
/// where a `git add` can pick them up.
public enum OutputFolder {
    /// The git repository that contains `url`, if any, following symbolic links: a link to a folder inside a
    /// repository is inside it. `url` does not need to exist yet.
    public static func repository(containing url: URL) -> URL? {
        var folder = resolvingExistingAncestor(of: url.standardizedFileURL)
        while true {
            if FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) { return folder }
            // An explicit stop at the root: above "/", deletingLastPathComponent() can return "/..", "/../.."…
            if folder.pathComponents.count <= 1 { return nil }
            folder = folder.deletingLastPathComponent()
        }
    }

    /// `url` with its nearest existing ancestor's symbolic links resolved; `resolvingSymlinksInPath()` leaves a
    /// path that does not exist untouched.
    private static func resolvingExistingAncestor(of url: URL) -> URL {
        var missing: [String] = []
        var existing = url
        while !FileManager.default.fileExists(atPath: existing.path) {
            if existing.pathComponents.count <= 1 { return url }
            missing.insert(existing.lastPathComponent, at: 0)
            existing = existing.deletingLastPathComponent()
        }
        return missing.reduce(existing.resolvingSymlinksInPath()) { $0.appendingPathComponent($1) }
    }
}
