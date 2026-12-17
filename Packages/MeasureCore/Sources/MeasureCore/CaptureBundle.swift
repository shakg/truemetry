import Foundation

/// meta.json of a capture bundle.
public struct CaptureMeta: Equatable, Sendable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var deviceModel: String
    public var tier: DeviceTier
    public var createdAt: Date
    /// Photo size in pixels (landscape sensor orientation).
    public var imageSize: Vec2
    /// 3x3 intrinsics at photo resolution, column-major.
    public var intrinsics: Matrix3
    /// Camera-to-world 4x4, column-major.
    public var cameraTransform: Matrix4
    /// ARKit tracking state at capture, e.g. "normal", "limited.excessiveMotion".
    public var trackingState: String
    /// Depth map size (width, height); nil when the capture has no depth.
    public var depthSize: Vec2?
    /// Clockwise quarter turns from the sensor image to upright display (0...3).
    /// A portrait iPhone capture is 1. Optional in JSON, default 0.
    public var displayRotation: Int

    public init(
        schemaVersion: Int = CaptureMeta.currentSchemaVersion,
        id: UUID = UUID(),
        deviceModel: String,
        tier: DeviceTier,
        createdAt: Date,
        imageSize: Vec2,
        intrinsics: Matrix3,
        cameraTransform: Matrix4,
        trackingState: String,
        depthSize: Vec2? = nil,
        displayRotation: Int = 0
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.deviceModel = deviceModel
        self.tier = tier
        self.createdAt = createdAt
        self.imageSize = imageSize
        self.intrinsics = intrinsics
        self.cameraTransform = cameraTransform
        self.trackingState = trackingState
        self.depthSize = depthSize
        self.displayRotation = ((displayRotation % 4) + 4) % 4
    }

    public var cameraIntrinsics: CameraIntrinsics { CameraIntrinsics(matrix: intrinsics, imageSize: imageSize) }

    public var camera: CameraModel? { CameraModel(intrinsics: cameraIntrinsics, cameraToWorld: cameraTransform) }

    /// Sensor-to-display pixel mapping for this photo.
    public var display: DisplayRotation { DisplayRotation(quarterTurns: displayRotation, sensorSize: imageSize) }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, id, deviceModel, tier, createdAt, imageSize, intrinsics, cameraTransform, trackingState, depthSize
        case displayRotation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        id = try c.decode(UUID.self, forKey: .id)
        deviceModel = try c.decode(String.self, forKey: .deviceModel)
        tier = try c.decode(DeviceTier.self, forKey: .tier)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        imageSize = try Self.size(c, .imageSize)
        intrinsics = try c.decode(Matrix3.self, forKey: .intrinsics)
        cameraTransform = try c.decode(Matrix4.self, forKey: .cameraTransform)
        trackingState = try c.decode(String.self, forKey: .trackingState)
        depthSize = c.contains(.depthSize) ? try Self.size(c, .depthSize) : nil
        let turns = try c.decodeIfPresent(Int.self, forKey: .displayRotation) ?? 0
        guard (0...3).contains(turns) else {
            throw DecodingError.dataCorruptedError(forKey: .displayRotation, in: c, debugDescription: "Expected 0...3")
        }
        displayRotation = turns
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(deviceModel, forKey: .deviceModel)
        try c.encode(tier, forKey: .tier)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode([imageSize.x, imageSize.y], forKey: .imageSize)
        try c.encode(intrinsics, forKey: .intrinsics)
        try c.encode(cameraTransform, forKey: .cameraTransform)
        try c.encode(trackingState, forKey: .trackingState)
        if let depthSize { try c.encode([depthSize.x, depthSize.y], forKey: .depthSize) }
        try c.encode(displayRotation, forKey: .displayRotation)
    }

    private static func size(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> Vec2 {
        let a = try c.decode([Double].self, forKey: key)
        guard a.count == 2, a[0] > 0, a[1] > 0 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Expected [width, height] > 0")
        }
        return Vec2(a[0], a[1])
    }
}

