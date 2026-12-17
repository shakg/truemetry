import Foundation

/// Result of fitting a plane to 3D points.
public struct PlaneFit: Equatable, Sendable {
    public var plane: Plane
    /// Root mean square of point-to-plane distances over the inliers (metres).
    public var rms: Double
    /// Indices of the points used in the final least-squares fit.
    public var inliers: [Int]
    public var totalPoints: Int

    public var inlierRatio: Double { totalPoints > 0 ? Double(inliers.count) / Double(totalPoints) : 0 }
}

public enum PlaneFitter {
    /// Total least-squares plane through `points`: centroid plus the eigenvector of the
    /// smallest eigenvalue of the covariance. Nil for fewer than 3 points or collinear points.
    public static func leastSquares(_ points: [Vec3]) -> PlaneFit? {
        guard points.count >= 3 else { return nil }
        let n = Double(points.count)
        let centroid = points.reduce(Vec3.zero, +) / n
        var xx = 0.0, xy = 0.0, xz = 0.0, yy = 0.0, yz = 0.0, zz = 0.0
        for p in points {
            let d = p - centroid
            xx += d.x * d.x; xy += d.x * d.y; xz += d.x * d.z
            yy += d.y * d.y; yz += d.y * d.z; zz += d.z * d.z
        }
        let cov = Matrix3(rows: Vec3(xx, xy, xz), Vec3(xy, yy, yz), Vec3(xz, yz, zz))
        let (values, vectors) = SymmetricEigen.decompose(cov)
        // Collinear (or coincident) points: two eigenvalues near zero, no unique plane.
        let scale = max(values.z, 1e-30)
        guard values.y / scale > 1e-10 else { return nil }
        guard let plane = Plane(point: centroid, normal: vectors.c0) else { return nil }
        let rms = (values.x / n).squareRoot()
        return PlaneFit(plane: plane, rms: rms, inliers: Array(points.indices), totalPoints: points.count)
    }

    /// RANSAC on 3-point samples, then least squares on the best inlier set.
    ///
    /// - Parameters:
    ///   - threshold: inlier distance (PRD: 1 cm).
    ///   - iterations: number of random samples.
    ///   - minInliers: minimum inliers for a valid fit.
    ///   - seed: RNG seed, so results are reproducible.
    public static func ransac(
        _ points: [Vec3],
        threshold: Double = 0.01,
        iterations: Int = 100,
        minInliers: Int = 3,
        seed: UInt64 = 0x5EED
    ) -> PlaneFit? {
        guard points.count >= 3 else { return nil }
        var rng = SplitMix64(seed: seed)
        var bestInliers: [Int] = []
        var bestScore = Double.infinity

        for _ in 0..<iterations {
            let i = Int(rng.next() % UInt64(points.count))
            let j = Int(rng.next() % UInt64(points.count))
            let k = Int(rng.next() % UInt64(points.count))
            guard i != j, j != k, i != k, let plane = Plane(points[i], points[j], points[k]) else { continue }
            // MSAC score: inliers cost their squared distance, outliers cost threshold².
            var inliers: [Int] = []
            var score = 0.0
            for (idx, p) in points.enumerated() {
                let d = abs(plane.signedDistance(to: p))
                if d <= threshold {
                    inliers.append(idx)
                    score += d * d
                } else {
                    score += threshold * threshold
                }
            }
            if score < bestScore {
                bestScore = score
                bestInliers = inliers
            }
        }

        guard bestInliers.count >= max(3, minInliers),
              var fit = leastSquares(bestInliers.map { points[$0] }) else { return nil }

        // One refinement pass: re-select inliers against the least-squares plane.
        let refined = points.indices.filter { abs(fit.plane.signedDistance(to: points[$0])) <= threshold }
        if refined.count >= max(3, minInliers), let f2 = leastSquares(refined.map { points[$0] }) {
            fit = f2
            fit.inliers = refined
        } else {
            fit.inliers = bestInliers
        }
        fit.totalPoints = points.count
        return fit
    }
}

/// Small deterministic PRNG (SplitMix64), so RANSAC and tests are reproducible.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Eigen-decomposition of symmetric 3x3 matrices by cyclic Jacobi rotations.
public enum SymmetricEigen {
    /// Eigenvalues ascending, and the matching unit eigenvectors as matrix columns.
    public static func decompose(_ m: Matrix3) -> (values: Vec3, vectors: Matrix3) {
        var a = [[m[0, 0], m[1, 0], m[2, 0]], [m[0, 1], m[1, 1], m[2, 1]], [m[0, 2], m[1, 2], m[2, 2]]]
        var v: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]

        for _ in 0..<50 {
            let off = a[0][1] * a[0][1] + a[0][2] * a[0][2] + a[1][2] * a[1][2]
            let diag = a[0][0] * a[0][0] + a[1][1] * a[1][1] + a[2][2] * a[2][2]
            if off <= 1e-30 * max(diag, 1e-300) { break }
            for (p, q) in [(0, 1), (0, 2), (1, 2)] where abs(a[p][q]) > 1e-300 {
                let theta = (a[q][q] - a[p][p]) / (2 * a[p][q])
                let t = (theta >= 0 ? 1.0 : -1.0) / (abs(theta) + (theta * theta + 1).squareRoot())
                let c = 1 / (t * t + 1).squareRoot(), s = t * c
                // A' = Jᵀ A J for the rotation in the (p, q) plane.
                for k in 0..<3 {
                    let akp = a[k][p], akq = a[k][q]
                    a[k][p] = c * akp - s * akq
                    a[k][q] = s * akp + c * akq
                }
                for k in 0..<3 {
                    let apk = a[p][k], aqk = a[q][k]
                    a[p][k] = c * apk - s * aqk
                    a[q][k] = s * apk + c * aqk
                }
                for k in 0..<3 {
                    let vkp = v[k][p], vkq = v[k][q]
                    v[k][p] = c * vkp - s * vkq
                    v[k][q] = s * vkp + c * vkq
                }
            }
        }

        let order = [0, 1, 2].sorted { a[$0][$0] < a[$1][$1] }
        let values = Vec3(a[order[0]][order[0]], a[order[1]][order[1]], a[order[2]][order[2]])
        func col(_ j: Int) -> Vec3 { Vec3(v[0][j], v[1][j], v[2][j]) }
        return (values, Matrix3(columns: col(order[0]), col(order[1]), col(order[2])))
    }
}
