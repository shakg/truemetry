import Foundation
import simd

/// Where a measured value comes from. Every measurement carries one.
public enum MeasurementSource: String, Codable, Sendable, CaseIterable {
    case surface
    case lidar
    case manual
}

/// Capture tier, chosen at runtime from device capabilities.
public enum DeviceTier: String, Codable, Sendable {
    /// Plane detection only (all ARKit devices).
    case surface
    /// LiDAR scene depth available.
    case precision
    /// ARKit world tracking not available (e.g. Simulator).
    case unsupported
}

public enum MeasureCore {
    public static let version = "0.1.0"

    /// Euclidean distance between two world points, in metres.
    public static func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        simd_distance(a, b)
    }
}
