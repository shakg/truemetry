import Foundation
import Testing
@testable import MeasureCore

@Suite struct DisplayTests {
    let size = Vec2(1920, 1440)

    @Test func quarterTurnMapsCorners() {
        let r = DisplayRotation(quarterTurns: 1, sensorSize: size)
        #expect(r.displaySize == Vec2(1440, 1920))
        // Clockwise: sensor top-left goes to display top-right, top-right to bottom-right.
        #expect(r.toDisplay(Vec2(0, 0)) == Vec2(1440, 0))
        #expect(r.toDisplay(Vec2(1920, 0)) == Vec2(1440, 1920))
        #expect(r.toDisplay(Vec2(0, 1440)) == Vec2(0, 0))
    }

    @Test func roundTripsForAllTurns() {
        for turns in -1...4 {
            let r = DisplayRotation(quarterTurns: turns, sensorSize: size)
            for p in [Vec2(0, 0), Vec2(100, 1300), Vec2(1919.5, 0.25), Vec2(960, 720)] {
                #expect(approx(r.toSensor(r.toDisplay(p)), p))
            }
        }
        #expect(DisplayRotation(quarterTurns: 2, sensorSize: size).toDisplay(Vec2(10, 20)) == Vec2(1910, 1420))
        #expect(DisplayRotation(quarterTurns: -1, sensorSize: size).quarterTurns == 3)
    }

    @Test func portraitCameraShowsWorldUpAsDisplayUp() {
        let cam = SampleCapture.portraitCamera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0, 1.5, -2))
        let r = DisplayRotation(quarterTurns: 1, sensorSize: cam.intrinsics.imageSize)
        let high = r.toDisplay(cam.project(Vec3(0, 2, -2))!)
        let low = r.toDisplay(cam.project(Vec3(0, 1, -2))!)
        let right = r.toDisplay(cam.project(Vec3(0.5, 1.5, -2))!)
        let centre = r.toDisplay(cam.project(Vec3(0, 1.5, -2))!)
        #expect(high.y < low.y)
        #expect(approx(high.x, low.x, 1e-6))
        #expect(right.x > centre.x)
        #expect(approx(centre, r.displaySize / 2, 1e-6))
    }

    @Test func clipsPolygonBehindCamera() {
        let cam = Scene.camera(at: Vec3(0, 1.5, 0), lookingAt: Vec3(0, 1.5, -2))
        // Floor square that extends behind the camera.
        let floor = [Vec3(-1, 0, 1), Vec3(1, 0, 1), Vec3(1, 0, -3), Vec3(-1, 0, -3)]
        let poly = Projection.polygon(floor, camera: cam)
        #expect(poly.count == 4)
        #expect(poly.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        // Far corners project normally.
        #expect(poly.contains { approx($0, cam.project(Vec3(1, 0, -3))!, 1e-6) })
        #expect(Projection.polygon([Vec3(0, 0, 1), Vec3(1, 0, 1), Vec3(1, 1, 1)], camera: cam).isEmpty)

        let seg = Projection.segment(Vec3(0, 0, 2), Vec3(0, 0, -3), camera: cam)
        #expect(seg != nil)
        #expect(approx(seg!.1, cam.project(Vec3(0, 0, -3))!, 1e-6))
        #expect(Projection.segment(Vec3(0, 0, 2), Vec3(0, 0, 1), camera: cam) == nil)
    }
}
