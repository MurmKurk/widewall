import AppKit
import SwiftUI
import WidewallCore

/// Three little displays: the same on each (Normal), one across all (Spread), something of its own on each (Per Display).
struct ModeGlyph: View {
    var mode: Mode

    var body: some View {
        Canvas { ctx, _ in
            for x in [0.6, 12.1, 23.6] {
                ctx.stroke(Path(roundedRect: CGRect(x: x, y: 0.6, width: 9.8, height: 10.8), cornerRadius: 1.6), with: .foreground, lineWidth: 1.2)
            }
            var p = Path()
            switch mode {
            case .normal:
                for x in [5.5, 17, 28.5] { p.addEllipse(in: CGRect(x: x - 2.4, y: 3.6, width: 4.8, height: 4.8)) }
            case .spread:
                p.move(to: CGPoint(x: 1.2, y: 10.8)); p.addCurve(to: CGPoint(x: 10, y: 5.6), control1: CGPoint(x: 5, y: 10), control2: CGPoint(x: 7, y: 8))
                p.addLine(to: CGPoint(x: 10, y: 10.8)); p.closeSubpath()
                p.move(to: CGPoint(x: 12.6, y: 4)); p.addCurve(to: CGPoint(x: 17.4, y: 2.4), control1: CGPoint(x: 14, y: 3), control2: CGPoint(x: 16, y: 2.4))
                p.addCurve(to: CGPoint(x: 21.4, y: 4), control1: CGPoint(x: 18.8, y: 2.4), control2: CGPoint(x: 20.4, y: 3))
                p.addLine(to: CGPoint(x: 21.4, y: 10.8)); p.addLine(to: CGPoint(x: 12.6, y: 10.8)); p.closeSubpath()
                p.move(to: CGPoint(x: 24.2, y: 5.6)); p.addCurve(to: CGPoint(x: 32.8, y: 10.8), control1: CGPoint(x: 27, y: 8), control2: CGPoint(x: 29, y: 10))
                p.addLine(to: CGPoint(x: 24.2, y: 10.8)); p.closeSubpath()
            case .perScreen:
                p.addEllipse(in: CGRect(x: 3.1, y: 3.6, width: 4.8, height: 4.8))
                p.move(to: CGPoint(x: 14, y: 9.6)); p.addLine(to: CGPoint(x: 17, y: 3)); p.addLine(to: CGPoint(x: 20, y: 9.6)); p.closeSubpath()
                p.addRect(CGRect(x: 26.3, y: 3.8, width: 4.4, height: 4.4))
            }
            ctx.fill(p, with: .foreground)
        }
        .frame(width: 34, height: 12)
        .accessibilityHidden(true)
    }
}

extension Mode {
    var label: String { switch self { case .normal: "Normal"; case .spread: "Spread"; case .perScreen: "Per Display" } }
}

/// A desk in outline, to scale.
struct DeskGlyph: View {
    var layout: CanvasLayout
    var size: CGSize
    var line: CGFloat = 1.3

    var body: some View {
        Canvas { ctx, box in
            let high = layout.size.height, k = min(box.width / max(layout.size.width, 1), box.height / max(high, 1))
            let left = (box.width - layout.size.width * k) / 2, top = (box.height - high * k) / 2
            for r in layout.rects.values {
                let f = CGRect(x: left + r.minX * k, y: top + r.minY * k, width: r.width * k, height: r.height * k).insetBy(dx: line / 2 + 0.3, dy: line / 2)
                ctx.stroke(Path(roundedRect: f, cornerRadius: 1.4), with: .foreground, lineWidth: line)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}

/// The mark in the menu bar: two displays with one disc across them, and the part the gap hides really missing.
enum Mark {
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 24, height: 13), flipped: true) { _ in
            let left = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 11.5, height: 13), cornerWidth: 2, cornerHeight: 2, transform: nil)
            let right = CGPath(roundedRect: CGRect(x: 12.5, y: 0, width: 11.5, height: 13), cornerWidth: 2, cornerHeight: 2, transform: nil)
            let ctx = NSGraphicsContext.current?.cgContext
            ctx?.addPath(left.subtracting(CGPath(ellipseIn: CGRect(x: 9.75, y: 1.5, width: 10, height: 10), transform: nil)))
            ctx?.addPath(right.subtracting(CGPath(ellipseIn: CGRect(x: 8.6, y: 1.5, width: 10, height: 10), transform: nil)))
            ctx?.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Widewall"
        return image
    }()
}
