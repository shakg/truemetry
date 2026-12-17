import Foundation
import Testing
@testable import MeasureCore

@Suite struct SurfaceTests {
    let lShape = [Vec2(0, 0), Vec2(2, 0), Vec2(2, 1), Vec2(1, 1), Vec2(1, 2), Vec2(0, 2)]

    @Test func concavePolygonContains() {
        #expect(Polygon2.contains(lShape, Vec2(0.5, 1.5)))
        #expect(Polygon2.contains(lShape, Vec2(1.5, 0.5)))
        #expect(!Polygon2.contains(lShape, Vec2(1.5, 1.5)))   // the notch
        #expect(!Polygon2.contains(lShape, Vec2(-0.1, 0.5)))
        #expect(approx(Polygon2.distance(lShape, Vec2(1.5, 1.5)), 0.5))
        #expect(approx(Polygon2.signedArea(lShape), 3))
    }

    @Test func boundaryMarginIsFiveCentimetres() {
        let floor = Scene.anchor(origin: .zero, normal: Vec3(0, 1, 0), extent: Vec2(2, 2), alignment: .horizontal)
        let edgeX = floor.polygon.map(\.x).max()!
        func world(_ localX: Double) -> Vec3 { floor.transform.transformPoint(Vec3(localX, 0, 0)) }
        #expect(floor.contains(world(edgeX - 0.1), margin: 0.05))
        #expect(floor.contains(world(edgeX + 0.04), margin: 0.05))
        #expect(!floor.contains(world(edgeX + 0.06), margin: 0.05))
    }

    @Test func boundaryPolygonOverridesExtent() {
        var p = Scene.anchor(origin: .zero, normal: Vec3(0, 1, 0), extent: Vec2(10, 10), alignment: .horizontal)
        p.transform = Matrix4(rotation: .identity, translation: .zero)
        p.boundary = lShape
        #expect(p.contains(Vec3(0.5, 0, 1.5), margin: 0))
        #expect(!p.contains(Vec3(1.5, 0, 1.5), margin: 0.05))
    }

    @Test func nearestPlaneWins() throws {
        let cam = Scene.camera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0, 1.5, -3))
        let near = Scene.anchor(origin: Vec3(0, 1.5, -1), normal: Vec3(0, 0, 1), extent: Vec2(1, 1), alignment: .vertical)
        let far = Scene.anchor(origin: Vec3(0, 1.5, -3), normal: Vec3(0, 0, 1), extent: Vec2(4, 4), alignment: .vertical)
        let ray = cam.ray(throughPixel: Vec2(960, 720))
        let hit = try #require(SurfaceHitTester.hit(ray, planes: [far, near]))
        #expect(hit.planeID == near.id)
        #expect(approx(hit.point, Vec3(0, 1.5, -1)))
        #expect(approx(hit.distance, 1))
        // A ray that misses the small near plane hits the far one.
        let side = cam.ray(throughPixel: Vec2(1900, 720))
        #expect(SurfaceHitTester.hit(side, planes: [far, near])?.planeID == far.id)
        // Nothing hit when no plane contains the hit.
        #expect(SurfaceHitTester.hit(side, planes: [near]) == nil)
    }

    @Test func planeJSONRoundTrip() throws {
        let p = Scene.anchor(origin: Vec3(1, 0, 2), normal: Vec3(0, 1, 0), extent: Vec2(3, 4),
                             alignment: .horizontal, classification: "floor", boundary: lShape)
        let data = try CaptureBundleCodec.encoder().encode(p)
        let obj = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(obj.keys).isSuperset(of: ["id", "alignment", "classification", "transform", "extent", "boundary"]))
        #expect(try CaptureBundleCodec.decoder().decode(SurfacePlane.self, from: data) == p)
    }
}
