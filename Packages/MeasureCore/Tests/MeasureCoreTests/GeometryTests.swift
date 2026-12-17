import Foundation
import Testing
@testable import MeasureCore

@Suite struct GeometryTests {
    @Test func vectorOps() {
        let a = Vec3(1, 0, 0), b = Vec3(0, 1, 0)
        #expect(a.cross(b) == Vec3(0, 0, 1))
        #expect(a.dot(b) == 0)
        #expect(approx(Vec3(3, 4, 0).norm, 5))
        #expect(Vec3.zero.normalized() == nil)
        let p = Vec3(0.3, -2, 5).anyPerpendicular()
        #expect(approx(p.norm, 1) && approx(p.dot(Vec3(0.3, -2, 5)), 0))
    }

    @Test func matrix3InverseAndProduct() throws {
        let m = Matrix3(rows: Vec3(2, 0, 1), Vec3(1, 3, 0), Vec3(0, 1, 4))
        let inv = try #require(m.inverse)
        let id = m * inv
        for (c, e) in [(id.c0, Vec3(1, 0, 0)), (id.c1, Vec3(0, 1, 0)), (id.c2, Vec3(0, 0, 1))] {
            #expect(approx(c, e, 1e-12))
        }
        #expect(Matrix3(rows: Vec3(1, 2, 3), Vec3(2, 4, 6), Vec3(0, 1, 0)).inverse == nil)
        #expect(m.transpose.transpose == m)
    }

    @Test func rigidTransformRoundTrip() throws {
        let t = Matrix4(axis: Vec3(1, 2, 3), angle: 0.7, translation: Vec3(4, -1, 2))
        let inv = try #require(t.inverse)
        let p = Vec3(0.5, 1.5, -2)
        #expect(approx(inv.transformPoint(t.transformPoint(p)), p, 1e-12))
        #expect(approx((t * inv).translation, .zero, 1e-12))
        // Rotation preserves length.
        #expect(approx(t.transformDirection(Vec3(0, 0, 2)).norm, 2, 1e-12))
    }

    @Test func matrixCodableIsColumnMajor() throws {
        let t = Matrix4(rotation: .identity, translation: Vec3(1, 2, 3))
        let json = try JSONEncoder().encode(t)
        let arrays = try JSONDecoder().decode([[Double]].self, from: json)
        #expect(arrays[3] == [1, 2, 3, 1])
        #expect(try JSONDecoder().decode(Matrix4.self, from: json) == t)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Matrix3.self, from: Data("[[1,2]]".utf8)) }
    }

    @Test func rayPlaneIntersection() throws {
        let floor = try #require(Plane(point: .zero, normal: Vec3(0, 1, 0)))
        let down = try #require(Ray(origin: Vec3(1, 2, 3), direction: Vec3(0, -1, -1)))
        let hit = try #require(down.intersect(floor))
        #expect(approx(hit.point, Vec3(1, 0, 1)))
        #expect(approx(hit.t, 2 * 2.0.squareRoot()))
        // Parallel and behind.
        #expect(Ray(origin: Vec3(0, 1, 0), direction: Vec3(1, 0, 0))!.intersect(floor) == nil)
        #expect(Ray(origin: Vec3(0, 1, 0), direction: Vec3(0, 1, 0))!.intersect(floor) == nil)
    }

    @Test func planeHelpers() throws {
        let p = try #require(Plane(Vec3(0, 0, 0), Vec3(1, 0, 0), Vec3(0, 0, -1)))
        #expect(approx(p.normal, Vec3(0, 1, 0)))
        #expect(approx(p.signedDistance(to: Vec3(5, 2, 1)), 2))
        #expect(approx(p.project(Vec3(5, 2, 1)), Vec3(5, 0, 1)))
        #expect(Plane(Vec3(0, 0, 0), Vec3(1, 1, 1), Vec3(2, 2, 2)) == nil)
        let wall = try #require(Plane(point: .zero, normal: Vec3(0, 0, 1)))
        #expect(approx(p.angle(to: wall), .pi / 2))
        #expect(approx(p.angle(to: p.flipped), 0))
    }

    @Test func rayClosestPointOnLine() throws {
        let line = try #require(Line3(point: Vec3(0, 0, -2), direction: Vec3(1, 0, 0)))
        let ray = try #require(Ray(origin: Vec3(0.5, 1, 0), direction: Vec3(0, -1, -2)))
        let p = try #require(ray.closestPoint(on: line))
        #expect(approx(p, Vec3(0.5, 0, -2), 1e-12))
        #expect(Ray(origin: .zero, direction: Vec3(1, 0, 0))!.closestPoint(on: line) == nil)
        #expect(approx(line.distance(to: Vec3(3, 1, -2)), 1))
    }

    @Test func distanceBetweenPoints() {
        #expect(approx(MeasureCore.distance(Vec3(0, 0, 0), Vec3(3, 4, 0)), 5, 1e-12))
    }

    @Test func sourceRawValuesAreStable() {
        #expect(MeasurementSource.allCases.map(\.rawValue) == ["surface", "lidar", "manual"])
    }
}
