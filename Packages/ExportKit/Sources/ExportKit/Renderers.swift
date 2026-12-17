#if canImport(UIKit)
import MeasureCore
import UIKit

/// Shared annotation colours (ANN-1); the app's palette reads these too.
public enum AnnotationStyle {
    public static let colors: [UIColor] = [.systemYellow, .systemOrange, .systemRed, .systemPink,
                                           .systemPurple, .systemBlue, .systemTeal, .systemGreen]
    /// Line widths for the 3 thickness presets, in points at a 1000 px wide image.
    public static let lineWidths: [CGFloat] = [2, 3.5, 5]

    public static func color(_ i: Int) -> UIColor { colors[((i % colors.count) + colors.count) % colors.count] }
    public static func lineWidth(_ i: Int) -> CGFloat { lineWidths[min(max(i, 0), lineWidths.count - 1)] }
}

/// Decodes a capture photo and turns it upright.
public enum PhotoDecoder {
    public static func upright(_ data: Data, quarterTurns: Int) -> UIImage? {
        guard let cg = UIImage(data: data)?.cgImage else { return nil }
        let o: [UIImage.Orientation] = [.up, .right, .down, .left]
        return UIImage(cgImage: cg, scale: 1, orientation: o[((quarterTurns % 4) + 4) % 4])
    }
}

/// Draws measurements over an upright photo in a CGContext.
@MainActor
enum AnnotationDrawer {
    /// - Parameters:
    ///   - rect: where the upright photo is drawn.
    static func draw(_ capture: ReportCapture, in rect: CGRect, unit: LengthUnit, context cg: CGContext) {
        guard let camera = capture.meta.camera else { return }
        let display = capture.meta.display
        let ds = display.displaySize
        let s = rect.width / ds.x
        let k = max(rect.width, rect.height) / 1000     // scale styles with the output size
        func screen(_ w: Vec3) -> CGPoint? {
            camera.project(w).map { display.toDisplay($0) }.map { CGPoint(x: rect.minX + $0.x * s, y: rect.minY + $0.y * s) }
        }

        cg.saveGState()
        cg.clip(to: rect)
        for (i, item) in capture.items.enumerated() {
            guard let shape = MeasurementShape.make(item.kind, points: item.points),
                  item.points.allSatisfy({ screen($0) != nil }) else { continue }
            let pts = shape.path.compactMap(screen)
            guard !pts.isEmpty else { continue }
            let color = AnnotationStyle.color(item.colorIndex)
            let path = CGMutablePath()
            path.addLines(between: pts)
            if shape.closed, pts.count >= 3 {
                path.closeSubpath()
                if shape.filled {
                    cg.addPath(path)
                    cg.setFillColor(color.withAlphaComponent(0.2).cgColor)
                    cg.fillPath()
                }
            }
            if shape.guide.count == 2, let a = screen(shape.guide[0]), let b = screen(shape.guide[1]) {
                cg.setLineDash(phase: 0, lengths: [5 * k, 5 * k])
                cg.setStrokeColor(color.withAlphaComponent(0.8).cgColor)
                cg.setLineWidth(1.5 * k)
                cg.strokeLineSegments(between: [a, b])
            }
            let w = AnnotationStyle.lineWidth(item.lineWidthIndex) * k
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            if item.kind == .surfaceAngle { cg.setLineDash(phase: 0, lengths: [8 * k, 6 * k]) } else { cg.setLineDash(phase: 0, lengths: []) }
            cg.addPath(path)
            cg.setStrokeColor(UIColor.black.withAlphaComponent(0.35).cgColor)
            cg.setLineWidth(w + 2 * k)
            cg.strokePath()
            cg.addPath(path)
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(w)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
            for p in item.points.compactMap(screen) {
                let r = 4 * k
                cg.setFillColor(color.cgColor)
                cg.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            }
            let anchor = screen(shape.labelAnchor) ?? pts[0]
            let at = switch item.kind {
            case .area, .circle: anchor
            case .angle: CGPoint(x: anchor.x, y: anchor.y - 16 * k * 1.6)
            default: CGPoint(x: anchor.x, y: anchor.y - 16 * k)
            }
            badge("\(i + 1)", at: at, color: color, fontSize: 13 * k, in: rect)
        }
        for note in capture.notes {
            guard let w = note.point, let p = screen(w) else { continue }
            badge(note.text, at: CGPoint(x: p.x, y: p.y - 14 * k), color: .white, fontSize: 12 * k, in: rect)
        }
        cg.restoreGState()
    }