/// One capture in memory. On disk:
/// ```
/// capture-<uuid>/
///   photo.heic       written by CaptureKit; passed through as bytes here
///   meta.json        CaptureMeta
///   planes.json      [SurfacePlane]
///   depth.f16        LiDAR only: width×height Float16 metres, row-major, little-endian
///   confidence.u8    LiDAR only: width×height UInt8, 0 low / 1 mid / 2 high
/// ```
public struct CaptureBundle: Equatable, Sendable {
    public var meta: CaptureMeta
    public var planes: [SurfacePlane]
    public var depth: DepthMap?
    public var photo: Data?

    public init(meta: CaptureMeta, planes: [SurfacePlane], depth: DepthMap? = nil, photo: Data? = nil) {
        self.meta = meta
        self.planes = planes
        self.depth = depth
        self.photo = photo
    }

    public var folderName: String { "capture-\(meta.id.uuidString.lowercased())" }

    /// A resolver for taps on this capture's photo.
    public func resolver() -> PointResolver? {
        meta.camera.map { PointResolver(camera: $0, planes: planes, depth: depth) }
    }
}

public enum CaptureBundleError: Error, Equatable, Sendable {
    case missingFile(String)
    case unsupportedSchema(Int)
    case badDepthSize(expected: Int, actual: Int)
    case invalidCamera
}

public enum CaptureBundleCodec {
    public static let photoFile = "photo.heic"
    public static let metaFile = "meta.json"
    public static let planesFile = "planes.json"
    public static let depthFile = "depth.f16"
    public static let confidenceFile = "confidence.u8"

    // MARK: JSON

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: Binary depth and confidence

    public static func encodeDepth(_ values: [Float]) -> Data {
        var data = Data(capacity: values.count * 2)
        for v in values {
            let h = Half.bits(from: v).littleEndian
            withUnsafeBytes(of: h) { data.append(contentsOf: $0) }
        }
        return data
    }

    public static func decodeDepth(_ data: Data, count: Int) throws -> [Float] {
        guard data.count == count * 2 else { throw CaptureBundleError.badDepthSize(expected: count * 2, actual: data.count) }
        return data.withUnsafeBytes { raw in
            (0..<count).map { i in
                let lo = UInt16(raw[2 * i]), hi = UInt16(raw[2 * i + 1])
                return Half.float(from: lo | hi << 8)
            }
        }
    }

    // MARK: Folder

    // MARK: Files in memory

    /// The bundle's files by name (see `CaptureBundle`). Storage keeps these as data
    /// fields; `write(_:into:)` puts them in a folder.
    public static func files(of bundle: CaptureBundle) throws -> [String: Data] {
        var meta = bundle.meta
        meta.depthSize = bundle.depth.map(\.size)
        let enc = encoder()
        var out: [String: Data] = [
            metaFile: try enc.encode(meta),
            planesFile: try enc.encode(bundle.planes),
        ]
        if let photo = bundle.photo { out[photoFile] = photo }
        if let depth = bundle.depth {
            out[depthFile] = encodeDepth(depth.depth)
            if !depth.confidence.isEmpty { out[confidenceFile] = Data(depth.confidence) }
        }
        return out
    }

    /// Decodes a bundle from its files. A missing photo is allowed (it may still be syncing).
    public static func decode(files: [String: Data]) throws -> CaptureBundle {
        func load(_ name: String) throws -> Data {
            guard let d = files[name] else { throw CaptureBundleError.missingFile(name) }
            return d
        }
        let dec = decoder()
        let meta = try dec.decode(CaptureMeta.self, from: load(metaFile))
        guard meta.schemaVersion <= CaptureMeta.currentSchemaVersion else {
            throw CaptureBundleError.unsupportedSchema(meta.schemaVersion)
        }
        guard meta.camera != nil else { throw CaptureBundleError.invalidCamera }
        let planes = try dec.decode([SurfacePlane].self, from: load(planesFile))

        var depth: DepthMap?
        if let size = meta.depthSize {
            let w = Int(size.x), h = Int(size.y)
            let values = try decodeDepth(load(depthFile), count: w * h)
            var confidence: [UInt8] = []
            if let c = files[confidenceFile] {
                confidence = [UInt8](c)
                guard confidence.count == w * h else {
                    throw CaptureBundleError.badDepthSize(expected: w * h, actual: confidence.count)
                }
            }
            depth = DepthMap(width: w, height: h, depth: values, confidence: confidence)
        }
        return CaptureBundle(meta: meta, planes: planes, depth: depth, photo: files[photoFile])
    }

