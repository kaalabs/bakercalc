import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum BakeLogStoreError: LocalizedError, Equatable, Sendable {
    case unreadableImage
    case imageEncodingFailed
    case photoLimitReached(Int)

    public var errorDescription: String? {
        switch self {
        case .unreadableImage:
            return "Could not decode the selected image file."
        case .imageEncodingFailed:
            return "Could not compress the bake photo as JPEG."
        case .photoLimitReached(let max):
            return "Each bake log can include up to \(max) photos."
        }
    }
}

/// Persists Baker's Log entries atomically as versioned JSON on disk alongside managed downscaled JPEG photos.
public struct BakeLogStore: Sendable {
    public let fileURL: URL
    public let photosDirectoryURL: URL

    public init(fileURL: URL, photosDirectoryURL: URL? = nil) {
        self.fileURL = fileURL
        self.photosDirectoryURL = photosDirectoryURL
            ?? fileURL.deletingLastPathComponent().appendingPathComponent("bake-photos", isDirectory: true)
    }

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("bake-logs.json", isDirectory: false)
    }

    public static let `default` = BakeLogStore(fileURL: defaultFileURL)

    private struct StorageEnvelope: Codable {
        var schemaVersion: Int
        var logs: [BakeLogEntry]
    }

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

    // MARK: - Persistence CRUD

    /// Loads all bake logs from disk sorted newest first (`bakedAt` descending, then `bakeNumber` descending).
    public func loadLogs() throws -> [BakeLogEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { return [] }
        let decoder = Self.makeDecoder()
        let decoded: [BakeLogEntry]
        if let envelope = try? decoder.decode(StorageEnvelope.self, from: data) {
            decoded = envelope.logs
        } else {
            decoded = try decoder.decode([BakeLogEntry].self, from: data)
        }
        return Self.sortLogs(decoded.map { $0.normalized() })
    }

    public func saveLogs(_ logs: [BakeLogEntry]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sorted = Self.sortLogs(logs.map { $0.normalized() })
        let envelope = StorageEnvelope(schemaVersion: 1, logs: sorted)
        let data = try Self.makeEncoder().encode(envelope)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func upsert(_ log: BakeLogEntry) throws -> [BakeLogEntry] {
        var items = (try? loadLogs()) ?? []
        var clean = log.normalized()
        clean.updatedAt = Date()
        if let idx = items.firstIndex(where: { $0.id == clean.id }) {
            items[idx] = clean
        } else {
            items.insert(clean, at: 0)
        }
        let sorted = Self.sortLogs(items)
        try saveLogs(sorted)
        return sorted
    }

    @discardableResult
    public func delete(id: String) throws -> [BakeLogEntry] {
        var items = (try? loadLogs()) ?? []
        items.removeAll { $0.id == id }
        try saveLogs(items)
        let logPhotoDir = photosDirectoryURL.appendingPathComponent(id, isDirectory: true)
        if FileManager.default.fileExists(atPath: logPhotoDir.path) {
            try? FileManager.default.removeItem(at: logPhotoDir)
        }
        return items
    }

    private static func sortLogs(_ logs: [BakeLogEntry]) -> [BakeLogEntry] {
        logs.sorted { lhs, rhs in
            if abs(lhs.bakedAt.timeIntervalSince(rhs.bakedAt)) > 0.5 {
                return lhs.bakedAt > rhs.bakedAt
            }
            if lhs.bakeNumber != rhs.bakeNumber {
                return lhs.bakeNumber > rhs.bakeNumber
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    // MARK: - Query & Lineage Helpers

    public func logs(forRecipeID recipeID: String, in logs: [BakeLogEntry]? = nil) -> [BakeLogEntry] {
        let pool = logs ?? ((try? loadLogs()) ?? [])
        return Self.sortLogs(pool.filter { $0.recipeID == recipeID })
    }

    public func latestLog(forRecipeID recipeID: String, in logs: [BakeLogEntry]? = nil) -> BakeLogEntry? {
        self.logs(forRecipeID: recipeID, in: logs).first
    }

    public func nextBakeNumber(forRecipeID recipeID: String, in logs: [BakeLogEntry]? = nil) -> Int {
        let existing = self.logs(forRecipeID: recipeID, in: logs)
        let maxNum = existing.map(\.bakeNumber).max() ?? 0
        return maxNum + 1
    }

    /// Finds the preceding bake log for continuity in AI coaching (either explicit `parentLogID` across recipe iterations,
    /// or the most recent earlier bake log of the same `recipeID`).
    public func previousLog(before log: BakeLogEntry, in logs: [BakeLogEntry]? = nil) -> BakeLogEntry? {
        let pool = logs ?? ((try? loadLogs()) ?? [])
        if let parentID = log.parentLogID,
           let explicitParent = pool.first(where: { $0.id == parentID && $0.id != log.id }) {
            return explicitParent
        }
        let sameRecipe = Self.sortLogs(pool.filter { $0.recipeID == log.recipeID && $0.id != log.id })
        return sameRecipe.first { candidate in
            candidate.bakedAt < log.bakedAt || candidate.bakeNumber < log.bakeNumber
        }
    }

    // MARK: - Managed Downscaled Photo Storage

    public func photoURL(for attachment: BakePhotoAttachment) -> URL {
        photosDirectoryURL.appendingPathComponent(attachment.relativeFilePath, isDirectory: false)
    }

    public func loadPhotoData(for attachment: BakePhotoAttachment) -> Data? {
        let url = photoURL(for: attachment)
        return try? Data(contentsOf: url)
    }

    /// Loads attached photos as inline base64 JPEG blocks ready for Gemini Interactions API Turn 1.
    public func loadInputImages(for log: BakeLogEntry) -> [InteractionInputImage] {
        log.photos.enumerated().compactMap { idx, photo in
            guard let data = loadPhotoData(for: photo), !data.isEmpty else {
                return nil
            }
            return InteractionInputImage(
                mimeType: "image/jpeg",
                base64Data: data.base64EncodedString(),
                label: "Photo \(idx + 1) (\(photo.promptLabel))"
            )
        }
    }

    /// Imports an image file from disk, automatically normalizing EXIF orientation and downscaling
    /// to `maxLongEdge` (default 1600 px) as a compact JPEG inside `bake-photos/<logID>/<photoID>.jpg`.
    public func importPhoto(
        from sourceURL: URL,
        forLogID logID: String,
        kind: BakePhotoKind = .crumbCrossSection,
        caption: String = "",
        maxLongEdge: Int = 1600,
        jpegQuality: Double = 0.82
    ) throws -> BakePhotoAttachment {
        let rawData = try Data(contentsOf: sourceURL)
        return try importPhoto(
            imageData: rawData,
            forLogID: logID,
            kind: kind,
            caption: caption,
            maxLongEdge: maxLongEdge,
            jpegQuality: jpegQuality
        )
    }

    /// Imports raw image bytes (JPEG, PNG, HEIC, WebP, TIFF), downscales to `maxLongEdge`, and writes JPEG on disk.
    public func importPhoto(
        imageData: Data,
        forLogID logID: String,
        kind: BakePhotoKind = .crumbCrossSection,
        caption: String = "",
        maxLongEdge: Int = 1600,
        jpegQuality: Double = 0.82
    ) throws -> BakePhotoAttachment {
        guard !imageData.isEmpty,
              let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw BakeLogStoreError.unreadableImage
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(256, maxLongEdge)
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw BakeLogStoreError.unreadableImage
        }

        let jpegData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            jpegData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw BakeLogStoreError.imageEncodingFailed
        }

        let destOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.3, min(0.95, jpegQuality))
        ]
        CGImageDestinationAddImage(destination, cgImage, destOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination), jpegData.length > 0 else {
            throw BakeLogStoreError.imageEncodingFailed
        }

        let photoID = UUID().uuidString
        let cleanLogID = logID.trimmingCharacters(in: .whitespacesAndNewlines)
        let logDir = photosDirectoryURL.appendingPathComponent(cleanLogID, isDirectory: true)
        try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)

        let relativePath = "\(cleanLogID)/\(photoID).jpg"
        let destinationURL = photosDirectoryURL.appendingPathComponent(relativePath, isDirectory: false)
        try (jpegData as Data).write(to: destinationURL, options: .atomic)

        return BakePhotoAttachment(
            id: photoID,
            kind: kind,
            relativeFilePath: relativePath,
            caption: caption,
            widthPx: cgImage.width,
            heightPx: cgImage.height,
            createdAt: Date()
        )
    }

    public func deletePhotoFile(_ attachment: BakePhotoAttachment) {
        let url = photoURL(for: attachment)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Shareable Markdown Export

    public func exportMarkdown(for log: BakeLogEntry) -> String {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short

        let styleTemplate = log.recipeSnapshot.breadStyleTemplate
        var lines: [String] = [
            "# \(log.recipeSnapshot.recipeName.isEmpty ? "Untitled Recipe" : log.recipeSnapshot.recipeName) — \(log.displayTitle)",
            "_Style: \(styleTemplate.displayName) · Baked \(df.string(from: log.bakedAt)) · As-Baked Formula: \(log.recipeSnapshot.subtitle)_",
            ""
        ]

        if log.temperatures.hasAnyValue {
            lines.append("## Temperatures & Bench Metrics")
            let t = log.temperatures
            var items: [String] = []
            if !t.ambientTempC.isEmpty { items.append("Ambient: \(t.ambientTempC)") }
            if !t.flourTempC.isEmpty { items.append("Flour: \(t.flourTempC)") }
            if !t.waterTempC.isEmpty { items.append("Water: \(t.waterTempC)") }
            if !t.finalDoughTempC.isEmpty { items.append("Dough (FDT): \(t.finalDoughTempC)") }
            if !t.coldRetardTempC.isEmpty { items.append("Retard: \(t.coldRetardTempC)") }
            if !t.styleMetricValue.isEmpty {
                let metricTitle = styleTemplate.styleMetricLabel ?? "Style Metric"
                items.append("\(metricTitle): \(t.styleMetricValue)")
            }
            lines.append(items.map { "- \($0)" }.joined(separator: "\n"))
            lines.append("")
        }

        if !log.stages.isEmpty {
            lines.append("## Production Timeline")
            for (idx, stage) in log.stages.enumerated() {
                var detailParts: [String] = []
                if let planDur = stage.plannedDuration { detailParts.append("Planned: \(planDur)") }
                if !stage.actualTimeOrDuration.isEmpty { detailParts.append("Actual: \(stage.actualTimeOrDuration)") }
                if !stage.tempOrRise.isEmpty { detailParts.append("Temp/Rise: \(stage.tempOrRise)") }
                let header = detailParts.isEmpty
                    ? "### \(idx + 1). \(stage.phase)"
                    : "### \(idx + 1). \(stage.phase) (\(detailParts.joined(separator: " · ")))"
                lines.append(header)
                if !stage.notes.isEmpty {
                    lines.append(stage.notes)
                }
            }
            lines.append("")
        }

        if log.evaluation.hasAnyEvaluation {
            lines.append("## Bake Evaluation")
            let ev = log.evaluation
            if !ev.conciseTagSummary.isEmpty {
                lines.append("**\(ev.conciseTagSummary)**")
            }
            if let handling = ev.doughHandling {
                lines.append("- **Dough Handling:** \(handling.displayLabel)")
            }
            if !ev.whatWorkedWell.isEmpty {
                lines.append("- **What worked well:** \(ev.whatWorkedWell)")
            }
            if !ev.whatToImprove.isEmpty {
                lines.append("- **What to improve:** \(ev.whatToImprove)")
            }
            lines.append("")
        }

        if let outcome = log.coaching?.commitOutcome {
            lines.append("## Agreed Next-Bake Action Plan (\(outcome.badgeLabel))")
            for item in outcome.summaryLines {
                lines.append("- \(item)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }
}