    /// Rounded label with a coloured outline, kept inside `bounds`.
    static func badge(_ text: String, at p: CGPoint, color: UIColor, fontSize: CGFloat, in bounds: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
                                                    .foregroundColor: UIColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        let pad = fontSize * 0.5
        var r = CGRect(x: p.x - size.width / 2 - pad, y: p.y - size.height / 2 - pad / 2,
                       width: size.width + 2 * pad, height: size.height + pad)
        r.origin.x = min(max(r.minX, bounds.minX), bounds.maxX - r.width)
        r.origin.y = min(max(r.minY, bounds.minY), bounds.maxY - r.height)
        let shape = UIBezierPath(roundedRect: r, cornerRadius: r.height / 2)
        UIColor.black.withAlphaComponent(0.7).setFill()
        shape.fill()
        color.setStroke()
        shape.lineWidth = max(1, fontSize / 10)
        shape.stroke()
        (text as NSString).draw(at: CGPoint(x: r.minX + pad, y: r.minY + pad / 2), withAttributes: attrs)
    }
}

/// Measurement table: number, name, value with ±, source.
@MainActor
enum TableDrawer {
    static func rowHeight(_ fontSize: CGFloat) -> CGFloat { fontSize * 1.9 }

    static func height(rows: Int, fontSize: CGFloat) -> CGFloat { rowHeight(fontSize) * CGFloat(rows + 1) }

    static func draw(_ items: [ReportItem], unit: LengthUnit, in rect: CGRect, fontSize: CGFloat,
                     firstNumber: Int = 1, captureTitles: [String]? = nil) {
        let rh = rowHeight(fontSize)
        let head: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
                                                   .foregroundColor: UIColor.darkGray]
        let body: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular),
                                                   .foregroundColor: UIColor.black]
        let hasCapture = captureTitles != nil
        let cols: [CGFloat] = hasCapture ? [0, 0.06, 0.26, 0.56, 0.86] : [0, 0.07, 0.45, 0.85]
        func x(_ i: Int) -> CGFloat { rect.minX + cols[i] * rect.width }
        let headers = hasCapture ? ["#", "Capture", "Measurement", "Value", "Source"] : ["#", "Measurement", "Value", "Source"]
        for (i, h) in headers.enumerated() {
            (h as NSString).draw(at: CGPoint(x: x(i), y: rect.minY + (rh - fontSize * 1.2) / 2), withAttributes: head)
        }
        UIColor.lightGray.setFill()
        UIRectFill(CGRect(x: rect.minX, y: rect.minY + rh - 0.5, width: rect.width, height: 0.5))
        for (n, item) in items.enumerated() {
            let y = rect.minY + rh * CGFloat(n + 1)
            if n % 2 == 1 {
                UIColor(white: 0.96, alpha: 1).setFill()
                UIRectFill(CGRect(x: rect.minX, y: y, width: rect.width, height: rh))
            }
            let swatch = CGRect(x: x(0), y: y + rh / 2 - fontSize * 0.35, width: fontSize * 0.7, height: fontSize * 0.7)
            AnnotationStyle.color(item.colorIndex).setFill()
            UIBezierPath(ovalIn: swatch).fill()
            var cells = ["\(firstNumber + n)", item.title, ExportText.value(item.shown, unit: unit), item.shown.source.exportTitle]
            if let titles = captureTitles { cells.insert(titles[n], at: 1) }
            for (i, text) in cells.enumerated() {
                let left = i == 0 ? x(0) + fontSize : x(i)
                let width = (i + 1 < cols.count ? x(i + 1) : rect.maxX) - left - 4
                (text as NSString).draw(
                    in: CGRect(x: left, y: y + (rh - fontSize * 1.2) / 2, width: width, height: fontSize * 1.3),
                    withAttributes: body)
            }
        }
    }
}

/// EXP-2: annotated photo at full resolution, optionally with the table burned in.
@MainActor
public enum AnnotatedImage {
    public static func render(_ capture: ReportCapture, unit: LengthUnit, includeTable: Bool) -> UIImage? {
        guard let data = capture.photo, let photo = PhotoDecoder.upright(data, quarterTurns: capture.meta.displayRotation) else {
            return nil
        }
        let size = photo.size
        let font = max(size.width, size.height) / 70
        let tableH = includeTable && !capture.items.isEmpty ? TableDrawer.height(rows: capture.items.count, fontSize: font) + font : 0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: size.width, height: size.height + tableH), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height + tableH))
            let photoRect = CGRect(origin: .zero, size: size)
            photo.draw(in: photoRect)
            AnnotationDrawer.draw(capture, in: photoRect, unit: unit, context: ctx.cgContext)
            if tableH > 0 {
                TableDrawer.draw(capture.items, unit: unit,
                                 in: CGRect(x: font, y: size.height + font / 2, width: size.width - 2 * font, height: tableH),
                                 fontSize: font)
            }
        }
    }
}

