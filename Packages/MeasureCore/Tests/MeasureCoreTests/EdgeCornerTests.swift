import Foundation
import Testing
@testable import MeasureCore

@Suite struct EdgeCornerTests {
    let floor = Plane(point: Vec3(0, 0, 0), normal: Vec3(0, 1, 0))!
    let back = Plane(point: Vec3(0, 0, -3), normal: Vec3(0, 0, 1))!
    let side = Plane(point: Vec3(-2, 0, 0), normal: Vec3(1, 0, 0))!

    @Test func edgeOfWallAndFloor() throws {
        let e = try #require(EdgeCornerSolver.edge(floor, back))
        #expect(approx(abs(e.direction.x), 1, 1e-12))
        #expect(approx(e.point.y, 0, 1e-12) && approx(e.point.z, -3, 1e-12))
        #expect(EdgeCornerSolver.edge(floor, Plane(point: Vec3(0, 1, 0), normal: Vec3(0.01, 1, 0))!) == nil)
    }

    @Test func edgeOfObliquePlanes() throws {
        let a = try #require(Plane(point: Vec3(1, 2, 3), normal: Vec3(1, 2, 0.5)))
        let b = try #require(Plane(point: Vec3(-1, 0, 2), normal: Vec3(-0.3, 1, 2)))
        let e = try #require(EdgeCornerSolver.edge(a, b))
        for t in [-2.0, 0, 3.5] {
            let p = e.point + e.direction * t
            #expect(abs(a.signedDistance(to: p)) < 1e-9 && abs(b.signedDistance(to: p)) < 1e-9)
        }
    }

    @Test func cornerOfThreePlanes() throws {
        let c = try #require(EdgeCornerSolver.corner(floor, back, side))
        #expect(approx(c, Vec3(-2, 0, -3), 1e-12))
        // A tilted set.
        let a = try #require(Plane(point: Vec3(0.1, 0, 0), normal: Vec3(1, 0.1, 0)))
        let b = try #require(Plane(point: Vec3(0, 0.2, 0), normal: Vec3(0.05, 1, 0.1)))
        let d = try #require(Plane(point: Vec3(0, 0, -1), normal: Vec3(0, -0.1, 1)))
        let p = try #require(EdgeCornerSolver.corner(a, b, d))
        for pl in [a, b, d] { #expect(abs(pl.signedDistance(to: p)) < 1e-9) }
        // Three planes through one line have no corner.
        let tilted = try #require(Plane(point: Vec3(0, 0, -3), normal: Vec3(0, 1, 1)))
        #expect(EdgeCornerSolver.corner(floor, back, tilted) == nil)
    }

    @Test func snapTapToEdge() throws {
        let cam = Scene.camera(at: Vec3(0.5, 1.5, 0), lookingAt: Vec3(0, 0, -3))
        let e = try #require(EdgeCornerSolver.edge(floor, back))
        let target = Vec3(0.3, 0, -3)
        // Tap 10 px off the true edge pixel.
        let px = try #require(cam.project(target)) + Vec2(0, 10)
        let p = try #require(EdgeCornerSolver.snap(cam.ray(throughPixel: px), to: e))
        #expect(e.distance(to: p) < 1e-9)
        #expect((p - target).norm < 0.02)
    }

    @Test func dihedralAngles() throws {
        #expect(approx(EdgeCornerSolver.dihedralAngle(floor, back), .pi / 2))
        let pitch = try #require(Plane(point: .zero, normal: Vec3(0, cos(0.5), sin(0.5))))
        #expect(approx(EdgeCornerSolver.dihedralAngle(floor, pitch), .pi - 0.5, 1e-12))
    }
}
