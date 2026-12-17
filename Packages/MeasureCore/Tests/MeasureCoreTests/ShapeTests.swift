import Foundation
import Testing
@testable import MeasureCore

@Suite struct ShapeTests {
    func pt(_ p: Vec3, sigma: Double = 0.005) -> ResolvedPoint {
        ResolvedPoint(world: p, source: .lidar, sigma: sigma, cameraDistance: 1.5)
    }

    @Test func circumcircleOnATiltedPlane() throws {
        // Circle of radius 0.4 around (1, 0.7, -2) on a tilted table top.
        let n = Vec3(0.1, 1, 0.2).normalized()!
        let e1 = n.anyPerpendicular(), e2 = n.cross(e1)
        let c = Vec3(1, 0.7, -2)
        let rim = [0.3, 2.1, 4.4].map { t in c + (e1 * cos(t) + e2 * sin(t)) * 0.4 }
        let circle = try #require(Circle3D(through: rim[0], rim[1], rim[2]))
        #expect(approx(circle.center, c, 1e-12))
        #expect(approx(circle.radius, 0.4, 1e-12))
        #expect(approx(abs(circle.normal.dot(n)), 1, 1e-12))
        for p in circle.outline(segments: 16) {
            #expect(approx((p - c).norm, 0.4, 1e-12))
            #expect(approx((p - c).dot(n), 0, 1e-12))
        }
        let start = circle.outline(segments: 8, start: rim[1])[0]
        #expect(approx(start, rim[1], 1e-12))
    }

    @Test func collinearPointsHaveNoCircle() {
        #expect(Circle3D(through: .zero, Vec3(1, 0, 0), Vec3(2, 0, 0)) == nil)
        #expect(Circle3D(through: .zero, Vec3(1, 0, 0), Vec3(2, 1e-9, 0)) == nil)
        #expect(Circle3D(through: .zero, .zero, Vec3(1, 1, 0)) == nil)
    }

    @Test func circleMeasuresDiameter() throws {
        let rim = [Vec3(0.5, 0, 0), Vec3(0, 0, -0.5), Vec3(-0.5, 0, 0)].map { pt($0) }
        let r = try MeasurementCalculator.compute(.circle, points: rim).get()
        #expect(r.kind == .circle)
        #expect(approx(r.value, 1, 1e-12))
        #expect(r.error > 0 && r.error < 0.05)
        #expect(MeasurementKind.circle.isLength && MeasurementKind.circle.fixedPointCount == 3)
        let line = [Vec3(0, 0, 0), Vec3(1, 0, 0), Vec3(2, 0, 0)].map { pt($0) }
        #expect(MeasurementCalculator.compute(.circle, points: line) == .failure(.pointsInLine))
        #expect(MeasurementCalculator.compute(.circle, points: Array(rim.prefix(2))) == .failure(.tooFewPoints))
        #expect(UnitFormatter.result(r, unit: .centimetres).hasPrefix("⌀ 100.0 cm"))
    }

    @Test func fixedPointCountsMatchCalculator() {
        for kind in MeasurementKind.allCases {
            if let n = kind.fixedPointCount { #expect(n == kind.minPoints) }
        }
        #expect(MeasurementKind.area.fixedPointCount == nil && MeasurementKind.polyline.fixedPointCount == nil)
    }

    @Test func shapes() throws {
        let h = try #require(MeasurementShape.make(.height, points: [Vec3(0, 0, 0), Vec3(1, 2, -1)]))
        #expect(h.path == [Vec3(0, 0, 0), Vec3(0, 2, 0)])
        #expect(h.guide == [Vec3(0, 2, 0), Vec3(1, 2, -1)])
        let a = try #require(MeasurementShape.make(.area, points: [Vec3(0, 0, 0), Vec3(2, 0, 0), Vec3(2, 0, -2), Vec3(0, 0, -2)]))
        #expect(a.closed && a.filled && approx(a.labelAnchor, Vec3(1, 0, -1)))
        let c = try #require(MeasurementShape.make(.circle, points: [Vec3(1, 0, 0), Vec3(0, 0, -1), Vec3(-1, 0, 0)]))
        #expect(c.closed && c.path.count == 64 && approx(c.labelAnchor, .zero, 1e-12))
        #expect(approx(c.guide[1], Vec3(-1, 0, 0), 1e-12))
        let d = try #require(MeasurementShape.make(.distance, points: [Vec3(0, 0, 0), Vec3(2, 0, 0)]))
        #expect(!d.closed && approx(d.labelAnchor, Vec3(1, 0, 0)))
        #expect(MeasurementShape.make(.distance, points: []) == nil)
        // In-progress circle with 2 points draws as a line.
        #expect(MeasurementShape.make(.circle, points: [Vec3(0, 0, 0), Vec3(1, 0, 0)])?.closed == false)
    }

    @Test func viewportZoomKeepsAnchorStill() {
        let v = Viewport(contentSize: Vec2(1440, 1920), containerSize: Vec2(390, 600))
        #expect(approx(v.fitScale, 390.0 / 1440))
        let anchor = Vec2(100, 450)
        let under = v.toContent(anchor)
        let z = v.zoomed(by: 3, anchor: anchor)
        #expect(approx(z.zoom, 3))
        #expect(approx(z.toScreen(under), anchor, 1e-9))
        // Zoom is limited to 1...maxZoom; the anchor still holds at the limit.
        let big = z.zoomed(by: 100, anchor: Vec2(300, 100))
        #expect(approx(big.zoom, 10))
        #expect(approx(big.toScreen(z.toContent(Vec2(300, 100))), Vec2(300, 100), 1e-9))
        #expect(approx(v.zoomed(by: 0.1, anchor: anchor).zoom, 1))
    }

    @Test func viewportPanAndClamp() {
        let v = Viewport(contentSize: Vec2(1000, 1000), containerSize: Vec2(500, 500))
        // At zoom 1 the picture fits exactly, so it can't move.
        #expect(v.panned(by: Vec2(80, -40)).clamped().offset == .zero)
        let z = Viewport(contentSize: v.contentSize, containerSize: v.containerSize, zoom: 2)
        let p = z.panned(by: Vec2(80, -40))
        #expect(p.offset == Vec2(80, -40))
        #expect(p.clamped().offset == Vec2(80, -40))
        // 1000 px wide at zoom 2 is 1000 pt on a 500 pt container: at most 250 each way.
        #expect(z.panned(by: Vec2(900, -900)).clamped().offset == Vec2(250, -250))
        #expect(approx(v.toContent(v.toScreen(Vec2(123, 456))), Vec2(123, 456)))
    }
}