/// EXP-1 and EXP-5: print-ready PDF with a cover, one capture per page with its
/// table, and a summary table.
@MainActor
public enum PDFReport {
    public static func render(_ project: ReportProject, options: ReportOptions) -> Data {
        let (w, h) = options.paper.size
        let page = CGRect(x: 0, y: 0, width: w, height: h)
        let margin: CGFloat = 40
        let content = page.insetBy(dx: margin, dy: margin)
        let meta = [kCGPDFContextTitle as String: project.name, kCGPDFContextCreator as String: "Truemetry"]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = meta
        let unit = options.unit
        let dateText = options.date.formatted(date: .long, time: .omitted)

        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { ctx in
            // Cover
            ctx.beginPage()
            var y = content.minY + 120
            if let logo = options.logo.flatMap(UIImage.init(data:)) {
                let s = min(160 / logo.size.width, 80 / logo.size.height)
                let r = CGRect(x: content.minX, y: content.minY + 20, width: logo.size.width * s, height: logo.size.height * s)
                logo.draw(in: r)
            }
            if !options.companyName.isEmpty {
                text(options.companyName, at: CGPoint(x: content.minX, y: y), size: 14, weight: .medium, color: .darkGray)
                y += 28
            }
            text(project.name, at: CGPoint(x: content.minX, y: y), size: 32, weight: .bold)
            y += 48
            text("Measurement report · \(dateText)", at: CGPoint(x: content.minX, y: y), size: 14, color: .darkGray)
            y += 24
            let n = project.captures.reduce(0) { $0 + $1.items.count }
            let c = project.captures.count
            text("\(c) \(c == 1 ? "capture" : "captures") · \(n) \(n == 1 ? "measurement" : "measurements")", at: CGPoint(x: content.minX, y: y), size: 14, color: .darkGray)
            text("Values show ± (about 95% confidence). Source: LiDAR depth, detected Surface, or Manual tape value.",
                 in: CGRect(x: content.minX, y: content.maxY - 40, width: content.width, height: 40), size: 10, color: .gray)

            // One capture per page
            for capture in project.captures {
                ctx.beginPage()
                text(capture.title, at: CGPoint(x: content.minX, y: content.minY), size: 16, weight: .semibold)
                let tier = capture.meta.tier == .precision ? "Precision (LiDAR)" : "Surface"
                text("\(tier) · \(capture.items.count) measurements",
                     at: CGPoint(x: content.minX, y: content.minY + 22), size: 10, color: .darkGray)
                let font: CGFloat = 10
                let tableH = TableDrawer.height(rows: capture.items.count, fontSize: font)
                let photoArea = CGRect(x: content.minX, y: content.minY + 44, width: content.width,
                                       height: content.height - 44 - tableH - 16)
                if let data = capture.photo, let photo = PhotoDecoder.upright(data, quarterTurns: capture.meta.displayRotation) {
                    let s = min(photoArea.width / photo.size.width, photoArea.height / photo.size.height)
                    let r = CGRect(x: photoArea.midX - photo.size.width * s / 2, y: photoArea.minY,
                                   width: photo.size.width * s, height: photo.size.height * s)
                    photo.draw(in: r)
                    AnnotationDrawer.draw(capture, in: r, unit: unit, context: ctx.cgContext)
                    TableDrawer.draw(capture.items, unit: unit,
                                     in: CGRect(x: content.minX, y: r.maxY + 12, width: content.width, height: tableH),
                                     fontSize: font, firstNumber: 1)
                } else {
                    text("Photo not downloaded yet.", at: CGPoint(x: photoArea.minX, y: photoArea.minY), size: 12, color: .gray)
                    TableDrawer.draw(capture.items, unit: unit,
                                     in: CGRect(x: content.minX, y: photoArea.minY + 24, width: content.width, height: tableH),
                                     fontSize: font)
                }
            }

            // Summary
            let all = project.captures.flatMap { c in c.items.map { (c.title, $0) } }
            guard !all.isEmpty else { return }
            let font: CGFloat = 10
            let perPage = Int((content.height - 40) / TableDrawer.rowHeight(font)) - 1
            for start in stride(from: 0, to: all.count, by: max(1, perPage)) {
                ctx.beginPage()
                text("Summary", at: CGPoint(x: content.minX, y: content.minY), size: 16, weight: .semibold)
                let chunk = Array(all[start..<min(all.count, start + perPage)])
                TableDrawer.draw(chunk.map(\.1), unit: unit,
                                 in: CGRect(x: content.minX, y: content.minY + 32, width: content.width,
                                            height: TableDrawer.height(rows: chunk.count, fontSize: font)),
                                 fontSize: font, firstNumber: start + 1, captureTitles: chunk.map(\.0))
            }
        }
    }

    private static func text(_ s: String, at p: CGPoint, size: CGFloat, weight: UIFont.Weight = .regular,
                             color: UIColor = .black) {
        (s as NSString).draw(at: p, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight),
                                                     .foregroundColor: color])
    }

    private static func text(_ s: String, in r: CGRect, size: CGFloat, color: UIColor) {
        (s as NSString).draw(in: r, withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color])
    }
}
#endif
