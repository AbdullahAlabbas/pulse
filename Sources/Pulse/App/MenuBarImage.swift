import AppKit

/// Draws the status item: a rounded square, shaped like the app icon, whose outline drains clockwise with the weekly
/// Claude limit left; inside it a cactus that fills with the session limit left; then a small tube per Mac stat.
/// Colors are fixed per stat (terracotta for Claude, CPU blue, GPU gold, memory teal), so fill alone shows the level.
enum MenuBarImage {
    struct Content {
        struct Claude {
            /// Fraction of the weekly limit left, 0...1, or nil while loading.
            var weekLeft: Double?
            /// Fraction of the session limit left, 0...1, or nil while loading.
            var sessionLeft: Double?
        }

        struct Meter {
            var label: String
            var value: Double
            var color: MeterColor
        }

        var claude: Claude?
        var meters: [Meter] = []

        /// Spoken by VoiceOver and shown as the tooltip.
        var summary: String {
            var parts: [String] = []
            if let claude {
                if let week = claude.weekLeft { parts.append("Claude week \(Format.percent(week)) left") }
                if let session = claude.sessionLeft { parts.append("session \(Format.percent(session)) left") }
            }
            parts += meters.map { "\($0.label) \(Format.percent($0.value))" }
            return parts.isEmpty ? "Pulse" : parts.joined(separator: ", ")
        }
    }

    enum MeterColor {
        case cactus, week, cpu, gpu, memory

        /// Separate steps for light and dark menu bars so each keeps 3:1 contrast.
        func color(dark: Bool) -> NSColor {
            switch self {
            case .cactus: NSColor(hex: dark ? 0xD06A55 : 0xB4513F)
            case .week: NSColor(hex: dark ? 0xF2A894 : 0xE28B74) // a lighter terracotta than the cactus
            case .cpu: NSColor(hex: dark ? 0x3B8EF0 : 0x1F6FD6)
            case .gpu: NSColor(hex: dark ? 0xAC8818 : 0x9C7A0E)
            case .memory: NSColor(hex: dark ? 0x2FA88A : 0x16876C)
            }
        }
    }

    private static let height: CGFloat = 22
    private static let cactusSize = NSSize(width: 13, height: 14)
    private static let frameSize: CGFloat = 20
    private static let frameLineWidth: CGFloat = 1.2
    private static let frameCornerRadius: CGFloat = 5
    private static let cactusScale: CGFloat = 0.8
    private static let tubeSize = NSSize(width: 8, height: 17)
    private static let labelFont = NSFont.systemFont(ofSize: 5.5, weight: .heavy)