    // MARK: Folder

    /// Writes the bundle into `directory/<folderName>` atomically: files go to a temporary
    /// sibling folder first, which then replaces any existing bundle. Returns the folder URL.
    @discardableResult
    public static func write(_ bundle: CaptureBundle, into directory: URL) throws -> URL {
        let fm = FileManager.default
        let dest = directory.appendingPathComponent(bundle.folderName, isDirectory: true)
        let tmp = directory.appendingPathComponent(".\(bundle.folderName).tmp-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        do {
            for (name, data) in try files(of: bundle) {
                try data.write(to: tmp.appendingPathComponent(name))
            }
            try replace(dest, with: tmp)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
        return dest
    }

    /// Moves `new` to `dest`, keeping the old folder until the move succeeds.
    /// (`FileManager.replaceItemAt` does not replace non-empty folders on Linux.)
    private static func replace(_ dest: URL, with new: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dest.path) else {
            try fm.moveItem(at: new, to: dest)
            return
        }
        let backup = dest.deletingLastPathComponent()
            .appendingPathComponent(".\(dest.lastPathComponent).old-\(UUID().uuidString)", isDirectory: true)
        try fm.moveItem(at: dest, to: backup)
        do {
            try fm.moveItem(at: new, to: dest)
        } catch {
            try? fm.moveItem(at: backup, to: dest)
            throw error
        }
        try? fm.removeItem(at: backup)
    }

    /// Reads a bundle folder. The photo is loaded only when `loadPhoto` is true.
    public static func read(from folder: URL, loadPhoto: Bool = false) throws -> CaptureBundle {
        var files: [String: Data] = [:]
        var names = [metaFile, planesFile, depthFile, confidenceFile]
        if loadPhoto { names.append(photoFile) }
        for name in names {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { files[name] = try Data(contentsOf: url) }
        }
        return try decode(files: files)
    }
}

/// IEEE 754 half-precision conversion done by hand, because `Float16` is unavailable
/// on Intel Macs.
public enum Half {
    public static func bits(from value: Float) -> UInt16 {
        let f = value.bitPattern
        let sign = UInt16((f >> 16) & 0x8000)
        let exp = Int((f >> 23) & 0xFF)
        var mant = f & 0x7F_FFFF

        if exp == 0xFF {   // Inf or NaN
            return sign | 0x7C00 | (mant != 0 ? 0x200 : 0)
        }
        let e = exp - 127 + 15
        if e >= 0x1F { return sign | 0x7C00 }   // overflow to Inf
        if e <= 0 {
            // Subnormal half (or zero).
            guard e >= -10 else { return sign }
            mant |= 0x80_0000
            let shift = UInt32(14 - e)
            var h = mant >> shift
            let rem = mant & ((1 << shift) - 1)
            let halfway = UInt32(1) << (shift - 1)
            if rem > halfway || (rem == halfway && (h & 1) == 1) { h += 1 }
            return sign | UInt16(h)
        }
        var h = UInt32(e) << 10 | (mant >> 13)
        let rem = mant & 0x1FFF
        if rem > 0x1000 || (rem == 0x1000 && (h & 1) == 1) { h += 1 }   // may carry into exponent: correct
        return sign | UInt16(h)
    }

    public static func float(from h: UInt16) -> Float {
        let sign = UInt32(h & 0x8000) << 16
        let exp = Int((h >> 10) & 0x1F)
        let mant = UInt32(h & 0x3FF)
        switch exp {
        case 0:
            // Zero or subnormal: mant × 2^-24.
            let v = Float(mant) * Float(sign: .plus, exponent: -24, significand: 1)
            return sign != 0 ? -v : v
        case 0x1F:
            return Float(bitPattern: sign | 0x7F80_0000 | (mant << 13))
        default:
            return Float(bitPattern: sign | UInt32(exp - 15 + 127) << 23 | (mant << 13))
        }
    }
}
