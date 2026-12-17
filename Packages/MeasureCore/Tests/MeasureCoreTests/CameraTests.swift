import Foundation
import Testing
@testable import MeasureCore

@Suite struct CameraTests {
    @Test func arkitMatrixLayout() {
        // ARKit: column-major, fx at [0][0], fy at [1][1], principal point in column 2.
        let m = Matrix3(columns: Vec3(1500, 0, 0), Vec3(0, 1490, 0), Vec3(955, 721, 1))
        let k = CameraIntrinsics(matrix: m, imageSize: Scene.photoSize)
        #expect(k.fx == 1500 && k.fy == 1490 && k.cx == 955 && k.cy == 721)
        #expect(k.matrix == m)
    }

    @Test func principalPointLooksForward() {
        let cam = Scene.camera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0, 1.5, -3))
        let ray = cam.ray(throughPixel: Vec2(960, 720))
        #expect(approx(ray.direction, Vec3(0, 0, -1), 1e-12))
        #expect(approx(ray.origin, Vec3(0, 1.5, 0)))
    }

    @Test func pixelAxesMatchARKit() {
        // Identity pose: pixel right of centre goes +x, pixel below centre goes -y.
        let cam = CameraModel(intrinsics: Scene.intrinsics, cameraToWorld: .identity)!
        #expect(cam.ray(throughPixel: Vec2(1500, 720)).direction.x > 0)
        #expect(cam.ray(throughPixel: Vec2(960, 1300)).direction.y < 0)
    }

    @Test func projectUnprojectRoundTrip() throws {
        let cam = Scene.camera(at: Vec3(0.3, 1.4, 0.2), lookingAt: Vec3(-0.5, 0.2, -2.5))
        for px in [Vec2(10, 10), Vec2(960, 720), Vec2(1800, 1300), Vec2(400.25, 1111.5)] {
            let ray = cam.ray(throughPixel: px)
            let world = ray.point(at: 2.7)
            let back = try #require(cam.project(world))
            #expect(approx(back, px, 1e-7))
            let z = cam.zDepth(of: world)
            #expect(approx(cam.unproject(pixel: px, zDepth: z), world, 1e-9))
        }
        // Behind the camera.
        #expect(cam.project(cam.position - cam.ray(throughPixel: Vec2(960, 720)).direction) == nil)
    }

    @Test func scaledIntrinsicsKeepFieldOfView() {
        let k = Scene.intrinsics.scaled(to: Vec2(256, 192))
        #expect(approx(k.fx, 200) && approx(k.cx, 128) && approx(k.cy, 96))
        let a = Scene.intrinsics.cameraDirection(pixel: Vec2(1920, 0))
        let b = k.cameraDirection(pixel: Vec2(256, 0))
        #expect(approx(a, b, 1e-12))
    }

    @Test func containsPixel() {
        #expect(Scene.intrinsics.contains(pixel: Vec2(0, 0)))
        #expect(!Scene.intrinsics.contains(pixel: Vec2(-1, 10)))
        #expect(!Scene.intrinsics.contains(pixel: Vec2(10, 1441)))
    }
}
