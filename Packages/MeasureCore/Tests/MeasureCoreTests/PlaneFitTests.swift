import Foundation
import Testing
@testable import MeasureCore

@Suite struct PlaneFitTests {
    @Test func eigenOfSymmetricMatrix() {
        var n = Scene.Noise(seed: 7)
        for _ in 0..<20 {
            let a = Vec3(n.gaussian(1), n.gaussian(1), n.gaussian(1))
            let b = Vec3(n.gaussian(1), n.gaussian(1), n.gaussian(1))
            let c = n.gaussian(1)
            let m = Matrix3(rows: Vec3(a.x, b.x, b.y), Vec3(b.x, a.y, b.z), Vec3(b.y, b.z, a.z + c))
            let (values, vectors) = SymmetricEigen.decompose(m)
            #expect(values.x <= values.y && values.y <= values.z)
            for (lambda, v) in [(values.x, vectors.c0), (values.y, vectors.c1), (values.z, vectors.c2)] {
                #expect(approx(v.norm, 1, 1e-10))
                #expect(approx(m * v, v * lambda, 1e-9))
            }
        }
        let (dv, _) = SymmetricEigen.decompose(Matrix3(rows: Vec3(3, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 2)))
        #expect(dv == Vec3(1, 2, 3))
    }

    @Test func leastSquaresExactPlane() throws {
        let plane = try #require(Plane(point: Vec3(0, 1, -2), normal: Vec3(0.2, 1, 0.3)))
        let u = plane.normal.anyPerpendicular(), v = plane.normal.cross(u)
        let pts = (0..<25).map { i in plane.point + u * Double(i % 5) * 0.1 + v * Double(i / 5) * 0.1 }
        let fit = try #require(PlaneFitter.leastSquares(pts))
        #expect(fit.rms < 1e-9)
        #expect(approx(abs(fit.plane.normal.dot(plane.normal)), 1, 1e-12))
        #expect(abs(plane.signedDistance(to: fit.plane.point)) < 1e-12)
    }

    @Test func degenerateInputs() {
        #expect(PlaneFitter.leastSquares([Vec3(0, 0, 0), Vec3(1, 0, 0)]) == nil)
        #expect(PlaneFitter.leastSquares((0..<10).map { Vec3(Double($0), 2 * Double($0), 0) }) == nil)
        #expect(PlaneFitter.ransac((0..<10).map { Vec3(Double($0), 0, 0) }) == nil)
    }

    @Test func ransacRejectsOutliers() throws {
        // 9x9 window on a tilted wall, 2 mm noise, 30% outliers up to 30 cm off.
        let truth = try #require(Plane(point: Vec3(0, 1, -2), normal: Vec3(0.3, 0.1, 1)))
        let u = truth.normal.anyPerpendicular(), v = truth.normal.cross(u)
        var n = Scene.Noise(seed: 42)
        var pts: [Vec3] = []
        for i in 0..<81 {
            let base = truth.point + u * Double(i % 9) * 0.01 + v * Double(i / 9) * 0.01
            let off = i % 10 < 3 ? 0.05 + n.uniform() * 0.25 : n.gaussian(0.002)
            pts.append(base + truth.normal * off)
        }
        let fit = try #require(PlaneFitter.ransac(pts, threshold: 0.01))
        #expect(approx(abs(fit.plane.normal.dot(truth.normal)), 1, 1e-3))
        #expect(abs(truth.signedDistance(to: fit.plane.point)) < 0.002)
        #expect(fit.rms < 0.004)
        #expect(fit.inliers.count >= 50 && fit.inliers.count <= 60)
        // Plain least squares is pulled away by the same outliers.
        let ls = try #require(PlaneFitter.leastSquares(pts))
        #expect(ls.rms > 5 * fit.rms)
        // Deterministic for a given seed.
        #expect(PlaneFitter.ransac(pts, threshold: 0.01) == fit)
    }
}
