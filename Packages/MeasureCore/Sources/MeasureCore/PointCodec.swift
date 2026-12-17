import Foundation

/// Compact storage for world points: little-endian Float64 x, y, z per point.
/// Used for `Measurement.pointsWorld` in Storage.
public enum PointCodec {
    public static func encode(_ points: [Vec3]) -> Data {
        var data = Data(capacity: points.count * 24)
        for p in points {
            for v in [p.x, p.y, p.z] {
                withUnsafeBytes(of: v.bitPattern.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    /// Nil when the data is not a whole number of points.
    public static func decode(_ data: Data) -> [Vec3]? {
        guard data.count % 24 == 0 else { return nil }
        let bytes = [UInt8](data)
        func double(at i: Int) -> Double {
            var bits: UInt64 = 0
            for k in 0..<8 { bits |= UInt64(bytes[i + k]) << (8 * UInt64(k)) }
            return Double(bitPattern: bits)
        }
        return stride(from: 0, to: bytes.count, by: 24).map {
            Vec3(double(at: $0), double(at: $0 + 8), double(at: $0 + 16))
        }
    }
}
