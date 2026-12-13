import Foundation
import WhoopStore

/// The Apple deletion list is outside SQLite. Version it separately from portable profile settings.
/// An export overlapping Delete, Undo or restore must fail instead of pairing two different revisions.
final class SleepDismissalBackup: @unchecked Sendable {
    static let shared = SleepDismissalBackup()
    static let entryName = "sleep-dismissals.json"
    static let maximumBytes: Int64 = 32 * 1024

    private struct Snapshot: Codable {
        let version: Int
        let tokens: [String]
    }

    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var changing = false

    // Never hold the thread lock across an actor hop or a database copy.
    func beginChange() -> Bool {
        lock.withLock {
            guard !changing else { return false }
            changing = true
            revision &+= 1
            return true
        }
    }

    func endChange() {
        lock.withLock { changing = false }
    }

    func capture(from defaults: UserDefaults, copyingDatabase: () throws -> Void) throws -> Data {
        let before = try lock.withLock {
            guard !changing else { throw CocoaError(.fileLocking) }
            return revision
        }
        let data = try Self.encode(from: defaults)
        try copyingDatabase()
        guard lock.withLock({ !changing && revision == before }) else { throw CocoaError(.fileLocking) }
        return data
    }

    static func encode(from defaults: UserDefaults) throws -> Data {
        let raw = defaults.object(forKey: DismissedSleepSpans.defaultsKey)
        guard let stored = (raw ?? [String]()) as? [String] else { throw CocoaError(.fileReadCorruptFile) }
        // Export the same valid windows used by analysis. A crash between installing a new
        // marker and capping the list can leave 501 entries. Never block a full database
        // backup for this reason or mutate the live list during the copy.
        var windows = DismissedSleepSpans.windows(from: stored)
        if windows.count > DismissedSleepSpans.hardCap {
            windows.sort { $0.end > $1.end }
        }
        let tokens = windows.prefix(DismissedSleepSpans.hardCap).map {
            DismissedSleepSpans.token(startTs: $0.start, endTs: $0.end)
        }
        let data = try JSONEncoder().encode(Snapshot(version: 1, tokens: tokens))
        _ = try decode(data)
        return data
    }

    static func decode(_ data: Data) throws -> [String] {
        guard Int64(data.count) <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        let windows = DismissedSleepSpans.windows(from: snapshot.tokens)
        guard snapshot.version == 1, snapshot.tokens.count <= DismissedSleepSpans.hardCap,
              snapshot.tokens.count == windows.count,
              zip(snapshot.tokens, windows).allSatisfy({ token, window in
                  token == DismissedSleepSpans.token(startTs: window.start, endTs: window.end)
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return snapshot.tokens
    }
}
