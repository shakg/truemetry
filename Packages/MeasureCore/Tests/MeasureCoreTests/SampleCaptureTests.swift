import Foundation
import Testing
@testable import MeasureCore

@Suite struct SampleCaptureTests {
    @Test func bundleIsPortraitAndRoundTrips() throws {
        let s = SampleCapture.roomCorner(withDepth: true)
        #expect(s.bundle.meta.displayRotation == 1)
        #expect(s.bundle.meta.tier == .precision)
        #expect(s.bundle.depth?.width == 256)
        let r = try CaptureBundleCodec.decode(files: CaptureBundleCodec.files(of: s.bundle))
        #expect(r.planes == s.bundle.planes)
        #expect(r.meta.depthSize == Vec2(256, 192))
        #expect(SampleCapture.roomCorner(withDepth: false).bundle.depth == nil)
    }

    @Test func allFacesAndFrameAreVisible() throws {
        let s = SampleCapture.roomCorner(withDepth: false)
        let cam = try #require(s.bundle.meta.camera)
        for p in s.frameCorners + [s.roomCorner] {
            let px = try #require(cam.project(p))
            #expect(cam.intrinsics.contains(pixel: px))
        }
        for f in s.faces { #expect(Projection.polygon(f.world, camera: cam).count >= 3) }
    }

    @Test func pointCodecRoundTrip() {
        let pts = [Vec3(1, -2.5, 3e-9), Vec3(.pi, 0, -0.0)]
        #expect(PointCodec.decode(PointCodec.encode(pts)) == pts)
        #expect(PointCodec.decode(Data()) == [])
        #expect(PointCodec.decode(Data([1, 2, 3])) == nil)
        #expect(PointCodec.encode(pts).count == 48)
    }
}
