import Foundation
import SwiftData
import Testing
import MeasureCore
@testable import Storage

@MainActor
@Suite struct StoreTests {
    @Test func defaultProjectAndCaptureRoundTrip() throws {
        let container = try Store.container(inMemory: true)
        let ctx = container.mainContext
        let project = try Store.currentProject(in: ctx)
        #expect(project.name == Store.defaultProjectName)
        #expect(try Store.currentProject(in: ctx) === project)

        var scene = SampleCapture.roomCorner(withDepth: true)
        scene.bundle.photo = Data([1, 2, 3])
        let capture = try Store.add(scene.bundle, thumbnail: nil, to: project, in: ctx)
        try ctx.save()

        let back = try capture.bundle()
        #expect(back.planes == scene.bundle.planes)
        #expect(back.photo == Data([1, 2, 3]))
        #expect(back.depth?.width == 256)
        #expect(capture.tier == .precision)
        #expect(project.sortedCaptures.count == 1)
        #expect(capture.isSample)
        #expect(capture.byteSize > 256 * 192 * 2)
        #expect(try Store.bytesUsed(in: ctx) == capture.byteSize)
        #expect(try Store.countedCaptures(in: ctx) == 0)
    }

    @Test func measurementKeepsPointsSourceAndManualOverride() throws {
        // Keep the container alive: a context whose container is freed crashes.
        let container = try Store.container(inMemory: true)
        let ctx = container.mainContext
        let r = MeasurementResult(kind: .distance, value: 0.8, error: 0.02, source: .lidar)
        let m = SavedMeasurement(result: r, points: [Vec3(0, 0, 0), Vec3(0.8, 0, 0)], label: "Frame")
        ctx.insert(m)
        #expect(m.points.count == 2)
        #expect(m.shown == r)
        m.manualValue = 0.805
        #expect(m.shown.source == .manual)
        #expect(m.shown.value == 0.805)
        #expect(m.measured == r)
    }

    @Test func softDeleteAndPurge() throws {
        // Keep the container alive: a context whose container is freed crashes.
        let container = try Store.container(inMemory: true)
        let ctx = container.mainContext
        let a = try Store.addProject(named: "A", in: ctx)
        let b = try Store.addProject(named: "B", in: ctx)
        #expect(b.sortIndex == a.sortIndex + 1)
        let now = Date()
        Store.softDelete(a, now: now.addingTimeInterval(-31 * 86_400))
        Store.softDelete(b, now: now.addingTimeInterval(-29 * 86_400))
        #expect(try Store.projects(in: ctx).isEmpty)
        try Store.purge(in: ctx, now: now)
        try ctx.save()
        let left = try ctx.fetch(FetchDescriptor<Project>())
        #expect(left.map(\.name) == ["B"])
    }
}
