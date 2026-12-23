import Foundation
import UIKit

/// A file the user picked once in the Files app (e.g. in Google Drive). The app keeps a security-scoped bookmark
/// under `key` (and the file name under `key.name`) and reads and writes the same file afterwards.
/// Reading and writing can block for seconds while the file provider downloads: call them off the main thread
/// (`CSVFileWriter`).
nonisolated struct LinkedFile: Sendable {
    let key: String

    /// Data rows of the file after the last successful write, so the shrink check does not have to read the file.
    var knownRows: Int? {
        get { UserDefaults.standard.object(forKey: key + ".rows") as? Int }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key + ".rows") }
    }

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
        UserDefaults.standard.removeObject(forKey: key + ".rows")
        return url.lastPathComponent
    }

    func unlink() {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: key + ".name")
        UserDefaults.standard.removeObject(forKey: key + ".rows")
    }

    /// Writes `csv` unless it has fewer data rows than the file (minus `allowedRemovals`). The file is only read
    /// when its row count is not known yet (first write after linking or after an update).
    func writeCSV(_ csv: String, allowedRemovals: Int = 0) -> CSVWriteResult {
        do {
            let newRows = ShrinkGuard.dataRows(csv)
            let existingRows: Int
            if let knownRows {
                existingRows = knownRows
            } else {
                existingRows = try read().map { ShrinkGuard.dataRows(String(decoding: $0, as: UTF8.self)) } ?? 0
            }
            guard newRows + allowedRemovals >= existingRows else { return .blocked(existing: existingRows, new: newRows) }
            try write(Data(csv.utf8))
            knownRows = newRows
            return .written
        } catch {
            return .failed(error.localizedDescription)
        }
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

nonisolated enum CSVWriteResult: Sendable, Equatable {
    case written
    case blocked(existing: Int, new: Int)
    case failed(String)
}

/// Writes CSV snapshots into a linked file one after another, off the main thread. A snapshot submitted while
/// a write is running replaces the waiting one, so bursts of saves end in a single write of the latest state.
@MainActor
final class CSVFileWriter {
    private let file: LinkedFile
    private var pending: (csv: String, removals: Int)?
    private var running = false
    private let completion: (CSVWriteResult, Date) -> Void

    init(file: LinkedFile, completion: @escaping (CSVWriteResult, Date) -> Void) {
        self.file = file
        self.completion = completion
    }

    func submit(_ csv: String, allowedRemovals: Int = 0) {
        pending = (csv, (pending?.removals ?? 0) + allowedRemovals)
        guard !running else { return }
        running = true
        Task { await drain() }
    }

    private func drain() async {
        let background = UIApplication.shared.beginBackgroundTask(withName: "csv-write")
        while let next = pending {
            pending = nil
            let file = self.file
            let result = await Task.detached(priority: .utility) {
                file.writeCSV(next.csv, allowedRemovals: next.removals)
            }.value
            completion(result, .now)
        }
        running = false
        if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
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
