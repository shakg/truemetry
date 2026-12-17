import Foundation
import Testing
@testable import MeasureCore

@Suite struct CaptureBundleTests {
    @Test func halfFloatExactValues() {
        for v: Float in [0, 1, -2, 0.5, 65504, 1.0 / 1024, 6.1035156e-05, 5.9604645e-08] {
            #expect(Half.float(from: Half.bits(from: v)) == v)
        }
        #expect(Half.bits(from: 1) == 0x3C00)
        #expect(Half.bits(from: -2) == 0xC000)
        #expect(Half.float(from: Half.bits(from: 1e6)) == .infinity)
        #expect(Half.float(from: Half.bits(from: .nan)).isNaN)
        #expect(Half.float(from: Half.bits(from: 1e-9)) == 0)
    }

    @Test func halfFloatPrecisionOverDepthRange() {
        // Rounding error is at most half a step: 0.98 mm in [2, 4) m, 1.95 mm in [4, 8) m.
        var v: Float = 0.2
        while v < 5 {
            let back = Half.float(from: Half.bits(from: v))
            let step = Float(1 << max(0, Int(log2(v)) + 1)) / 1024
            #expect(abs(back - v) <= step / 2 + 1e-7)
            v += 0.0137
        }
        // Ties round to even: 1 + 1/2048 is halfway between 1 and 1 + 1/1024.
        #expect(Half.bits(from: 1 + 1.0 / 2048) == 0x3C00)
        #expect(Half.bits(from: 1 + 3.0 / 2048) == 0x3C02)
    }

    func sampleBundle(withDepth: Bool) -> CaptureBundle {
        let cam = Scene.camera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0, 1, -2))
        let floor = Scene.anchor(origin: .zero, normal: Vec3(0, 1, 0), extent: Vec2(4, 4), alignment: .horizontal,
                                 classification: "floor", boundary: [Vec2(-2, -2), Vec2(2, -2), Vec2(2, 2), Vec2(-2, 2)])
        let wall = Scene.anchor(origin: Vec3(0, 1, -2), normal: Vec3(0, 0, 1), extent: Vec2(3, 2.5), alignment: .vertical,
                                classification: "wall")
        let depth = withDepth
            ? Scene.renderDepth(camera: cam, planes: [floor.plane, wall.plane], size: (32, 24)) { x, y in UInt8((x + y) % 3) }
            : nil
        let meta = CaptureMeta(
            deviceModel: "iPhone13,3", tier: withDepth ? .precision : .surface,
            createdAt: Date(timeIntervalSince1970: 1_797_000_000),
            imageSize: Scene.photoSize, intrinsics: Scene.intrinsics.matrix,
            cameraTransform: cam.cameraToWorld, trackingState: "normal"
        )
        return CaptureBundle(meta: meta, planes: [floor, wall], depth: depth, photo: withDepth ? Data([1, 2, 3, 4]) : nil)
    }

    func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func roundTripWithDepth() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let b = sampleBundle(withDepth: true)
        let folder = try CaptureBundleCodec.write(b, into: dir)
        #expect(folder.lastPathComponent == b.folderName)
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        #expect(files == ["meta.json", "planes.json", "depth.f16", "confidence.u8", "photo.heic"])
        #expect(try Data(contentsOf: folder.appendingPathComponent("depth.f16")).count == 32 * 24 * 2)

        let r = try CaptureBundleCodec.read(from: folder, loadPhoto: true)
        #expect(r.meta.depthSize == Vec2(32, 24))
        #expect(r.planes == b.planes)
        #expect(r.photo == b.photo)
        let d = try #require(r.depth), orig = try #require(b.depth)
        #expect(d.confidence == orig.confidence)
        for (x, y) in zip(d.depth, orig.depth) { #expect(abs(x - y) <= 0.002) }

        var expectedMeta = b.meta
        expectedMeta.depthSize = Vec2(32, 24)
        #expect(r.meta == expectedMeta)
        // Photo is not loaded unless asked.
        #expect(try CaptureBundleCodec.read(from: folder).photo == nil)
    }

    @Test func roundTripSurfaceOnlyAndOverwrite() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var b = sampleBundle(withDepth: false)
        let folder = try CaptureBundleCodec.write(b, into: dir)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["meta.json", "planes.json"])
        #expect(try CaptureBundleCodec.read(from: folder) == b)

        b.planes.removeLast()
        try CaptureBundleCodec.write(b, into: dir)
        #expect(try CaptureBundleCodec.read(from: folder).planes.count == 1)
        // No temp folders left behind.
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [b.folderName])
    }

    @Test func metaJSONUsesPRDKeys() throws {
        let data = try CaptureBundleCodec.encoder().encode(sampleBundle(withDepth: false).meta)
        let obj = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(obj.keys) == ["schemaVersion", "id", "deviceModel", "tier", "createdAt", "imageSize",
                                  "intrinsics", "cameraTransform", "trackingState", "displayRotation"])
        #expect(obj["createdAt"] as? String == "2026-12-11T14:40:00Z")
    }

    @Test func displayRotationDefaultsToZeroAndIsValidated() throws {
        var obj = try #require(try JSONSerialization.jsonObject(
            with: CaptureBundleCodec.encoder().encode(sampleBundle(withDepth: false).meta)) as? [String: Any])
        obj.removeValue(forKey: "displayRotation")
        let old = try CaptureBundleCodec.decoder().decode(CaptureMeta.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(old.displayRotation == 0)
        obj["displayRotation"] = 5
        #expect(throws: DecodingError.self) {
            try CaptureBundleCodec.decoder().decode(CaptureMeta.self, from: JSONSerialization.data(withJSONObject: obj))
        }
    }

    @Test func inMemoryFilesRoundTrip() throws {
        let b = sampleBundle(withDepth: true)
        let files = try CaptureBundleCodec.files(of: b)
        #expect(Set(files.keys) == ["meta.json", "planes.json", "depth.f16", "confidence.u8", "photo.heic"])
        let r = try CaptureBundleCodec.decode(files: files)
        #expect(r.planes == b.planes)
        #expect(r.photo == b.photo)
        #expect(r.depth?.confidence == b.depth?.confidence)

        // Photo may still be syncing: decode without it.
        var noPhoto = files
        noPhoto["photo.heic"] = nil
        #expect(try CaptureBundleCodec.decode(files: noPhoto).photo == nil)
        noPhoto["planes.json"] = nil
        #expect(throws: CaptureBundleError.missingFile("planes.json")) { try CaptureBundleCodec.decode(files: noPhoto) }
    }

    @Test func readErrors() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(throws: CaptureBundleError.missingFile("meta.json")) { try CaptureBundleCodec.read(from: dir) }

        var b = sampleBundle(withDepth: true)
        b.meta.schemaVersion = 99
        let folder = try CaptureBundleCodec.write(b, into: dir)
        #expect(throws: CaptureBundleError.unsupportedSchema(99)) { try CaptureBundleCodec.read(from: folder) }

        b.meta.schemaVersion = 1
        try CaptureBundleCodec.write(b, into: dir)
        try Data([0, 0]).write(to: folder.appendingPathComponent("depth.f16"))
        #expect(throws: CaptureBundleError.badDepthSize(expected: 32 * 24 * 2, actual: 2)) {
            try CaptureBundleCodec.read(from: folder)
        }
    }
}
