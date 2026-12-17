import Foundation
import Testing
@testable import MeasureCore

@Suite struct SnapperTests {
    let scene = SampleCapture.roomCorner(withDepth: false)
    var camera: CameraModel { scene.bundle.meta.camera! }
    var snapper: Snapper { Snapper(resolver: scene.bundle.resolver()!, radius: 30) }

    @Test func findsTheRoomCorner() {
        #expect(snapper.corners.count == 1)
        #expect(approx(snapper.corners[0], scene.roomCorner, 1e-9))
    }

    @Test func snapsToCornerNearby() throws {
        let px = try #require(camera.project(scene.roomCorner)) + Vec2(12, -9)
        let s = try snapper.resolve(pixel: px).get()
        #expect(s.kind == .corner)
        #expect(approx(s.point.world, scene.roomCorner, 1e-9))
        #expect(s.point.source == .surface)
        let plain = ErrorModel.surface.sigma(cameraDistance: s.point.cameraDistance)
        #expect(approx(s.point.sigma, plain * Snapper.cornerSigmaScale))
    }

    @Test func snapsToEdgeBetweenFloorAndWall() throws {
        let onEdge = Vec3(0.5, 0, -3)
        let px = try #require(camera.project(onEdge)) + Vec2(-15, 0)
        let s = try snapper.resolve(pixel: px).get()
        #expect(s.kind == .edge)
        #expect(abs(s.point.world.y) < 1e-6)
        #expect(abs(s.point.world.z + 3) < 1e-6)
        #expect(abs(s.point.world.x - 0.5) < 0.05)
    }

    @Test func plainHitAwayFromEdges() throws {
        let p = Vec3(0.6, 1.3, -3)
        let s = try snapper.resolve(pixel: camera.project(p)!).get()
        #expect(s.kind == .none)
        #expect(approx(s.point.world, p, 1e-6))
    }

    @Test func existingPointWinsOverCorner() throws {
        let near = Vec3(-1.4, 0.05, -2.95)
        let existing = ResolvedPoint(world: near, source: .surface, sigma: 0.01, cameraDistance: 3)
        let px = try #require(camera.project(scene.roomCorner))
        let s = try snapper.resolve(pixel: px, existing: [existing]).get()
        #expect(s.kind == .point)
        #expect(s.point == existing)
    }

    @Test func refusesOutsideAndOffSurfaces() {
        #expect(snapper.resolve(pixel: Vec2(-5, 10)).failure == .outsideImage)
        // Above the walls' 2.5 m top: nothing saved there.
        let px = camera.project(Vec3(0.3, 3.5, -3))
        if let px, camera.intrinsics.contains(pixel: px) {
            #expect(snapper.resolve(pixel: px).failure == .noSurface)
        }
    }

    @Test func frameWidthMeasuresTrue() throws {
        for withDepth in [false, true] {
            let s = SampleCapture.roomCorner(withDepth: withDepth)
            let snap = Snapper(resolver: s.bundle.resolver()!, radius: 1)
            let pts = try s.frameCorners.prefix(2).map { try snap.resolve(pixel: s.bundle.meta.camera!.project($0)!).get().point }
            let r = try MeasurementCalculator.compute(.distance, points: pts).get()
            #expect(abs(r.value - SampleCapture.frameWidth) < (withDepth ? 0.01 : 0.002))
            #expect(r.source == (withDepth ? .lidar : .surface))
            #expect(r.error > 0)
        }
    }
}

extension Result {
    var failure: Failure? { if case .failure(let e) = self { e } else { nil } }
}
