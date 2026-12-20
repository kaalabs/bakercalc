import Foundation

/// Persists the Flour Brand Properties Database as pretty-printed JSON on disk.
/// On first launch (when the file does not exist), automatically seeds the database with
/// `EuropeanFlourCatalog.allFlours`. Users can freely add, modify, and delete any flour.
public struct FlourDatabaseStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("flour-database.json", isDirectory: false)
    }

    public static let `default` = FlourDatabaseStore(fileURL: defaultFileURL)

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private var catalogStateFileURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("flour-catalog-state.json", isDirectory: false)
    }

    private struct CatalogState: Codable {
        var seededBuiltInIDs: Set<String>
    }

    private func loadSeededBuiltInIDs() -> Set<String>? {
        guard FileManager.default.fileExists(atPath: catalogStateFileURL.path),
              let data = try? Data(contentsOf: catalogStateFileURL),
              let state = try? Self.makeDecoder().decode(CatalogState.self, from: data) else {
            return nil
        }
        return state.seededBuiltInIDs
    }

    private func saveSeededBuiltInIDs(_ ids: Set<String>) {
        let directory = catalogStateFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let state = CatalogState(seededBuiltInIDs: ids)
        if let data = try? Self.makeEncoder().encode(state) {
            try? data.write(to: catalogStateFileURL, options: .atomic)
        }
    }

    /// Loads all flours from disk. If no database file exists yet, seeds with the built-in
    /// European quality flour catalog and writes it to disk. When an existing database is loaded,
    /// any newly added catalog flours that have never been seeded before are merged automatically
    /// while respecting any flours the user previously modified or deleted.
    public func loadFlours() throws -> [FlourProfile] {
        let catalog = EuropeanFlourCatalog.allFlours
        let allCatalogIDs = Set(catalog.map(\.id))

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            try saveFlours(catalog)
            saveSeededBuiltInIDs(allCatalogIDs)
            return catalog
        }

        let data = try Data(contentsOf: fileURL)
        var flours = data.isEmpty ? [] : try Self.makeDecoder().decode([FlourProfile].self, from: data)

        // Merge genuinely new built-in flours added in updates without resurrecting user-deleted flours
        let previouslySeeded = loadSeededBuiltInIDs()
        let existingIDs = Set(flours.map(\.id))
        let newlyAdded: [FlourProfile]

        if let previouslySeeded {
            newlyAdded = catalog.filter { !previouslySeeded.contains($0.id) && !existingIDs.contains($0.id) }
        } else {
            // Upgrading an older database file that predates catalog-state tracking: add missing built-ins once
            newlyAdded = catalog.filter { !existingIDs.contains($0.id) }
        }

        if !newlyAdded.isEmpty {
            flours.append(contentsOf: newlyAdded)
            try saveFlours(flours)
        }
        if previouslySeeded == nil || !newlyAdded.isEmpty {
            saveSeededBuiltInIDs((previouslySeeded ?? []).union(allCatalogIDs))
        }

        return flours
    }

    /// Atomically writes the full list of flours to disk.
    public func saveFlours(_ flours: [FlourProfile]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let normalized = flours.map { $0.normalized() }
        let data = try Self.makeEncoder().encode(normalized)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Inserts a new flour or updates an existing flour in-place by `id`, then persists.
    @discardableResult
    public func upsert(_ flour: FlourProfile) throws -> [FlourProfile] {
        var flours = (try? loadFlours()) ?? []
        var clean = flour.normalized()
        clean.updatedAt = Date()
        if let existingIndex = flours.firstIndex(where: { $0.id == clean.id }) {
            flours[existingIndex] = clean
        } else {
            flours.insert(clean, at: 0)
        }
        try saveFlours(flours)
        return flours
    }

    /// Deletes the flour with the given `id` (whether built-in or custom) and persists.
    @discardableResult
    public func delete(id: String) throws -> [FlourProfile] {
        var flours = (try? loadFlours()) ?? []
        flours.removeAll { $0.id == id }
        try saveFlours(flours)
        return flours
    }

    /// Restores missing built-in European flours (or resets all built-ins when `overwriteModifiedBuiltIns` is true)
    /// while preserving all user-created custom flours.
    @discardableResult
    public func restoreBuiltInFlours(overwriteModifiedBuiltIns: Bool = false) throws -> [FlourProfile] {
        var flours = (try? loadFlours()) ?? []
        let catalog = EuropeanFlourCatalog.allFlours

        for builtIn in catalog {
            if let existingIndex = flours.firstIndex(where: { $0.id == builtIn.id }) {
                if overwriteModifiedBuiltIns {
                    flours[existingIndex] = builtIn
                }
            } else {
                flours.append(builtIn)
            }
        }
        try saveFlours(flours)
        return flours
    }
}
