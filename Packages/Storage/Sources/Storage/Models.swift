import Foundation
import SwiftData
import MeasureCore

// CloudKit rules (PRD "Data model"): every property optional or defaulted, no unique
// constraints, optional relationships with inverses. Sync is switched on in M2.

@Model
public final class Project {
    public var id: UUID = UUID()
    public var name: String = ""
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()
    public var sortIndex: Int = 0
    /// Set when moved to Recently Deleted (PRJ-3); purged after 30 days.
    public var deletedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \Capture.project)
    public var captures: [Capture]? = []

    public init(name: String, sortIndex: Int = 0) {
        self.name = name
        self.sortIndex = sortIndex
    }

    /// Live captures, newest first.
    public var sortedCaptures: [Capture] {
        (captures ?? []).filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
    }
}

@Model
public final class Capture {
    public var id: UUID = UUID()
    public var project: Project?
    public var createdAt: Date = Date()
    public var tierRaw: String = DeviceTier.surface.rawValue
    public var deletedAt: Date?
    /// Bytes of all bundle files and the thumbnail, for the iCloud storage figure (SYN-4).
    public var byteSize: Int = 0
    /// Synthetic sample (Simulator demo); does not count toward the free limit.
    public var isSample: Bool = false
    /// Small JPEG for lists.
    @Attribute(.externalStorage) public var thumbnail: Data?
    // Capture bundle files (see MeasureCore.CaptureBundleCodec). Large ones are external
    // assets so lists load before images arrive (SYN-3).
    public var metaJSON: Data?
    public var planesJSON: Data?
    @Attribute(.externalStorage) public var photo: Data?
    @Attribute(.externalStorage) public var depth: Data?
    @Attribute(.externalStorage) public var confidence: Data?
    @Relationship(deleteRule: .cascade, inverse: \SavedMeasurement.capture)
    public var measurements: [SavedMeasurement]? = []
    @Relationship(deleteRule: .cascade, inverse: \Note.capture)
    public var notes: [Note]? = []

    public init(bundle: CaptureBundle, thumbnail: Data?) throws {
        id = bundle.meta.id
        createdAt = bundle.meta.createdAt
        tierRaw = bundle.meta.tier.rawValue
        self.thumbnail = thumbnail
        let files = try CaptureBundleCodec.files(of: bundle)
        metaJSON = files[CaptureBundleCodec.metaFile]
        planesJSON = files[CaptureBundleCodec.planesFile]
        photo = files[CaptureBundleCodec.photoFile]
        depth = files[CaptureBundleCodec.depthFile]
        confidence = files[CaptureBundleCodec.confidenceFile]
        byteSize = files.values.reduce(0) { $0 + $1.count } + (thumbnail?.count ?? 0)
        isSample = bundle.meta.deviceModel == "Sample"
    }

    public var tier: DeviceTier { DeviceTier(rawValue: tierRaw) ?? .surface }

    /// The capture's bundle; the photo is included when it has arrived.
    public func bundle() throws -> CaptureBundle {
        var files: [String: Data] = [:]
        files[CaptureBundleCodec.metaFile] = metaJSON
        files[CaptureBundleCodec.planesFile] = planesJSON
        files[CaptureBundleCodec.photoFile] = photo
        files[CaptureBundleCodec.depthFile] = depth
        files[CaptureBundleCodec.confidenceFile] = confidence
        return try CaptureBundleCodec.decode(files: files)
    }

    public var sortedMeasurements: [SavedMeasurement] {
        (measurements ?? []).sorted { $0.createdAt < $1.createdAt }
    }
}

/// PRD entity "Measurement"; named so it does not clash with Foundation.Measurement.
@Model
public final class SavedMeasurement {
    public var id: UUID = UUID()
    public var capture: Capture?
    public var kindRaw: String = MeasurementKind.distance.rawValue
    public var label: String = ""
    public var colorIndex: Int = 0
    public var lineWidthIndex: Int = 1
    /// World points in the capture's frame (PointCodec), never pixels.
    public var pointsWorld: Data = Data()
    public var sourceRaw: String = MeasurementSource.surface.rawValue
    /// SI value: metres, square metres or radians.
    public var value: Double = 0
    /// Shown ± (2 sigma), same unit as `value`.
    public var errorEstimate: Double = 0
    public var farWarning: Bool = false
    /// Tape-measured value typed by the user (MEA-6), SI units.
    public var manualValue: Double?
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public init(result: MeasurementResult, points: [Vec3], label: String = "", colorIndex: Int = 0) {
        kindRaw = result.kind.rawValue
        sourceRaw = result.source.rawValue
        value = result.value
        errorEstimate = result.error
        farWarning = result.farWarning
        pointsWorld = PointCodec.encode(points)
        self.label = label
        self.colorIndex = colorIndex
    }

    public var kind: MeasurementKind { MeasurementKind(rawValue: kindRaw) ?? .distance }
    public var source: MeasurementSource { MeasurementSource(rawValue: sourceRaw) ?? .surface }
    public var points: [Vec3] { PointCodec.decode(pointsWorld) ?? [] }

    /// The measured result, before any manual override.
    public var measured: MeasurementResult {
        MeasurementResult(kind: kind, value: value, error: errorEstimate, source: source, farWarning: farWarning)
    }

    /// What to show: the manual value when set, otherwise the measured one.
    public var shown: MeasurementResult {
        manualValue.map { MeasurementResult.manual(kind: kind, value: $0) } ?? measured
    }

    /// Replaces points and result, e.g. after a point is dragged.
    public func update(result: MeasurementResult, points: [Vec3]) {
        kindRaw = result.kind.rawValue
        sourceRaw = result.source.rawValue
        value = result.value
        errorEstimate = result.error
        farWarning = result.farWarning
        pointsWorld = PointCodec.encode(points)
        updatedAt = Date()
    }
}

@Model
public final class Note {
    public var id: UUID = UUID()
    public var capture: Capture?
    public var text: String = ""
    public var pointWorld: Data?
    public var createdAt: Date = Date()

    public init(text: String, point: Vec3?) {
        self.text = text
        pointWorld = point.map { PointCodec.encode([$0]) }
    }

    public var point: Vec3? { pointWorld.flatMap(PointCodec.decode)?.first }
}
