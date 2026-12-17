import MeasureCore
import SwiftData
import SwiftUI
import Storage
import UIKit

/// Synthetic captures for the Simulator, previews and CI screenshots (ARKit does not
/// run in the Simulator).
@MainActor
enum SampleData {
    /// Paints the sample scene into a sensor-orientation photo.
    static func photo(_ scene: SampleCapture.Scene) -> UIImage {
        let meta = scene.bundle.meta
        let camera = meta.camera!
        let size = CGSize(width: meta.imageSize.x, height: meta.imageSize.y)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            UIColor(white: 0.93, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            func path(_ pts: [Vec2]) -> CGPath {
                let p = CGMutablePath()
                p.addLines(between: pts.map { CGPoint(x: $0.x, y: $0.y) })
                p.closeSubpath()
                return p
            }
            for face in scene.faces {
                let pts = Projection.polygon(face.world, camera: camera)
                guard pts.count >= 3 else { continue }
                cg.addPath(path(pts))
                cg.setFillColor(color(face.shade).cgColor)
                cg.fillPath()
                if face.shade == .frame {
                    // A lighter mat and a "picture" inside the frame.
                    let c = face.world.reduce(Vec3.zero, +) / Double(face.world.count)
                    for (inset, col) in [(0.9, UIColor(white: 0.96, alpha: 1)), (0.7, UIColor.systemTeal.withAlphaComponent(0.7))] {
                        let inner = face.world.map { c + ($0 - c) * inset }
                        cg.addPath(path(Projection.polygon(inner, camera: camera)))
                        cg.setFillColor(col.cgColor)
                        cg.fillPath()
                    }
                }
            }
            cg.setStrokeColor(UIColor(red: 0.45, green: 0.32, blue: 0.2, alpha: 0.6).cgColor)
            cg.setLineWidth(3)
            for (a, b) in scene.lines {
                guard let (p, q) = Projection.segment(a, b, camera: camera) else { continue }
                cg.move(to: CGPoint(x: p.x, y: p.y))
                cg.addLine(to: CGPoint(x: q.x, y: q.y))
            }
            cg.strokePath()
        }
    }

    private static func color(_ shade: SampleCapture.Shade) -> UIColor {
        switch shade {
        case .floor: UIColor(red: 0.72, green: 0.56, blue: 0.4, alpha: 1)
        case .backWall: UIColor(red: 0.9, green: 0.88, blue: 0.84, alpha: 1)
        case .leftWall: UIColor(red: 0.8, green: 0.78, blue: 0.74, alpha: 1)
        case .frame: UIColor(red: 0.25, green: 0.2, blue: 0.16, alpha: 1)
        }
    }

    /// Adds a sample capture to a project and returns it.
    @discardableResult
    static func addCapture(to project: Project, withDepth: Bool, in context: ModelContext,
                           createdAt: Date = Date()) throws -> (Capture, SampleCapture.Scene) {
        var scene = SampleCapture.roomCorner(withDepth: withDepth, createdAt: createdAt)
        let image = photo(scene)
        scene.bundle.photo = image.jpegData(compressionQuality: 0.85)
        let thumb = thumbnail(image, turns: scene.bundle.meta.displayRotation)
        return (try Store.add(scene.bundle, thumbnail: thumb, to: project, in: context), scene)
    }

    static func thumbnail(_ sensorImage: UIImage, turns: Int) -> Data? {
        guard let cg = sensorImage.cgImage else { return nil }
        let upright = UIImage(cgImage: cg, scale: 1, orientation: PhotoLoader.orientation(turns))
        let longest: CGFloat = 360
        let s = longest / max(upright.size.width, upright.size.height)
        let size = CGSize(width: upright.size.width * s, height: upright.size.height * s)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            upright.draw(in: CGRect(origin: .zero, size: size))
        }.jpegData(compressionQuality: 0.7)
    }

    /// Screenshot data: two projects with sample captures and measurements.
    static func seed(_ context: ModelContext) {
        do {
            let room = try Store.addProject(named: "Living room", in: context)
            let kitchen = try Store.addProject(named: "Kitchen", in: context)
            let (_, _) = try addCapture(to: kitchen, withDepth: false, in: context,
                                        createdAt: Date().addingTimeInterval(-86_400 * 2))
            let (capture, scene) = try addCapture(to: room, withDepth: true, in: context)
            room.updatedAt = Date()
            let bundle = try capture.bundle()
            guard let resolver = bundle.resolver(), let camera = bundle.meta.camera else { return }
            let snapper = Snapper(resolver: resolver, radius: 2)
            func resolved(_ w: Vec3) -> ResolvedPoint? {
                camera.project(w).flatMap { try? snapper.resolve(pixel: $0).get().point }
            }
            let f = scene.frameCorners
            let items: [(MeasurementKind, [Vec3], String, Int)] = [
                (.distance, [f[0], f[1]], "Frame width", 0),
                (.height, [Vec3(0.6, 0, -2.6), f[2] + Vec3(0.2, 0, 0)], "Frame bottom from floor", 5),
                (.angle, [Vec3(0.4, 0, -3), scene.roomCorner, Vec3(-1.5, 0, -2)], "Corner", 7),
            ]
            for (kind, world, label, color) in items {
                let pts = world.compactMap(resolved)
                guard pts.count == world.count,
                      let r = try? MeasurementCalculator.compute(kind, points: pts).get() else { continue }
                let m = SavedMeasurement(result: r, points: pts.map(\.world), label: label, colorIndex: color)
                context.insert(m)
                m.capture = capture
            }
            try context.save()
        } catch {
            print("Sample seed failed: \(error)")
        }
    }
}
