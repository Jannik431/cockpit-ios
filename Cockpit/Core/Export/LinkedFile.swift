import Foundation

/// A file the user picked once in the Files app (e.g. in Google Drive). The app keeps a security-scoped bookmark
/// under `key` (and the file name under `key.name`) and reads and writes the same file afterwards.
struct LinkedFile {
    let key: String

    var isLinked: Bool { UserDefaults.standard.data(forKey: key) != nil }
    var name: String? { UserDefaults.standard.string(forKey: key + ".name") }

    /// Stores the bookmark; returns the file name.
    @discardableResult
    func link(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: key)
        UserDefaults.standard.set(url.lastPathComponent, forKey: key + ".name")
        return url.lastPathComponent
    }

    func unlink() {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: key + ".name")
    }

    /// Current content; `nil` without a link. The coordinated read lets the file provider download it first.
    func read() throws -> Data? {
        try withURL { url in
            var coordinationError: NSError?
            var result: Result<Data, Error> = .success(Data())
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
                result = Result { try Data(contentsOf: target) }
            }
            if let coordinationError { throw coordinationError }
            return try result.get()
        }
    }

    /// Overwrites the file in place (not atomically), so the file provider keeps the same file and syncs it.
    func write(_ data: Data) throws {
        _ = try withURL { url in
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
                do { try data.write(to: target) } catch { writeError = error }
            }
            if let error = coordinationError ?? writeError { throw error }
            return Data()
        }
    }

    private func withURL(_ body: (URL) throws -> Data) throws -> Data? {
        guard let bookmark = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let result = try body(url)
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: key)
        }
        return result
    }
}

/// Protection against wiping a linked file, e.g. after a reinstall with an empty store: never replace a file
/// with fewer data rows than it has.
nonisolated enum ShrinkGuard {
    /// Data rows of a CSV: records after the header, quoted line breaks in notes included.
    static func dataRows(_ csv: String) -> Int {
        max(CSVParser.records(csv).count - 1, 0)
    }

    /// `true` if `new` may replace `existing`. `allowedRemovals` covers rows the user deleted on purpose.
    static func allows(existing: String?, new: String, allowedRemovals: Int = 0) -> Bool {
        guard let existing else { return true }
        return dataRows(new) + allowedRemovals >= dataRows(existing)
    }

    static func message(existing: Int, new: Int) -> String {
        "Nicht geschrieben: Die Datei hat \(existing) Zeilen, die App nur \(new). Bitte prüfen, ob Daten fehlen."
    }
}
