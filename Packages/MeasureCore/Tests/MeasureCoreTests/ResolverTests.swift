import Foundation
import Testing
@testable import MeasureCore

/// End-to-end: synthetic room, taps on the photo, measurement with ±.
@Suite struct ResolverTests {
    let cam = Scene.camera(at: Vec3(0.2, 1.4, 0.5), lookingAt: Vec3(-0.3, 0.6, -2.5))
    let floorAnchor = Scene.anchor(origin: Vec3(0, 0, -1), normal: Vec3(0, 1, 0), extent: Vec2(6, 6),
                                   alignment: .horizontal, classification: "floor")
    let wallAnchor = Scene.anchor(origin: Vec3(0, 1.2, -2.5), normal: Vec3(0, 0, 1), extent: Vec2(2.4, 6),
                                  alignment: .vertical, classification: "wall")

    @Test func surfaceModeResolvesExactly() throws {
        let r = PointResolver(camera: cam, planes: [floorAnchor, wallAnchor])
        for truth in [Vec3(0.1, 0, -1.5), Vec3(-0.6, 1.1, -2.5)] {
            let px = try #require(cam.project(truth))
            let p = try r.resolve(pixel: px).get()
            #expect(p.source == .surface)
            #expect(approx(p.world, truth, 1e-6))
            #expect(p.sigma > 0)
        }
        // A floor tap with only the wall saved: the ray hits no saved surface.
        let wallOnly = PointResolver(camera: cam, planes: [wallAnchor])
        #expect(wallOnly.resolve(pixel: try #require(cam.project(Vec3(0.1, 0, -1.5)))) == .failure(.noSurface))
        #expect(r.resolve(pixel: Vec2(-1, -1)) == .failure(.outsideImage))
    }

    @Test func precisionModeMeasuresWithinTarget() throws {
        let depth = Scene.renderDepth(camera: cam, planes: [floorAnchor.plane, wallAnchor.plane], noise: 0.004, seed: 11)
        let r = PointResolver(camera: cam, planes: [], depth: depth)
        let a = Vec3(-0.8, 0.9, -2.5), b = Vec3(0.2, 1.6, -2.5)
        let pa = try r.resolve(pixel: try #require(cam.project(a))).get()
        let pb = try r.resolve(pixel: try #require(cam.project(b))).get()
        #expect(pa.source == .lidar && pb.source == .lidar)
        let m = try MeasurementCalculator.compute(.distance, points: [pa, pb]).get()
        let truth = (b - a).norm
        #expect(m.source == .lidar)
        #expect(abs(m.value - truth) < 0.01)
        #expect(abs(m.value - truth) <= m.error, "± must contain the true value")
    }

    @Test func precisionModeFallsBackToSurfaces() throws {
        // Depth only covers the floor; a wall tap falls back to the saved wall plane.
        let depth = Scene.renderDepth(camera: cam, planes: [floorAnchor.plane])
        let r = PointResolver(camera: cam, planes: [wallAnchor], depth: depth)
        let truth = Vec3(-0.5, 1.8, -2.5)
        let p = try r.resolve(pixel: try #require(cam.project(truth))).get()
        #expect(p.source == .surface)
        #expect(approx(p.world, truth, 1e-6))
        let emptyR = PointResolver(camera: cam, planes: [], depth: depth)
        #expect(emptyR.resolve(pixel: try #require(cam.project(truth))) == .failure(.noDepth))
    }

    @Test func edgeBetweenSavedSurfaces() throws {
        let r = PointResolver(camera: cam, planes: [floorAnchor, wallAnchor])
        let e = try #require(r.edge(between: floorAnchor.id, and: wallAnchor.id))
        #expect(e.distance(to: Vec3(0.7, 0, -2.5)) < 1e-9)
    }

    @Test func bundleResolverUsesSavedData() throws {
        let meta = CaptureMeta(deviceModel: "test", tier: .surface, createdAt: Date(), imageSize: Scene.photoSize,
                               intrinsics: Scene.intrinsics.matrix, cameraTransform: cam.cameraToWorld, trackingState: "normal")
        let r = try #require(CaptureBundle(meta: meta, planes: [floorAnchor]).resolver())
        let truth = Vec3(0.3, 0, -2)
        #expect(approx(try r.resolve(pixel: try #require(cam.project(truth))).get().world, truth, 1e-6))
    }
}
