import Foundation
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import SQLite3
import UniformTypeIdentifiers
import WhoopStore
import ZIPFoundation

/// Full-database EXPORT / IMPORT for device migration.
///
/// NOOP keeps everything in one SQLite file (`<AppSupport>/OpenWhoop/whoop.sqlite`, plus the
/// `-wal`/`-shm` WAL sidecars while the store is open). Export checkpoints the WAL (so the
/// single file is whole), then wraps the SQLite in a ZIP written as `.noopbak`, alongside a
/// small `settings.json` entry (#1000) carrying the whitelisted profile/display settings (see
/// `BackupSettings`) so a restore also brings back weight/height/units, not just the rows.
/// ZIP deflate typically cuts a 100 MB+ SQLite backup to 10–20 MB. The format is a standard
/// ZIP — users can rename `.noopbak` → `.zip` and extract the SQLite manually on any OS.
///
/// Import detects the format by magic bytes: ZIP (`PK\x03\x04`) or legacy plain SQLite. ZIP
/// backups are extracted to a temp dir, validated, then swapped in exactly like a plain import.
/// Old `.sqlite` / `.noopdb` backups keep working.
///
/// Sandbox-safe: relies on the `com.apple.security.files.user-selected.read-write` entitlement and
/// security-scoped access on the panel-returned URLs. Every path is best-effort — failures surface
/// as a `.failure` result and never crash.
enum DataBackup {
    /// Uncompressed ceiling for the SQLite entry, enforced while EXTRACTING (see `extractBackupZip`).
    /// Deliberately measured on the decompressed stream: this is a zip-bomb guard, and a zip bomb is by
    /// definition small compressed and enormous expanded, so a cap on the archive's own size would be
    /// trivially defeated. Compressing harder cannot help a user past it — the backup is already
    /// `.deflate`d and the count is of bytes landing on disk. (#1807)
    static let maxBackupSQLiteBytes: Int64 = 2_147_483_648
    private static let maxBackupSettingsBytes: Int64 = 1_048_576

    // MARK: - Result

    enum BackupResult {
        /// Export wrote the backup to `url`.
        case exported(URL)
        /// Export wrote the backup, but the database is larger than [maxBackupSQLiteBytes], the ceiling
        /// the restore path enforces. The file is valid and worth keeping — restoring it just needs the
        /// user to confirm once. Reported at EXPORT time because the alternative is finding out during a
        /// restore, which is exactly when the original is gone. (#1807)
        case exportedOversize(URL, bytes: Int64, limit: Int64)
        /// Import succeeded; a relaunch is required for it to take effect. `sidecar` is where the
        /// previous database was preserved, in case the user wants to roll back.
        case imported(sidecar: URL)
        /// The user dismissed the save/open panel — nothing happened, show nothing loud.
        case cancelled
        /// The restore stopped ONLY because an entry exceeds the size ceiling. Distinct from `failure`
        /// so the caller can offer to go ahead anyway: the cap is a decompression guard against a hostile
        /// archive, and a backup the user just picked out of their own files is a different threat model
        /// than the one it defends against. (#1807)
        case restoreTooLarge(name: String, limit: Int64)
        /// Something went wrong; `message` is user-facing.
        case failure(String)
    }

    // MARK: - Export