    static func make(_ content: Content) -> NSImage {
        guard content.claude != nil || !content.meters.isEmpty else {
            return emptyIcon()
        }

        let meterWidth = labelColumnWidth + 2 + tubeSize.width
        var width: CGFloat = 0
        if content.claude != nil { width += frameSize }
        if content.claude != nil, !content.meters.isEmpty { width += 7 }
        width += CGFloat(content.meters.count) * meterWidth + CGFloat(max(content.meters.count - 1, 0)) * 4

        // The handler runs at draw time with the menu bar's appearance, so label colors resolve correctly.
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            var x: CGFloat = 0
            if let claude = content.claude {
                let frame = NSRect(x: x, y: (height - frameSize) / 2, width: frameSize, height: frameSize)
                drawWeekFrame(in: frame, left: claude.weekLeft ?? 0, color: MeterColor.week.color(dark: dark))
                let size = NSSize(width: cactusSize.width * cactusScale, height: cactusSize.height * cactusScale)
                drawCactus(at: NSPoint(x: frame.midX - size.width / 2 + 0.2, y: frame.midY - size.height / 2 + 0.1), scale: cactusScale,
                           fill: claude.sessionLeft ?? 0, color: MeterColor.cactus.color(dark: dark))
                x += frameSize
                if !content.meters.isEmpty { x += 7 }
            }
            for meter in content.meters {
                drawMeter(meter, at: x, dark: dark)
                x += meterWidth + 4
            }
            return true
        }
    }

    // MARK: Drawing

    private static var labelColumnWidth: CGFloat {
        ["C", "P", "U", "G", "R", "A", "M"].map { ($0 as NSString).size(withAttributes: [.font: labelFont]).width }.max()!.rounded(.up)
    }

    /// The rounded-square outline: a faint full track, then the part still left, running clockwise from the top center.
    private static func drawWeekFrame(in rect: NSRect, left: Double, color: NSColor) {
        let inset = frameLineWidth / 2 + 0.4
        let box = rect.insetBy(dx: inset, dy: inset)
        let r = frameCornerRadius
        let path = NSBezierPath()
        path.move(to: NSPoint(x: box.midX, y: box.maxY))
        path.appendArc(from: NSPoint(x: box.maxX, y: box.maxY), to: NSPoint(x: box.maxX, y: box.minY), radius: r)
        path.appendArc(from: NSPoint(x: box.maxX, y: box.minY), to: NSPoint(x: box.minX, y: box.minY), radius: r)
        path.appendArc(from: NSPoint(x: box.minX, y: box.minY), to: NSPoint(x: box.minX, y: box.maxY), radius: r)
        path.appendArc(from: NSPoint(x: box.minX, y: box.maxY), to: NSPoint(x: box.midX, y: box.maxY), radius: r)
        path.close()
        path.lineWidth = frameLineWidth
        path.lineCapStyle = .round

        NSColor.labelColor.withAlphaComponent(0.22).setStroke()
        path.stroke()

        // Draw only the first `left` of the outline by dashing it. Its length is four straight sides plus one full circle.
        let length = 4 * (box.width - 2 * r) + 2 * .pi * r
        let visible = length * CGFloat(min(max(left, 0), 1))
        guard visible > 0 else { return }
        path.setLineDash([visible, length], count: 2, phase: 0)
        color.setStroke()
        path.stroke()
    }

    /// The cactus silhouette in a 13 × 14 box: a trunk and two arms, built from rounded rectangles.
    private static func cactusPath(in origin: NSPoint) -> NSBezierPath {
        // Rectangles are given with y measured from the top of the box, as in the mascot drawing.
        let parts: [(x: CGFloat, top: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat)] = [
            (5, 0, 3.8, 16, 1.9),      // trunk, running off the bottom edge
            (1, 4.8, 2.4, 5.6, 1.2),   // left arm
            (1, 8, 4.5, 2.4, 1.2),     // left elbow
            (10, 3, 2.4, 5, 1.2),      // right arm
            (8.3, 6.6, 4.1, 2.4, 1.2), // right elbow
        ]
        let path = NSBezierPath()
        for p in parts {
            let rect = NSRect(x: origin.x + p.x, y: origin.y + cactusSize.height - p.top - p.h, width: p.w, height: p.h)
            path.append(NSBezierPath(roundedRect: rect, xRadius: p.r, yRadius: p.r))
        }
        path.windingRule = .nonZero
        return path
    }

    private static func drawCactus(at origin: NSPoint, scale: CGFloat = 1, fill: Double, color: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: origin.x, yBy: origin.y)
        transform.scale(by: scale)
        transform.concat()
        NSBezierPath(rect: NSRect(origin: .zero, size: cactusSize)).addClip() // flat base
        let path = cactusPath(in: .zero)
        NSColor.labelColor.withAlphaComponent(0.3).setFill()
        path.fill()
        // Fill from the bottom by the exact fraction left, so it drops with every percent.
        let level = cactusSize.height * CGFloat(min(max(fill, 0), 1))
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: cactusSize.width, height: level)).addClip()
        color.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawMeter(_ meter: Content.Meter, at x: CGFloat, dark: Bool) {
        // Stacked letters, centered on the tube.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        let letters = Array(meter.label.prefix(3))
        let lineHeight: CGFloat = 5.7
        let top = (height + lineHeight * CGFloat(letters.count)) / 2
        for (i, letter) in letters.enumerated() {
            (String(letter) as NSString).draw(in: NSRect(x: x, y: top - lineHeight * CGFloat(i + 1) - 0.8, width: labelColumnWidth, height: lineHeight + 1),
                                              withAttributes: attrs)
        }

        let tube = NSRect(x: x + labelColumnWidth + 2, y: (height - tubeSize.height) / 2, width: tubeSize.width, height: tubeSize.height)
        let outline = NSBezierPath(roundedRect: tube.insetBy(dx: 0.6, dy: 0.6), xRadius: 3.6, yRadius: 3.6)
        outline.lineWidth = 1.2
        NSColor.labelColor.withAlphaComponent(0.6).setStroke()
        outline.stroke()

        let inner = tube.insetBy(dx: 1.9, dy: 1.9)
        let level = max(inner.height * CGFloat(min(max(meter.value, 0), 1)), 2)
        meter.color.color(dark: dark).setFill()
        NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: level), xRadius: 1.8, yRadius: 1.8).fill()
    }

    private static func emptyIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: cactusSize.width, height: height), flipped: false) { _ in
            NSColor.black.setFill()
            cactusPath(in: NSPoint(x: 0, y: (height - cactusSize.height) / 2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
