import Foundation
import Testing
@testable import MeasureCore

@Suite struct AccuracyTests {
    func s(_ m: Double, _ e: Double, _ t: Double) -> AccuracySample {
        AccuracySample(measured: m, error: e, tape: t, source: .surface, cameraDistance: 1)
    }

    @Test func summary() throws {
        let samples = [s(1.01, 0.02, 1.0), s(2.0, 0.01, 2.03), s(3.0, 0.05, 3.0), s(0.5, 0.01, 0.505)]
        let sum = try #require(AccuracySummary.of(samples))
        #expect(sum.count == 4)
        // Errors sorted: 0, 0.005, 0.01, 0.03.
        #expect(abs(sum.median - 0.0075) < 1e-9)
        #expect(abs(sum.p95 - (0.01 + 0.02 * 0.85)) < 1e-9)
        #expect(sum.coverage == 0.75)
        #expect(AccuracySummary.of([]) == nil)
    }

    @Test func regressionRule() {
        let base = AccuracySummary(count: 30, median: 0.01, p95: 0.02, coverage: 0.9)
        #expect(!AccuracySummary(count: 30, median: 0.0119, p95: 0.02, coverage: 0.9).regressed(from: base))
        #expect(AccuracySummary(count: 30, median: 0.0121, p95: 0.02, coverage: 0.9).regressed(from: base))
    }
}

@Suite struct SurfaceAngleTests {
    let scene = SampleCapture.roomCorner(withDepth: false)

    @Test func floorToWallIsRightAngle() throws {
        let cam = scene.bundle.meta.camera!
        let r = scene.bundle.resolver()!
        let floor = try r.resolve(pixel: cam.project(Vec3(0.5, 0, -1.5))!).get()
        let wall = try r.resolve(pixel: cam.project(Vec3(0.5, 1.2, -3))!).get()
        // Normals face the camera.
        #expect(floor.normal!.dot(cam.position - floor.world) > 0)
        #expect(wall.normal!.dot(cam.position - wall.world) > 0)
        let res = try MeasurementCalculator.compute(.surfaceAngle, points: [floor, wall]).get()
        #expect(abs(res.value - .pi / 2) < 1e-9)
        #expect(res.source == .surface)
        #expect(res.error > 0 && res.error < 2 * .pi / 180)
        #expect(UnitFormatter.result(res, unit: .metres).hasPrefix("90.0°"))
    }

    @Test func lidarWallToWall() throws {
        let s = SampleCapture.roomCorner(withDepth: true)
        let cam = s.bundle.meta.camera!
        let r = s.bundle.resolver()!
        let back = try r.resolve(pixel: cam.project(Vec3(0, 1.2, -3))!).get()
        let left = try r.resolve(pixel: cam.project(Vec3(-1.5, 1.2, -2))!).get()
        #expect(back.source == .lidar)
        let res = try MeasurementCalculator.compute(.surfaceAngle, points: [back, left]).get()
        #expect(abs(res.value - .pi / 2) < 1 * .pi / 180)
        #expect(res.source == .lidar)
    }

    @Test func refusesWithoutNormals() {
        let p = ResolvedPoint(world: .zero, source: .surface, sigma: 0.01, cameraDistance: 1)
        #expect(MeasurementCalculator.compute(.surfaceAngle, points: [p, p]) == .failure(.noSurfaceNormal))
    }
}