    /// Checkpoint the store and write the live database as a compressed `.noopbak` (single-entry
    /// ZIP) to a user-chosen file.
    ///
    /// - Parameter checkpoint: invoked first to flush the WAL into the main file. Pass
    ///   `repo.checkpointForBackup`. Must succeed — a failed checkpoint means committed pages still
    ///   live in the WAL and would be silently absent from the ZIP; we fail loudly rather than ship
    ///   a partial backup.
    @MainActor
    static func runExport(checkpoint: @escaping () async -> Bool) async -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return .failure(String(localized: "Couldn't locate the NOOP database. \(error.localizedDescription)")) }

        let dbURL = URL(fileURLWithPath: dbPath)
        guard FileManager.default.fileExists(atPath: dbPath) else {
            return .failure(String(localized: "There's no NOOP data to export yet. Import or record some first."))
        }

        // Flush the WAL so the single .sqlite carries everything. Required for ZIP (no sidecar
        // fallback in a single-file archive).
        guard await checkpoint() else {
            return .failure(String(localized: "Couldn't safely export right now. Recent changes are still in the database's write-ahead log. Close any in-flight sync, then try again."))
        }

        #if os(macOS)
        let panel = NSSavePanel()
        panel.title = String(localized: "Export NOOP backup")
        panel.prompt = String(localized: "Export")
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultBackupName()
        panel.allowedContentTypes = backupContentTypes()
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let dest = panel.url else { return .cancelled }

        let scoped = dest.startAccessingSecurityScopedResource()
        defer { if scoped { dest.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        do {
            // NSSavePanel already handled the "replace existing?" confirmation; clear the target.
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            // Reading the whole SQLite and DEFLATE-compressing it is multi-second on a big library
            // (and #1014 added a quick_check read of the whole file first); run it off the main
            // actor so the UI never beach-balls. Only file paths cross the hop.
            try await Task.detached(priority: .utility) {
                try writeVerifiedBackupZip(dbURL: dbURL, to: dest, settingsJSON: currentSettingsJSON())
            }.value
            return exportOutcome(dest, dbURL: dbURL)
        } catch {
            return .failure(String(localized: "Export failed: \(error.localizedDescription)"))
        }
        #else
        let fm = FileManager.default

        // Stage the compressed backup in temp, then hand it to the share sheet.
        let staged = fm.temporaryDirectory.appendingPathComponent(defaultBackupName())
        do {
            if fm.fileExists(atPath: staged.path) { try fm.removeItem(at: staged) }
            // Off the main actor: same reason as the macOS branch (heavy read + DEFLATE). Only paths hop.
            try await Task.detached(priority: .utility) {
                try writeVerifiedBackupZip(dbURL: dbURL, to: staged, settingsJSON: currentSettingsJSON())
            }.value
        } catch {
            return .failure(String(localized: "Export failed: \(error.localizedDescription)"))
        }
        guard let dest = await DocumentPicker.export(staged) else { return .cancelled }
        return exportOutcome(dest, dbURL: dbURL)
        #endif
    }

    /// #1014 defence-in-depth (export side): the export's failure when the LIVE database itself is
    /// damaged. Thrown by `writeVerifiedBackupZip`; `LocalizedError` so the existing
    /// "Export failed: \(error.localizedDescription)" surfaces the specific, honest message.
    private struct ExportIntegrityFailure: LocalizedError {
        let complaint: String
        var errorDescription: String? {
            String(localized: "the NOOP database failed its integrity check (SQLite reports: \(DatabaseIntegrity.readableComplaint(complaint))). A backup of it would not restore. Export the WHOOP-format CSV (Settings → Export data) to save what's still readable.")
        }
    }

    /// The freshly-written `.noopbak` failed a post-write structural check — its DB entry is missing or
    /// truncated, i.e. a torn write from a full disk / dying filesystem / flaky cloud sync mid-write.
    /// Thrown by `writeVerifiedBackupZip` so a bad backup fails at WRITE time, not silently — the old
    /// behaviour let a truncated file sit as a "successful" snapshot and only surface at restore (#1014).
    private struct BackupWriteIncomplete: LocalizedError {
        var errorDescription: String? {
            String(localized: "the backup file was written incompletely (its database entry is missing or truncated). Free up space or check the backup folder, then try again.")
        }
    }

    /// Thrown when the written backup could not be READ BACK to check it, which is not the same thing as
    /// finding it damaged and must not be reported as though it were. The file is left where it is.
    private struct BackupWriteUnverified: LocalizedError {
        var errorDescription: String? {
            String(localized: "the backup file was written, but couldn't be read back to check it, so it has been left in place rather than deleted. Open it before you rely on it, or export again somewhere else.")
        }
    }

    /// The production export path: verify, then archive. GRDB checkpoints the WAL first (the
    /// callers' `checkpoint()` guard), so at this point the single file IS the whole store — run a
    /// read-only `PRAGMA quick_check` over it BEFORE zipping (#1014). Archiving an already-corrupt
    /// database writes a `.noopbak` that only fails the import-side integrity gate months later,
    /// when the original data may be long gone; failing loudly NOW is the honest move. The read-only
    /// probe sits safely beside the app's open GRDB pool (WAL allows concurrent readers).
    /// `writeBackupForTesting` deliberately bypasses this so tests can build damaged containers.
    /// `.exported`, or `.exportedOversize` when the database is past the ceiling the restore path
    /// enforces. Measured on the DATABASE, not the finished archive: the archive is `.deflate`d and the
    /// cap the restore checks counts the DECOMPRESSED stream, so the zip's own size says nothing about
    /// whether it can be read back. (#1807)
    private static func exportOutcome(_ dest: URL, dbURL: URL) -> BackupResult {
        let attrs = try? FileManager.default.attributesOfItem(atPath: dbURL.path)
        guard let bytes = (attrs?[.size] as? NSNumber)?.int64Value,
              bytes > maxBackupSQLiteBytes else { return .exported(dest) }
        return .exportedOversize(dest, bytes: bytes, limit: maxBackupSQLiteBytes)
    }

    /// The smallest a real database entry can be: SQLite's own file header is exactly this long, so
    /// anything shorter cannot be a database whatever else it looks like.
    static let minimumBackupEntryBytes: UInt32 = 100

    /// Whether the `.noopbak` at `url` is a COMPLETE archive carrying a plausible database entry.
    ///
    /// #1014 (write-side): the SOURCE is verified before archiving, but the PRODUCED file can still be
    /// torn by a full disk, a dying filesystem, or a cloud client that drops the tail mid-write, and such
    /// a truncated `.noopbak` otherwise "restores" into an empty store, caught only by the import-side
    /// quick_check much later, when the original may be long gone.
    ///
    /// Opening an `Archive` for reading parses the CENTRAL DIRECTORY, which lives at the end of a ZIP, so
    /// a file cut short does not open at all. That is cheap (an index read, no extraction) and is what
    /// makes this catch truncation rather than merely mis-content.
    ///
    /// Extracted from `writeVerifiedBackupZip` so it can be driven against hand-built archives: this
    /// guard has protected every export since #1014 and, until now, had no test of its own. The Android
    /// twin is `DataBackup.hasEndOfCentralDirectory` plus `backupStreamIsIntact`, which has to find the
    /// end record itself because `ZipInputStream` never looks for one.
    /// What a post-write check concluded about the file just produced.
    ///
    /// `unverifiable` exists so that failing to READ a backup is never mistaken for evidence against it.
    /// The caller DELETES a `torn` file, and deleting on "we could not look" would let a transient read
    /// failure destroy a backup that was perfectly good. Twin of the Android `BackupWriteVerdict`.
    enum BackupWriteVerdict: Equatable { case intact, torn, unverifiable }

    /// Re-read the `.noopbak` just written to `url` and say what it looks like.
    ///
    /// Unreadable is its own answer rather than a bad one: it says nothing about the CONTENT, and the
    /// caller's response to `torn` is destructive. Past that gate a file that will not open as an
    /// archive really is torn, because opening one only reads the central directory a complete ZIP has.
    static func verifyWrittenBackup(at url: URL) -> BackupWriteVerdict {
        guard FileManager.default.isReadableFile(atPath: url.path) else { return .unverifiable }
        guard let written = try? Archive(url: url, accessMode: .read),
              let dbEntry = written.first(where: { ($0.path as NSString).lastPathComponent == backupEntryName }),
              dbEntry.uncompressedSize >= minimumBackupEntryBytes else { return .torn }
        return .intact
    }

    /// Convenience over `verifyWrittenBackup(at:)` for callers that only care whether it passed.
    static func writtenBackupIsIntact(at url: URL) -> Bool {
        verifyWrittenBackup(at: url) == .intact
    }

    private static func writeVerifiedBackupZip(dbURL: URL, to dest: URL, settingsJSON: Data?,
                                               routesJSON: Data? = nil, sleepDefaults: UserDefaults = .standard) throws {
        if routesJSON == nil {
            // Do not advertise a complete backup while a stopped workout is awaiting persistence.
            let queue = try PendingWorkoutCompletion.defaultURL()
            guard try PendingWorkoutCompletion.load(at: queue).isEmpty else { throw CocoaError(.fileLocking) }
        }
        // A checkpoint does not prevent subsequent writes. Archive a SQLite online
        // snapshot so concurrent committed WAL data cannot be omitted or torn.
        let snapshot = NoopScratch.file("export-\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: snapshot.path + suffix)
            }
        }
        let sleepJSON = try SleepDismissalBackup.shared.capture(from: sleepDefaults) {
            try snapshotLiveDatabase(from: dbURL, to: snapshot)
        }
        if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: snapshot.path) {
            throw ExportIntegrityFailure(complaint: complaint)
        }
        try writeBackupZip(dbURL: snapshot, to: dest, settingsJSON: settingsJSON,
                           manifestJSON: currentManifestJSON(), routesJSON: routesJSON, sleepJSON: sleepJSON)
        switch verifyWrittenBackup(at: dest) {
        case .intact:
            break
        case .torn:
            // Never leave a corrupt file behind masquerading as a good snapshot.
            try? FileManager.default.removeItem(at: dest)
            throw BackupWriteIncomplete()
        case .unverifiable:
            // Failing to READ it back is not evidence against it, so it is LEFT IN PLACE. Deleting here
            // would let a transient read failure destroy a backup that was perfectly good.
            throw BackupWriteUnverified()
        }
    }

    /// Write the live SQLite at `dbURL` into a fresh deflate ZIP at `dest`: the DB under the canonical
    /// entry name `noop-backup.sqlite`, plus (#1000) an optional second entry `settings.json` carrying
    /// the whitelisted profile/display settings, so a restore brings back weight/height/units and not
    /// just the rows. Entry names, entry ORDER (DB first — older importers stop at the first `.sqlite`
    /// entry) and deflate compression match the Android exporter byte-for-byte at the container level,
    /// so a `.noopbak` produced on either platform imports on the other. `settingsJSON == nil` writes
    /// the legacy single-entry ZIP. Mirrors the `Archive` idiom in `WhoopCsvExporter`.
    /// #1410: this build's provenance manifest (Bundle version/build + GRDB schema + export time) as JSON.
    private static func currentManifestJSON() -> Data {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let json = BackupManifest.json(appVersion: version, appBuild: build, platform: "apple",
                                       schemaVersion: WhoopStoreInfo.schemaVersion,
                                       exportedAtMs: Int64(Date().timeIntervalSince1970 * 1000))
        return Data(json.utf8)
    }

    private static func writeBackupZip(dbURL: URL, to dest: URL, settingsJSON: Data?, manifestJSON: Data,
                                       routesJSON: Data? = nil, sleepJSON: Data? = nil) throws {
        let routeData = try routesJSON ?? WorkoutRouteBackup.encode(WorkoutRouteBackup.capture())
        let archive = try Archive(url: dest, accessMode: .create)
        try archive.addEntry(with: backupEntryName, fileURL: dbURL, compressionMethod: .deflate)
        let routeFile = NoopScratch.file("routes-\(UUID().uuidString).json")
        try routeData.write(to: routeFile, options: .atomic)
        defer { try? FileManager.default.removeItem(at: routeFile) }
        try archive.addEntry(with: WorkoutRouteBackup.entryName, fileURL: routeFile, compressionMethod: .deflate)
        let fm = FileManager.default
        if let sleepJSON {
            let file = NoopScratch.file("sleep-dismissals-\(UUID().uuidString).json")
            try sleepJSON.write(to: file, options: .atomic)
            defer { try? fm.removeItem(at: file) }
            try archive.addEntry(with: SleepDismissalBackup.entryName, fileURL: file, compressionMethod: .deflate)
        }
        // Stage each JSON through a temp file so it uses the exact same file-URL addEntry idiom as the DB
        // entry (one container code path, no provider-API variant to drift).
        if let settingsJSON {
            let tmpJSON = NoopScratch.file("settings-\(UUID().uuidString).json")
            try settingsJSON.write(to: tmpJSON)
            defer { try? fm.removeItem(at: tmpJSON) }
            try archive.addEntry(with: BackupSettings.entryName, fileURL: tmpJSON, compressionMethod: .deflate)
        }
        // #1410: manifest LAST (after the DB + optional settings) and ALWAYS written — even a legacy
        // nil-settings backup states which build produced it.
        let tmpManifest = NoopScratch.file("manifest-\(UUID().uuidString).json")
        try manifestJSON.write(to: tmpManifest)
        defer { try? fm.removeItem(at: tmpManifest) }
        try archive.addEntry(with: BackupManifest.entryName, fileURL: tmpManifest, compressionMethod: .deflate)
    }

    /// This device's whitelisted profile/display settings (see `BackupSettings.whitelist`) as the
    /// `settings.json` payload, or nil when nothing whitelisted was ever set (a fresh install then
    /// exports a legacy DB-only ZIP, which is the right degrade). UserDefaults is thread-safe, so
    /// the detached export tasks may call this off the main actor.
    private static func currentSettingsJSON() -> Data? {
        var values = BackupSettings.snapshot(from: .standard)
        // #1361: bridge the user's custom journal BEHAVIOURS into the whitelisted `journal.customBehaviors`
        // as a newline-joined name list (byte-identical to Android's `noop.journalCustomQuestions`). The
        // journal EFFECTS ride the DB backup, but the DEFINITIONS live only here. `JournalCatalogStore`
        // is @MainActor and this may run off it, so decode the items blob directly and take the custom
        // canonicals. Skipped when there are none.
        if let blob = UserDefaults.standard.data(forKey: JournalCatalogBackupKeys.items),
           let items = try? JSONDecoder().decode([JournalCatalogItem].self, from: blob) {
            let customs = items.filter(\.custom).map(\.canonical)
            if !customs.isEmpty { values["journal.customBehaviors"] = customs.joined(separator: "\n") }
        }
        return BackupSettings.encode(values)
    }

    /// (Backup & Sync) Write a `.noopbak` to a SPECIFIC `dest` URL with NO save panel: the folder /
    /// auto-backup path. Checkpoints the WAL (so the single `.sqlite` is whole) then writes the same
    /// deflate ZIP via the same `writeBackupZip` the interactive export uses, so folder / auto backups
    /// are byte-identical to a manual export. The CALLER owns any security-scoped access to `dest`
    /// (start/stop around this call). Never presents UI, so it is safe off the main actor.
    static func writeBackup(checkpoint: @escaping () async -> Bool, to dest: URL) async -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return .failure(String(localized: "Couldn't locate the NOOP database. \(error.localizedDescription)")) }

        let dbURL = URL(fileURLWithPath: dbPath)
        guard FileManager.default.fileExists(atPath: dbPath) else {
            return .failure(String(localized: "There's no NOOP data to export yet."))
        }
        // Flush the WAL into the single file (same requirement as the interactive export: a single-file
        // ZIP has no sidecar fallback, so committed pages still in the WAL would otherwise be absent).
        guard await checkpoint() else {
            return .failure(String(localized: "Couldn't safely back up right now. Recent changes are still in the write-ahead log."))
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try writeVerifiedBackupZip(dbURL: dbURL, to: dest, settingsJSON: currentSettingsJSON())
            return exportOutcome(dest, dbURL: dbURL)
        } catch {
            return .failure(String(localized: "Backup failed: \(error.localizedDescription)"))
        }
    }

    /// Test seam: write a `.noopbak` for an EXPLICIT source database (no checkpoint, no `StorePaths`),
    /// so a unit test can round-trip a throwaway SQLite through the exact ZIP container the app writes.
    /// `settings` (canonical `BackupSettings` keys) adds the `settings.json` entry; nil writes the
    /// legacy single-entry ZIP — tests cover both shapes. Not used by app code; production goes
    /// through `writeBackup(checkpoint:to:)`.
    static func writeBackupForTesting(databaseAt dbURL: URL, to dest: URL,
                                      settings: [String: Any]? = nil,
                                      verifiedSnapshot: Bool = false,
                                      routes: WorkoutRouteBackup.Snapshot = .init(routes: [:]),
                                      sleepDefaults: UserDefaults? = nil) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        let settingsJSON = settings.flatMap { BackupSettings.encode($0) }
        if verifiedSnapshot {
            try writeVerifiedBackupZip(dbURL: dbURL, to: dest, settingsJSON: settingsJSON,
                                       routesJSON: WorkoutRouteBackup.encode(routes),
                                       sleepDefaults: sleepDefaults ?? .standard)
        } else {
            // Raw archive construction also permits deliberately corrupt restore fixtures.
            try writeBackupZip(dbURL: dbURL, to: dest, settingsJSON: settingsJSON,
                               manifestJSON: currentManifestJSON(), routesJSON: WorkoutRouteBackup.encode(routes),
                               sleepJSON: try sleepDefaults.map { try SleepDismissalBackup.encode(from: $0) })
        }
    }

    // MARK: - Import

    /// Pick a `.noopbak` (ZIP) or legacy `.sqlite` backup, validate it, snapshot the current DB
    /// to a side file, then copy the backup over the live database path (removing the `-wal`/`-shm`
    /// siblings). The store stays open, so the swapped-in file only takes effect after a relaunch —
    /// the caller informs the user.
    @MainActor
    static func runImport(allowOversize: Bool = false) async -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return .failure(String(localized: "Couldn't locate the NOOP database. \(error.localizedDescription)")) }

        #if os(macOS)
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import NOOP backup")
        panel.prompt = String(localized: "Import")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = backupContentTypes()

        guard panel.runModal() == .OK, let pickedSource = panel.url else { return .cancelled }

        let scoped = pickedSource.startAccessingSecurityScopedResource()
        defer { if scoped { pickedSource.stopAccessingSecurityScopedResource() } }
        #else
        // iOS: pick the backup through the system document picker (asCopy gives us a readable local
        // copy in our temp dir, so no security-scoped bookkeeping is needed).
        guard let pickedSource = await DocumentPicker.importFile(backupContentTypes()) else { return .cancelled }
        #endif

        // Hand the chosen file to the same hardened restore core the folder (Backup & Sync) path uses,
        // so the unzip / magic-byte / GRDB-origin / sidecar-snapshot / rollback logic lives in one place.
        // The restore does heavy synchronous file work (unzip, copy the whole DB, scan sqlite_master,
        // snapshot + rollback), which can run tens of seconds on a big library. Push it off the main
        // actor so the picker's UI thread stays live; the security-scoped access opened above (macOS)
        // stays valid because the surrounding function is still awaiting here. Only Sendable value
        // types (URL, String) cross the hop; the result hops back to main for handleBackup.
        return await Task.detached(priority: .utility) {
            restore(from: pickedSource, toDatabaseAt: dbPath, allowOversize: allowOversize)
        }.value
    }

    /// Restore a chosen backup file directly, with NO picker. The Backup & Sync folder flow calls this
    /// with a snapshot it already resolved from the user's backup folder (the caller owns any
    /// security-scoped access around the call). Runs against the live database path.
    ///
    /// Reuses the exact same hardened path as the picker import: ZIP extraction, SQLite magic-byte
    /// validation, GRDB-origin rejection (a foreign-but-valid SQLite is refused), a timestamped
    /// sidecar snapshot of the current store, and rollback-on-failure so a failed restore leaves the
    /// live database untouched.
    static func restore(from pickedSource: URL) -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return .failure(String(localized: "Couldn't locate the NOOP database. \(error.localizedDescription)")) }
        do {
            return restore(from: pickedSource, toDatabaseAt: dbPath, settingsDefaults: .standard,
                           pendingCompletionsURL: try PendingWorkoutCompletion.defaultURL())
        } catch { return .failure(error.localizedDescription) }
    }

    // Only one restore may stage an archive. Normal writers remain free until the
    // validated restore acquires the separate StoreWriteBarrier before replacement.
    private static let restoreAttempt = NSLock()

    /// The hardened restore core, with the destination database path injected so it is unit-testable
    /// against a throwaway DB (real file I/O, never the user's live store). Behaviour is identical to
    /// the previous `runImport` body; only the picker and path-resolution moved out to the callers.
    /// `settingsDefaults` is where a `settings.json` entry (#1000) is re-applied — injected for the
    /// same reason as `dbPath` (tests use a suite-scoped UserDefaults, never the runner's real domain).
    static func restore(from pickedSource: URL, toDatabaseAt dbPath: String,
                        settingsDefaults: UserDefaults? = nil,
                        pendingCompletionsURL: URL? = nil,
                        allowOversize: Bool = false,
                        stageCopyItem: (URL, URL) throws -> Void = { source, destination in
                            try FileManager.default.copyItem(at: source, to: destination)
                        },
                        removeItem: (URL) throws -> Void = { url in
                            try FileManager.default.removeItem(at: url)
                        },
                        copyItem: (URL, URL) throws -> Void = { source, destination in
                            try FileManager.default.copyItem(at: source, to: destination)
                        }) -> BackupResult {
        guard restoreAttempt.try() else {
            return .failure(CocoaError(.fileLocking).localizedDescription)
        }
        defer { restoreAttempt.unlock() }
        // A previous replacement requires relaunch. Check early to avoid decoding a
        // second archive, then still acquire the atomic write barrier at swap time.
        guard !StoreWriteBarrier.isSuspended else {
            return .failure(String(localized: "Your data has been restored. Quit and reopen NOOP for it to take effect."))
        }
        // Explicit-path callers are isolated by default; production passes .standard above.
        let scratchSuite = "noop-restore-test-\(UUID().uuidString)"
        let settingsDefaults = settingsDefaults ?? UserDefaults(suiteName: scratchSuite)!
        defer { settingsDefaults.removePersistentDomain(forName: scratchSuite) }
        // If the picked file is a .noopbak ZIP, extract the SQLite entry to a temp dir first.
        // Legacy plain-SQLite files fall straight through. The extracted dir is cleaned up below.
        let fm = FileManager.default
        let source: URL
        let extractedDir: URL?
        var stagedDir: URL?
        defer { if let d = stagedDir { try? fm.removeItem(at: d) } }

        if isZipFile(at: pickedSource) {
            let tmpExtract = NoopScratch.subdirectory("import-\(UUID().uuidString)")
            do {
                if fm.fileExists(atPath: tmpExtract.path) { try fm.removeItem(at: tmpExtract) }
                try fm.createDirectory(at: tmpExtract, withIntermediateDirectories: true)
                try extractBackupZip(at: pickedSource, into: tmpExtract, allowOversize: allowOversize)
            } catch let err as BackupArchiveError {
                try? fm.removeItem(at: tmpExtract)
                // Reported as its own case, not a generic failure: this one is RECOVERABLE, and the caller
                // is the only layer that can ask the user whether to go ahead. (#1807)
                switch err {
                case .entryTooLarge(let name):
                    return .restoreTooLarge(name: name, limit: maxBackupSQLiteBytes)
                }
            } catch {
                try? fm.removeItem(at: tmpExtract)
                return .failure(String(localized: "Couldn't open the backup archive: \(error.localizedDescription)"))
            }
            guard let sqliteEntry = (try? fm.contentsOfDirectory(
                at: tmpExtract, includingPropertiesForKeys: nil))?
                .first(where: { $0.pathExtension == "sqlite" }) else {
                try? fm.removeItem(at: tmpExtract)
                return .failure(String(localized: "The backup archive doesn't contain a database file."))
            }
            source = sqliteEntry
            extractedDir = tmpExtract
        } else {
            extractedDir = nil
            guard isSQLiteFile(at: pickedSource) else {
                return .failure(String(localized: "That file isn't a NOOP backup. It doesn't look like a SQLite database."))
            }
            // A legacy SQLite backup can carry committed history only in its WAL. Work exclusively
            // on private copies: probing the selected file can create SHM/checkpoint state, and copying
            // its WAL after the live-path check used to silently lose history when that copy failed.
            let tmpStage = NoopScratch.subdirectory("import-\(UUID().uuidString)")
            stagedDir = tmpStage
            let stagedMain = tmpStage.appendingPathComponent("legacy.sqlite")
            do {
                try fm.createDirectory(at: tmpStage, withIntermediateDirectories: true)
                try stageCopyItem(pickedSource, stagedMain)
                let wal = URL(fileURLWithPath: pickedSource.path + "-wal")
                if fm.fileExists(atPath: wal.path) {
                    let stagedWal = URL(fileURLWithPath: stagedMain.path + "-wal")
                    try stageCopyItem(wal, stagedWal)
                    if let complaint = SQLiteWALIntegrity.failure(atPath: stagedWal.path,
                                                                  databaseAtPath: stagedMain.path) {
                        throw NSError(domain: "DataBackup", code: 8,
                                      userInfo: [NSLocalizedDescriptionKey: complaint])
                    }
                    // SHM is a derived index, not backup data. SQLite rebuilds it in our writable
                    // staging directory; the online backup folds committed WAL pages into one file.
                    let snapshot = tmpStage.appendingPathComponent("noop-backup.sqlite")
                    try snapshotLiveDatabase(from: stagedMain, to: snapshot)
                    source = snapshot
                } else {
                    source = stagedMain
                }
            } catch {
                return .failure(String(localized: "Import failed: \(error.localizedDescription)"))
            }
        }
        defer { if let d = extractedDir { try? fm.removeItem(at: d) } }

        // Validate: must be a real SQLite database (magic header "SQLite format 3\0").
        guard isSQLiteFile(at: source) else {
            return .failure(String(localized: "That file isn't a NOOP backup. It doesn't look like a SQLite database."))
        }

        // Reject any backup that isn't a clean GRDB (this-app) backup. The magic check passes for ANY
        // SQLite file, so an Android (Room) backup — or any other SQLite file that happens to carry our
        // table names without our `grdb_migrations` bookkeeping — would otherwise replace the live DB
        // and leave the migrator re-running v1 forever (`table "device" already exists`, #222). A valid
        // NOOP-Mac/iOS backup always carries `grdb_migrations`; reject everything else that holds data.
        let backupTables = sqliteTableNames(at: source)
        let origin = backupOrigin(of: backupTables)
        let hasTables = !backupTables.isEmpty
        if origin == .android || (origin == .unknown && hasTables) {
            return .failure(String(localized: "This isn't a NOOP backup from this app. It's missing the migration bookkeeping a NOOP backup carries (it looks like an Android backup or another app's database), and restoring it would strand your store. To move your history across platforms, export the WHOOP-format CSV on the other device (Settings → Export data) and import that here, or import your original WHOOP / Apple Health export."))
        }

        // #1014 defence-in-depth: both gates above read only the FIRST pages of the file — the
        // 16-byte magic and sqlite_master both survive a backup that was truncated mid-upload or
        // torn by a flaky drive/cloud sync, and such a file then "restores" into a store that
        // silently shows no data (the #1014 report; the #1000 settings code was exonerated, the
        // family needed armour). Run SQLite's own `PRAGMA quick_check` over the STAGED file,
        // read-only, BEFORE anything touches the live database, and refuse the swap honestly.
        // Legacy WAL backups have already been folded into a self-contained staged snapshot, so
        // the entire logical backup is checked before any live pathname or write gate is touched.
        if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: source.path) {
            return .failure(String(localized: "This backup file is damaged and can't be restored (SQLite reports: \(DatabaseIntegrity.readableComplaint(complaint))). Your current data was left untouched. Try an earlier backup file."))
        }

        let dbURL = URL(fileURLWithPath: dbPath)

        do {
            try WhoopStore.validateBackupSchema(at: source.path)
        } catch {
            return .failure(error.localizedDescription)
        }

        let restoredRoutes: WorkoutRouteBackup.Snapshot
        let restoredDismissals: [String]?
        do {
            if let file = extractedDir?.appendingPathComponent(SleepDismissalBackup.entryName),
               fm.fileExists(atPath: file.path) {
                restoredDismissals = try SleepDismissalBackup.decode(Data(contentsOf: file))
            } else {
                // Older archives never captured these choices. Preserve the previous restore behaviour.
                restoredDismissals = nil
            }
            if let extractedDir,
               fm.fileExists(atPath: extractedDir.appendingPathComponent(WorkoutRouteBackup.entryName).path) {
                restoredRoutes = try WorkoutRouteBackup.decode(Data(contentsOf:
                    extractedDir.appendingPathComponent(WorkoutRouteBackup.entryName)))
            } else {
                restoredRoutes = WorkoutRouteBackup.Snapshot(routes: [:])
            }
        } catch { return .failure(error.localizedDescription) }

        // AUDIT-BACKUP-02: every existing GRDB pool still points at the current inode. If we unlink/swap
        // the SQLite path while one of those pools is writing, that write can succeed against the detached
        // old inode and disappear on relaunch. Close the mutation gate BEFORE the snapshot/swap and wait
        // for all already-started store/registry writes to finish. Failures before the live pathname is
        // touched reopen the gate. Once replacement begins, both success and failure leave it closed until
        // the process is relaunched, because the old pools must never accept another mutation.
        // A prior successful restore has already detached this process's open GRDB pools.
        // A second restore attempt that later fails must not call resumeAfterFailedRestore(),
        // which would re-enable writes into those stale connections. Require a clean relaunch
        // before any additional restore; this also refuses overlapping restore attempts once
        // the first one has acquired the suspension gate.
        guard SleepDismissalBackup.shared.beginChange() else {
            return .failure(CocoaError(.fileLocking).localizedDescription)
        }
        defer { SleepDismissalBackup.shared.endChange() }
        guard StoreWriteBarrier.trySuspendAndDrainForRestore() else {
            return .failure(String(localized: "Your data has been restored. Quit and reopen NOOP for it to take effect."))
        }
        // Once the live pathname has been unlinked, every already-open GRDB pool is stale even if a
        // byte-identical rollback snapshot is copied back to that pathname: the pool still owns the old
        // unlinked inode. From that point onward the gate must stay closed until relaunch on BOTH success
        // and failure. Only failures before pathname replacement may safely resume writes.
        var databasePathWasTouched = false
        defer {
            if !databasePathWasTouched {
                StoreWriteBarrier.resumeAfterFailedRestore()
            }
        }

        do {
            if let pendingCompletionsURL {
                // The gate is already closed: a completion cannot arrive between this check and swap.
                guard try PendingWorkoutCompletion.load(at: pendingCompletionsURL).isEmpty else {
                    throw CocoaError(.fileLocking)
                }
            }
            // Preserve each rollback snapshot independently, including restores in the same second
            // across relaunches. Never delete an earlier recovery copy to reuse its timestamp.
            var sidecar = dbURL.deletingLastPathComponent()
                .appendingPathComponent("whoop-replaced-\(timestamp())-\(UUID().uuidString).sqlite")
            if fm.fileExists(atPath: dbURL.path) {
                // The live store runs in WAL mode. A plain file copy can omit committed pages that
                // still live only in `-wal`, leaving the rollback snapshot silently stale. Use
                // SQLite's online backup API so the sidecar is a consistent, self-contained snapshot
                // of the logical database while the app's pool remains open.
                try snapshotLiveDatabase(from: dbURL, to: sidecar)
                let previousRoutes = try WorkoutRouteBackup.encode(WorkoutRouteBackup.capture(from: settingsDefaults))
                try previousRoutes.write(to: sidecar.appendingPathExtension("routes.json"), options: .atomic)
                let previousSleep = try SleepDismissalBackup.encode(from: settingsDefaults)
                try previousSleep.write(to: sidecar.appendingPathExtension(SleepDismissalBackup.entryName),
                                        options: .atomic)
            } else {
                // Nothing to preserve (fresh install); report a placeholder so the message reads sensibly.
                sidecar = dbURL
            }

            // Remove the live DB and its WAL/SHM siblings, then drop the backup in.
            databasePathWasTouched = true
            do {
                try removeDatabaseFiles(at: dbURL, removeItem: removeItem)
                try copyItem(source, dbURL)
            } catch let importError {
                // The live DB was just removed and the replacement didn't land. Roll back to the
                // snapshot so a failed import leaves the user's data exactly as it was, instead of a
                // fresh-empty DB on relaunch (mirrors the Android rollback). Clear any partial-copy
                // leftover first — copyItem fails if the destination exists, which would otherwise
                // block the restore.
                guard sidecar != dbURL else {
                    // A fresh destination has no recovery snapshot. A failed copy can still leave
                    // partial bytes: clear them before relaunch can mistake them for a live store.
                    do { try removeDatabaseFiles(at: dbURL, removeItem: removeItem) }
                    catch {
                        let detail = "\(importError.localizedDescription) Partial database: \(dbURL.path). Cleanup error: \(error.localizedDescription)"
                        return .failure(String(localized: "Import failed: \(detail)")
                            + " " + String(localized: "Fully quit and reopen NOOP to load it."))
                    }
                    return .failure(String(localized: "Import failed: \(importError.localizedDescription)")
                        + " " + String(localized: "Fully quit and reopen NOOP to load it."))
                }
                if let rollbackError = restoreRollbackSnapshot(from: sidecar, to: dbURL,
                                                               removeItem: removeItem,
                                                               copyItem: copyItem) {
                    let detail = "\(importError.localizedDescription) Recovery snapshot: \(sidecar.path). Recovery error: \(rollbackError.localizedDescription)"
                    return .failure(String(localized: "Import failed: \(detail)")
                        + " " + String(localized: "Fully quit and reopen NOOP to load it."))
                }
                return .failure(String(localized: "Import failed. Your existing data was kept. \(importError.localizedDescription)")
                    + " " + String(localized: "Fully quit and reopen NOOP to load it."))
            }

            // #1014 defence-in-depth, post-swap: re-verify the file that actually LANDED at the
            // live path with a second read-only quick_check. The staged file was verified above,
            // but the copy itself can tear — disk-full mid-copy, a dying filesystem, the device
            // sleeping — and the next launch would meet a corrupt store. The landed file is
            // self-contained, including all staged legacy WAL pages. On failure, roll back to the snapshot
            // AUTOMATICALLY and say so; the snapshot file is kept either way (same policy as a
            // successful import: the user can always reach the pre-import bytes).
            if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: dbURL.path) {
                if sidecar != dbURL, fm.fileExists(atPath: sidecar.path) {
                    if let rollbackError = restoreRollbackSnapshot(from: sidecar, to: dbURL,
                                                                   removeItem: removeItem,
                                                                   copyItem: copyItem) {
                        let detail = "SQLite reports: \(DatabaseIntegrity.readableComplaint(complaint)). Recovery snapshot: \(sidecar.path). Recovery error: \(rollbackError.localizedDescription)"
                        return .failure(String(localized: "Import failed: \(detail)")
                            + " " + String(localized: "Fully quit and reopen NOOP to load it."))
                    }
                    return .failure(String(localized: "Import failed its post-restore integrity check (SQLite reports: \(DatabaseIntegrity.readableComplaint(complaint))). Your previous data was rolled back automatically and is unchanged.")
                        + " " + String(localized: "Fully quit and reopen NOOP to load it."))
                }
                // Fresh install: cleanup must succeed before claiming the damaged copy was removed.
                do { try removeDatabaseFiles(at: dbURL, removeItem: removeItem) }
                catch {
                    return .failure(String(localized: "Import failed: \(error.localizedDescription)")
                        + " " + String(localized: "Fully quit and reopen NOOP to load it."))
                }
                return .failure(String(localized: "Import failed its post-restore integrity check (SQLite reports: \(DatabaseIntegrity.readableComplaint(complaint))). The damaged file was removed; there was no previous data to roll back."))
            }

            // Source payload was validated before the swap; the old route payload is retained beside
            // the rollback database. Legacy backups clear unrelated route associations on this install.
            try WorkoutRouteBackup.apply(restoredRoutes, to: settingsDefaults)
            if let restoredDismissals {
                settingsDefaults.set(restoredDismissals, forKey: DismissedSleepSpans.defaultsKey)
            }

            // #1000: re-apply the backup's whitelisted profile/display settings (weight, height, age,
            // sex, HR-max override, unit prefs) — but only NOW, after the DB swap landed. A failed or
            // rolled-back restore returns above and never touches settings. Legacy single-entry ZIPs
            // and plain-SQLite backups have no `settings.json` (extractedDir nil / entry absent) and
            // restore exactly as before — no settings, no error. A malformed settings entry degrades
            // to "fewer keys applied" inside BackupSettings.decode; it can never fail the restore.
            if let extractedDir {
                let settingsURL = extractedDir.appendingPathComponent(BackupSettings.entryName)
                if let data = try? Data(contentsOf: settingsURL) {
                    let decoded = BackupSettings.decode(data)
                    BackupSettings.apply(decoded, to: settingsDefaults)
                    // #1361: restore custom journal behaviours. `JournalCatalogStore` is @MainActor and
                    // this runs off it, so write the restored names to the legacy `journal.customQuestions`
                    // array, clear any stale hidden list, and drop the v2 items blob — on the relaunch a
                    // restore forces, the store's init migrates those names into fresh v2 items (the same
                    // path a pre-v2 install takes). Only when the backup carried them.
                    if let joined = decoded["journal.customBehaviors"] as? String {
                        let names = joined.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
                        settingsDefaults.set(names, forKey: JournalCatalogBackupKeys.legacyCustom)
                        settingsDefaults.set([String](), forKey: JournalCatalogBackupKeys.legacyHidden)
                        settingsDefaults.removeObject(forKey: JournalCatalogBackupKeys.items)
                    }
                }
            }
            // #57 / AUDIT-BACKUP-02: record when a restore swapped the DB. The process-wide write
            // barrier remains CLOSED from this point until relaunch, so no old DatabasePool can accept a
            // mutation against the detached pre-restore inode.
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "backup.lastRestoreAt")
            return .imported(sidecar: sidecar)
        } catch {
            return .failure(String(localized: "Import failed: \(error.localizedDescription)"))
        }
    }

    // MARK: - Helpers

    /// Canonical entry name for the SQLite inside a `.noopbak` ZIP. Matches the Android exporter so
    /// a backup produced on either platform restores on the other.
    private static let backupEntryName = "noop-backup.sqlite"

    private enum BackupArchiveError: LocalizedError {
        case entryTooLarge(String)

        var errorDescription: String? {
            switch self {
            case .entryTooLarge(let name):
                return "\(name) is too large to restore safely."
            }
        }
    }

    /// "NOOP-backup-2026-06-07.noopbak"
    private static func defaultBackupName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "NOOP-backup-\(f.string(from: Date())).noopbak"
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: Date())
    }

    /// Content types accepted by the export/import panels. Includes the new `.noopbak` (ZIP),
    /// generic ZIP, and legacy `.sqlite` / `.database` types so older backups keep working.
    private static func backupContentTypes() -> [UTType] {
        var types: [UTType] = []
        if let noopbak = UTType(filenameExtension: "noopbak") { types.append(noopbak) }
        types.append(.zip)
        if let sqlite = UTType(filenameExtension: "sqlite") { types.append(sqlite) }
        types.append(.database)
        types.append(.data)
        return types
    }

    /// Which platform produced a NOOP backup, judged by its migrator's bookkeeping table.
    enum BackupOrigin: Equatable { case mac, android, unknown }

    /// Pure classification over a backup's `sqlite_master` table names: GRDB (this app) writes
    /// `grdb_migrations`, Room (the Android app) writes `room_master_table`. `.unknown` (neither —
    /// an empty or pre-migration file) is not evidence of this app's origin. Restore permits that
    /// case only when there are no tables; populated schemas require the GRDB bookkeeping marker.
    static func backupOrigin(of tableNames: Set<String>) -> BackupOrigin {
        // This platform's marker wins on the (degenerate) both-present case: restoring here is the
        // less destructive read.
        if tableNames.contains("grdb_migrations") { return .mac }
        if tableNames.contains("room_master_table") { return .android }
        // Older Room layouts didn't carry `room_master_table`; treat the Room/AndroidX duo of
        // `android_metadata` + an internal `sqlite_sequence` as an Android backup too.
        if tableNames.contains("android_metadata") && tableNames.contains("sqlite_sequence") {
            return .android
        }
        return .unknown
    }

    /// Create a transactionally consistent, self-contained copy of a live SQLite database.
    /// SQLite's online backup API reads through WAL, so committed pages that have not yet checkpointed
    /// into the main file are included. This is the correct primitive for the pre-restore rollback
    /// sidecar while the app's DatabasePool is still open.
    private static func snapshotLiveDatabase(from source: URL, to destination: URL) throws {
        var sourceDB: OpaquePointer?
        var destinationDB: OpaquePointer?

        guard sqlite3_open_v2(source.path, &sourceDB, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let sourceDB else {
            if sourceDB != nil { sqlite3_close(sourceDB) }
            throw NSError(domain: "DataBackup", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Couldn't open the current NOOP database for a safe rollback snapshot."])
        }
        defer { sqlite3_close(sourceDB) }

        guard sqlite3_open_v2(destination.path, &destinationDB,
                              SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let destinationDB else {
            if destinationDB != nil { sqlite3_close(destinationDB) }
            throw NSError(domain: "DataBackup", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Couldn't create the rollback snapshot database."])
        }
        defer { sqlite3_close(destinationDB) }

        guard let backup = sqlite3_backup_init(destinationDB, "main", sourceDB, "main") else {
            throw NSError(domain: "DataBackup", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Couldn't start the rollback snapshot: \(String(cString: sqlite3_errmsg(destinationDB)))."])
        }
        let stepResult = sqlite3_backup_step(backup, -1)
        let finishResult = sqlite3_backup_finish(backup)
        guard stepResult == SQLITE_DONE, finishResult == SQLITE_OK else {
            throw NSError(domain: "DataBackup", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "Couldn't finish the rollback snapshot: \(String(cString: sqlite3_errmsg(destinationDB)))."])
        }

        // sqlite3_backup copies the source database header as well as its pages. When the live
        // database is in WAL mode, leaving that header intact can make a later read-only open of
        // this sidecar depend on a writable `-shm` file. A rollback sidecar must stand on its own,
        // including when it is opened read-only while recovery is deciding whether to restore it.
        var journalError: UnsafeMutablePointer<CChar>?
        let journalResult = sqlite3_exec(destinationDB, "PRAGMA journal_mode=DELETE", nil, nil, &journalError)
        let journalDescription = journalError.map { String(cString: $0) }
            ?? String(cString: sqlite3_errmsg(destinationDB))
        if let journalError { sqlite3_free(journalError) }
        guard journalResult == SQLITE_OK else {
            throw NSError(domain: "DataBackup", code: 5,
                          userInfo: [NSLocalizedDescriptionKey: "Couldn't finalize the rollback snapshot journal: \(journalDescription)."])
        }
    }

    /// Put the verified pre-restore snapshot back at the live pathname and verify the copy that landed.
    /// Returning an error (rather than swallowing it) is essential: the caller must never promise that
    /// rollback succeeded when a full disk, permissions failure, or torn copy left the path unusable.
    private static func restoreRollbackSnapshot(from sidecar: URL, to destination: URL,
                                                removeItem: (URL) throws -> Void,
                                                copyItem: (URL, URL) throws -> Void) -> Error? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sidecar.path) else {
            return NSError(domain: "DataBackup", code: 6,
                           userInfo: [NSLocalizedDescriptionKey: "The recovery snapshot is missing."])
        }
        do {
            // A failed removal during replacement may have left the old WAL/SHM beside the path.
            // Clear all three, with checked errors, before landing a self-contained recovery copy.
            try removeDatabaseFiles(at: destination, removeItem: removeItem)
            try copyItem(sidecar, destination)
            if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: destination.path) {
                throw NSError(domain: "DataBackup", code: 7,
                              userInfo: [NSLocalizedDescriptionKey:
                                "The recovery copy failed its integrity check (SQLite reports: \(DatabaseIntegrity.readableComplaint(complaint)))."])
            }
            return nil
        } catch {
            return error
        }
    }

    /// Every table name in a SQLite file, opened READ-ONLY through the system SQLite so the probed
    /// file is never mutated. Returns an empty set on any failure — the caller treats that as
    /// `.unknown` and falls through to the existing behaviour.
    private static func sqliteTableNames(at url: URL) -> Set<String> {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        let sql = "SELECT name FROM sqlite_master WHERE type = 'table'"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var names: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 0) {
                names.insert(String(cString: c))
            }
        }
        return names
    }

    /// Read the first 4 bytes and check for the ZIP PK magic (`PK\x03\x04`).
    private static func isZipFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count >= 4 else { return false }
        return head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04
    }

    /// Extract only the canonical entries from a `.noopbak` ZIP at `zipURL` into `destDir`.
    /// Unknown files are ignored, and each accepted entry is streamed through an uncompressed-size cap
    /// before it lands on disk.
    private static func extractBackupZip(at zipURL: URL, into destDir: URL,
                                         allowOversize: Bool = false) throws {
        let archive = try Archive(url: zipURL, accessMode: .read)
        var accepted = Set<String>()
        for entry in archive where entry.type == .file {
            let name = (entry.path as NSString).lastPathComponent
            let limit: Int64
            switch name {
            case backupEntryName:
                limit = allowOversize ? Int64.max : maxBackupSQLiteBytes
            case BackupSettings.entryName:
                limit = maxBackupSettingsBytes
            case WorkoutRouteBackup.entryName:
                limit = WorkoutRouteBackup.maximumBytes
            case SleepDismissalBackup.entryName:
                limit = SleepDismissalBackup.maximumBytes
            default:
                continue
            }
            guard accepted.insert(name).inserted else { throw CocoaError(.fileReadCorruptFile) }
            let out = destDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: out.path) { try FileManager.default.removeItem(at: out) }
            FileManager.default.createFile(atPath: out.path, contents: nil)
            let handle = try FileHandle(forWritingTo: out)
            defer { try? handle.close() }
            var written: Int64 = 0
            _ = try archive.extract(entry) { data in
                let next = written + Int64(data.count)
                guard next <= limit else {
                    try? handle.close()
                    try? FileManager.default.removeItem(at: out)
                    throw BackupArchiveError.entryTooLarge(name)
                }
                try handle.write(contentsOf: data)
                written = next
            }
        }
    }

    /// Read the first 16 bytes and check for the SQLite magic header.
    private static func isSQLiteFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 16), head.count >= 16 else { return false }
        // "SQLite format 3" + NUL terminator.
        let magic: [UInt8] = Array("SQLite format 3".utf8) + [0x00]
        return Array(head) == magic
    }

    /// Remove the complete live SQLite file set. A failed removal must abort replacement/recovery;
    /// swallowing it can attach an old WAL to a different main database on its next open.
    private static func removeDatabaseFiles(at url: URL, removeItem: (URL) throws -> Void) throws {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] {
            let file = URL(fileURLWithPath: url.path + suffix)
            if fm.fileExists(atPath: file.path) { try removeItem(file) }
        }
    }

}
