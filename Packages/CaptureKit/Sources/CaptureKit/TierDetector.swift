import MeasureCore
#if canImport(ARKit)
import ARKit
#endif

public enum TierDetector {
    /// Picks the capture tier from device capabilities. Simulator returns `.unsupported`.
    public static func current() -> DeviceTier {
        #if canImport(ARKit) && os(iOS)
        guard ARWorldTrackingConfiguration.isSupported else { return .unsupported }
        return ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) ? .precision : .surface
        #else
        return .unsupported
        #endif
    }
}
