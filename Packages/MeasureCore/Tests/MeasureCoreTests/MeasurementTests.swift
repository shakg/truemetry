import Foundation
import Testing
@testable import MeasureCore

@Suite struct MeasurementTests {
    func pt(_ p: Vec3, _ s: MeasurementSource = .lidar, sigma: Double = 0.005, d: Double = 1.5) -> ResolvedPoint {
        ResolvedPoint(world: p, source: s, sigma: sigma, cameraDistance: d)
    }

    @Test func distanceAndSource() throws {
        let r = try MeasurementCalculator.compute(.distance, points: [pt(.zero), pt(Vec3(0, 0, -2))]).get()
        #expect(approx(r.value, 2))
        #expect(approx(r.error, 2 * (2 * 0.005 * 0.005).squareRoot(), 1e-8))
        #expect(r.source == .lidar && !r.farWarning)
        let mixed = try MeasurementCalculator.compute(.distance, points: [pt(.zero), pt(Vec3(1, 0, 0), .surface)]).get()
        #expect(mixed.source == .surface)
    }

    @Test func heightIsVertical() throws {
        let r = try MeasurementCalculator.compute(.height, points: [pt(Vec3(0, 0, 0)), pt(Vec3(1, 2.4, -1))]).get()
        #expect(approx(r.value, 2.4))
    }

    @Test func polylineSumsSegments() throws {
        let p = [Vec3(0, 0, 0), Vec3(3, 0, 0), Vec3(3, 4, 0), Vec3(3, 4, -1)].map { pt($0) }
        #expect(approx(try MeasurementCalculator.compute(.polyline, points: p).get().value, 8))
    }

    @Test func areaOnAWall() throws {
        // 2 m x 1.5 m rectangle on a tilted wall.
        let n = Vec3(0.2, 0, 1).normalized()!, u = Vec3(0, 1, 0), v = u.cross(n)
        let o = Vec3(0, 0, -3)
        let c1: Vec3 = o + v * 2
        let c2: Vec3 = c1 + u * 1.5
        let c3: Vec3 = o + u * 1.5
        let p = [o, c1, c2, c3].map { pt($0) }
        let r = try MeasurementCalculator.compute(.area, points: p).get()
        #expect(approx(r.value, 3, 1e-12))
        #expect(r.error > 0)
        var bent = p
        bent[2].world += n * 0.3
        #expect(MeasurementCalculator.compute(.area, points: bent) == .failure(.pointsNotOnOnePlane))
    }

    @Test func angleAtMiddlePoint() throws {
        let r = try MeasurementCalculator.compute(.angle, points: [pt(Vec3(1, 0, 0)), pt(.zero), pt(Vec3(1, 1, 0))]).get()
        #expect(approx(r.value, .pi / 4, 1e-12))
    }

    @Test func refusals() {
        #expect(MeasurementCalculator.compute(.distance, points: [pt(.zero)]) == .failure(.tooFewPoints))
        #expect(MeasurementCalculator.compute(.angle, points: [pt(.zero), pt(.zero), pt(.zero), pt(.zero)]) == .failure(.tooFewPoints))
        #expect(!RefusalReason.noSurface.message.isEmpty)
    }

    @Test func farPointsWarn() throws {
        let r = try MeasurementCalculator.compute(.distance, points: [pt(.zero, d: 3.5), pt(Vec3(1, 0, 0))]).get()
        #expect(r.farWarning)
    }

    @Test func manualOverride() {
        let m = MeasurementResult.manual(kind: .distance, value: 1.234)
        #expect(m.source == .manual && m.error == 0)
    }
}
