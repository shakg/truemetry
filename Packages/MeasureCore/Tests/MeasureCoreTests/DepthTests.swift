import Foundation
import Testing
@testable import MeasureCore

@Suite struct DepthTests {
    let cam = Scene.camera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0.4, 1.0, -2.5))
    let wall = Plane(point: Vec3(0, 0, -2.5), normal: Vec3(0.1, 0, 1))!
    let floor = Plane(point: .zero, normal: Vec3(0, 1, 0))!

    @Test func bilinearIsExactOnALinearRamp() throws {
        let w = 8, h = 6
        let d = (0..<(w * h)).map { i in Float(1 + 0.1 * Double(i % w) + 0.05 * Double(i / w)) }
        let map = DepthMap(width: w, height: h, depth: d)
        // Pixel centre (x + 0.5, y + 0.5) holds sample (x, y).
        #expect(approx(try #require(map.bilinear(at: Vec2(2.5, 3.5))), 1 + 0.2 + 0.15, 1e-6))
        #expect(approx(try #require(map.bilinear(at: Vec2(3.0, 2.0))), 1 + 0.25 + 0.075, 1e-6))
        #expect(map.bilinear(at: Vec2(-1, 2)) == nil)
    }

    @Test func bilinearRefusesToBlendAcrossHoles() {
        var d = [Float](repeating: 2, count: 16)
        d[5] = 0
        let map = DepthMap(width: 4, height: 4, depth: d)
        #expect(map.bilinear(at: Vec2(1.9, 1.9)) == nil)
        #expect(map.bilinear(at: Vec2(3.5, 3.5)) == 2)
    }

    @Test func planeFitHitOnNoisyWall() throws {
        let depth = Scene.renderDepth(camera: cam, planes: [wall, floor], noise: 0.004, seed: 3)
        for px in [Vec2(960, 500), Vec2(400, 300), Vec2(1500, 600)] {
            let truth = try #require(cam.ray(throughPixel: px).intersect(wall)).point
            let hit = try DepthHitTester().hit(pixel: px, camera: cam, depth: depth).get()
            #expect(hit.method == .planeFit)
            #expect((hit.point - truth).norm < 0.005, "error \((hit.point - truth).norm)")
            #expect(hit.fitRMS < 0.006)
            let n = try #require(hit.normal)
            #expect(approx(abs(n.dot(wall.normal)), 1, 0.02))
            #expect(n.dot(cam.ray(throughPixel: px).direction) < 0)   // faces the camera
        }
    }

    @Test func floorHitIsAccurate() throws {
        let down = Scene.camera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0, 0, -1.5))
        let depth = Scene.renderDepth(camera: down, planes: [wall, floor], noise: 0.003, seed: 9)
        let px = try #require(down.project(Vec3(0.2, 0, -1.2)))
        let hit = try DepthHitTester().hit(pixel: px, camera: down, depth: depth).get()
        #expect(hit.method == .planeFit)
        #expect((hit.point - Vec3(0.2, 0, -1.2)).norm < 0.005)
    }

    @Test func roughSurfaceFallsBackToBilinear() throws {
        // 3 cm noise: no plane fits within 1.5 cm RMS.
        let depth = Scene.renderDepth(camera: cam, planes: [wall], noise: 0.03, seed: 5)
        let hit = try DepthHitTester().hit(pixel: Vec2(960, 500), camera: cam, depth: depth).get()
        #expect(hit.method == .bilinear)
        #expect(hit.normal == nil)
        #expect(hit.fitRMS > 0.015)
    }

    @Test func refusesWithoutDepth() {
        let empty = DepthMap(width: 256, height: 192, depth: [Float](repeating: 0, count: 256 * 192))
        let r = DepthHitTester().hit(pixel: Vec2(960, 720), camera: cam, depth: empty)
        #expect(r == .failure(.noValidDepth))
        let full = Scene.renderDepth(camera: cam, planes: [wall])
        #expect(DepthHitTester().hit(pixel: Vec2(-5, 720), camera: cam, depth: full) == .failure(.outsideImage))
    }

    @Test func lowConfidenceSamplesAreIgnored() throws {
        // Left half low confidence with garbage depth; window near the boundary still fits
        // from the high-confidence half.
        var depth = Scene.renderDepth(camera: cam, planes: [wall], noise: 0.002, seed: 2) { x, _ in x < 128 ? 0 : 2 }
        for y in 0..<192 { for x in 0..<128 { depth.depth[y * 256 + x] = 0.7 } }
        let px = Vec2(128 * 7.5 + 20, 500)   // just right of the boundary, in photo pixels
        let truth = try #require(cam.ray(throughPixel: px).intersect(wall)).point
        let hit = try DepthHitTester().hit(pixel: px, camera: cam, depth: depth).get()
        #expect(hit.method == .planeFit)
        #expect((hit.point - truth).norm < 0.005)
    }
}
