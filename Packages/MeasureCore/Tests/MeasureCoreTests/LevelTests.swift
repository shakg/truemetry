import Foundation
import Testing
@testable import MeasureCore

@Suite struct LevelTests {
    let deg = Double.pi / 180

    @Test func flatFloorIsLevel() throws {
        let r = try #require(LevelReading(normal: Vec3(0, 1, 0), source: .lidar))
        #expect(r.orientation == .horizontal)
        #expect(approx(r.deviation, 0))
        #expect(r.isLevel)
        #expect(r.uphill == nil)
        #expect(r.topLeansAway == nil)
        #expect(approx(r.error, 2 * MeasurementCalculator.normalSigma(.lidar)))
    }

    @Test func ceilingNormalPointingDownIsLevel() throws {
        let r = try #require(LevelReading(normal: Vec3(0, -1, 0), source: .surface))
        #expect(r.orientation == .horizontal)
        #expect(approx(r.deviation, 0))
    }

    @Test func rampRisingAlongX() throws {
        let a = 3 * deg
        // Surface direction (cos a, sin a, 0); its upward normal leans toward -x.
        let r = try #require(LevelReading(normal: Vec3(-sin(a), cos(a), 0), source: .lidar))
        #expect(r.orientation == .horizontal)
        #expect(approx(r.deviation, a))
        #expect(approx(r.slope, tan(a)))
        #expect(!r.isLevel)
        let up = try #require(r.uphill)
        #expect(approx(up.x, 1) && approx(up.y, 0) && approx(up.z, 0))
        // Same surface seen from below gives the same uphill direction.
        let below = try #require(LevelReading(normal: Vec3(sin(a), -cos(a), 0), source: .lidar))
        #expect(approx(below.uphill!.x, 1))
    }

    @Test func plumbWall() throws {
        let r = try #require(LevelReading(normal: Vec3(0, 0, 1), source: .surface))
        #expect(r.orientation == .vertical)
        #expect(approx(r.deviation, 0))
        #expect(r.isLevel)
        #expect(r.topLeansAway == nil)
    }

    @Test func wallLeaningAway() throws {
        let a = 2 * deg
        // Viewer at +z; the wall's face tips up toward the sky, so its top leans away.
        let r = try #require(LevelReading(normal: Vec3(0, sin(a), cos(a)), source: .surface))
        #expect(r.orientation == .vertical)
        #expect(approx(r.deviation, a))
        #expect(r.topLeansAway == true)
        let toward = try #require(LevelReading(normal: Vec3(0, -sin(a), cos(a)), source: .surface))
        #expect(toward.topLeansAway == false)
    }

    @Test func smallTiltWithinErrorCountsAsLevel() throws {
        let a = 0.3 * deg  // surface error is 1°
        let r = try #require(LevelReading(normal: Vec3(sin(a), cos(a), 0), source: .surface))
        #expect(r.isLevel)
        let lidar = try #require(LevelReading(normal: Vec3(sin(0.8 * deg), cos(0.8 * deg), 0), source: .lidar))
        #expect(!lidar.isLevel)  // LiDAR error is 0.5°
    }

    @Test func fortyFiveDegreeSplit() throws {
        let a = 44 * deg
        #expect(LevelReading(normal: Vec3(sin(a), cos(a), 0), source: .lidar)?.orientation == .horizontal)
        let b = 46 * deg
        let r = try #require(LevelReading(normal: Vec3(sin(b), cos(b), 0), source: .lidar))
        #expect(r.orientation == .vertical)
        #expect(approx(r.deviation, 44 * deg))
    }

    @Test func needsNormal() {
        #expect(LevelReading(normal: .zero, source: .lidar) == nil)
        let p = ResolvedPoint(world: .zero, source: .lidar, sigma: 0.01, cameraDistance: 1)
        #expect(LevelReading(p) == nil)
    }

    @Test func fromSampleCaptureFloor() throws {
        let scene = SampleCapture.roomCorner(withDepth: false)
        let cam = scene.bundle.meta.camera!
        let p = try scene.bundle.resolver()!.resolve(pixel: cam.project(Vec3(0.5, 0, -1.5))!).get()
        let r = try #require(LevelReading(p))
        #expect(r.orientation == .horizontal)
        #expect(approx(r.deviation, 0, 1e-6))
    }
}
