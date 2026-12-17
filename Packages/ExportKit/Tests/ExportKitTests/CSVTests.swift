import Foundation
import Testing
import MeasureCore
@testable import ExportKit

@Suite struct CSVTests {
    func project() -> ReportProject {
        let scene = SampleCapture.roomCorner(withDepth: true)
        let measured = MeasurementResult(kind: .distance, value: 0.8012, error: 0.006, source: .lidar)
        let frame = ReportItem(label: "Frame, \"top\"", kind: .distance, shown: .manual(kind: .distance, value: 0.8),
                               measured: measured, points: Array(scene.frameCorners.prefix(2)))
        let area = MeasurementResult(kind: .area, value: 0.48, error: 0.01, source: .lidar)
        let angle = MeasurementResult(kind: .angle, value: .pi / 2, error: 0.02, source: .surface)
        let items = [
            frame,
            ReportItem(label: "=SUM(A1)", kind: .area, shown: area, measured: area, points: scene.frameCorners),
            ReportItem(label: "", kind: .angle, shown: angle, measured: angle, points: []),
        ]
        return ReportProject(name: "Living room", captures: [
            ReportCapture(title: "Capture 1", meta: scene.bundle.meta, photo: nil, items: items),
        ])
    }

    @Test func projectCSV() {
        let csv = CSVExport.make(project(), unit: .centimetres)
        let lines = csv.components(separatedBy: "\r\n")
        #expect(lines[0] == "project,capture,label,type,value,unit,source,error")
        #expect(lines[1] == "Living room,Capture 1,\"Frame, \"\"top\"\"\",distance,80.0,cm,manual,0.0")
        #expect(lines[2] == "Living room,Capture 1,'=SUM(A1),area,0.480,m2,lidar,0.010")
        #expect(lines[3] == "Living room,Capture 1,,angle,90.0,deg,surface,1.1")
        #expect(lines.count == 5 && lines[4].isEmpty)
    }

    @Test func imperialUsesInchesAndSquareFeet() {
        let csv = CSVExport.make(project(), unit: .feetInches)
        #expect(csv.contains(",distance,31.50,in,manual,"))
        #expect(csv.contains(",area,5.17,ft2,"))
    }

    @Test func accuracyLog() throws {
        let p = project()
        let samples = AccuracyCSV.samples(p)
        #expect(samples.count == 1)
        let s = samples[0].2
        #expect(abs(s.absoluteError - 0.0012) < 1e-9)
        #expect(s.withinShownError)
        #expect(s.cameraDistance > 3 && s.cameraDistance < 5)
        let csv = AccuracyCSV.make(p).components(separatedBy: "\r\n")
        #expect(csv[0].hasPrefix("device,tier,capture"))
        #expect(csv[1].hasPrefix("Sample,precision,Capture 1,"))
        #expect(csv[1].hasSuffix(",0.8012,0.0060,0.8000,0.0012,yes"))
        #expect(AccuracyCSV.summary(p) == ["LiDAR: 1 readings, median 0.1 cm, 95th 0.1 cm, ± held 100%"])
    }

    @Test func paperDefaults() {
        #expect(PaperSize.default(for: Locale(identifier: "en_US")) == .letter)
        #expect(PaperSize.default(for: Locale(identifier: "tr_TR")) == .a4)
    }
}
