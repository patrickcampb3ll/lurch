import AppKit
import SwiftUI

/// A tall, gloomy butler in dark glasses and a long coat, from the chest up, on a 200 by 200 field. Drawn from scratch.
enum Butler {
    static func draw(_ g: GraphicsContext, in r: CGRect, trouble: Bool) {
        var c = g
        c.translateBy(x: r.minX, y: r.minY)
        c.scaleBy(x: r.width / 200, y: r.height / 200)
        let coat = Color(red: 0.022, green: 0.025, blue: 0.032)
        let lapel = Color(red: 0.060, green: 0.066, blue: 0.078)
        let skin = Gradient(colors: [Color(red: 0.56, green: 0.59, blue: 0.56), Color(red: 0.29, green: 0.32, blue: 0.32)])
        let shade = Color(red: 0.10, green: 0.115, blue: 0.125)

        func shape(_ points: [(CGFloat, CGFloat)]) -> Path {
            var p = Path()
            p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            p.closeSubpath()
            return p
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }

        // A long black coat, open over a black shirt.
        c.fill(shape([(2, 202), (10, 158), (28, 146), (76, 134), (124, 134), (172, 146), (190, 158), (198, 202)]), with: .color(coat))
        c.fill(shape([(82, 112), (118, 112), (122, 146), (100, 160), (78, 146)]), with: .color(shade))
        c.fill(shape([(80, 143), (100, 157), (120, 143), (126, 202), (74, 202)]), with: .color(Color(red: 0.040, green: 0.045, blue: 0.054)))
        for side in [CGFloat(-1), 1] {
            func at(_ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) { (100 + side * x, y) }
            let edge = Color(red: 0.20, green: 0.22, blue: 0.24).opacity(side > 0 ? 1 : 0.6)
            // Lapels down to the hem, and a plain collar that stands up a little beside the neck.
            let front = shape([at(24, 140), at(41, 156), at(31, 164), at(36, 170), at(15, 202), at(6, 202)])
            c.fill(front, with: .color(lapel))
            let collar = shape([at(21, 121), at(30, 125), at(43, 146), at(30, 156), at(15, 146)])
            c.fill(collar, with: .linearGradient(Gradient(colors: [Color(red: 0.090, green: 0.098, blue: 0.112), Color(red: 0.045, green: 0.050, blue: 0.060)]), startPoint: CGPoint(x: 100, y: 121), endPoint: CGPoint(x: 100, y: 156)))
            c.stroke(collar, with: .color(edge.opacity(0.35)), lineWidth: 0.6)
        }

        // Long, heavy-jawed head.
        // Ears: big, growing out of the head from brow to nose, with a fold inside.
        for side in [CGFloat(-1), 1] {
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 100 + side * x, y: y) }
            var ear = Path()
            ear.move(to: at(33, 62))
            ear.addCurve(to: at(47.5, 69), control1: at(37, 57), control2: at(47, 58))
            ear.addCurve(to: at(40, 90), control1: at(48, 78), control2: at(43, 81))
            ear.addCurve(to: at(33, 91), control1: at(38.5, 95), control2: at(35, 95))
            ear.closeSubpath()
            c.fill(ear, with: .color(side > 0 ? Color(red: 0.42, green: 0.45, blue: 0.435) : Color(red: 0.31, green: 0.335, blue: 0.33)))
            var fold = Path()
            fold.move(to: at(37, 66))
            fold.addCurve(to: at(39, 85), control1: at(46, 63), control2: at(44, 78))
            c.stroke(fold, with: .color(shade.opacity(0.9)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }
        var head = Path()
        head.move(to: CGPoint(x: 65, y: 30))
        head.addLine(to: CGPoint(x: 135, y: 30))
        head.addLine(to: CGPoint(x: 136, y: 86))
        head.addLine(to: CGPoint(x: 128, y: 114))
        head.addQuadCurve(to: CGPoint(x: 72, y: 114), control: CGPoint(x: 100, y: 133))
        head.addLine(to: CGPoint(x: 64, y: 86))
        head.closeSubpath()
        c.fill(head, with: .linearGradient(skin, startPoint: CGPoint(x: 128, y: 34), endPoint: CGPoint(x: 72, y: 122)))

        // Hollow cheeks and deep eyes.
        c.drawLayer { s in
            s.clip(to: head)
            s.addFilter(.blur(radius: 3.5 * r.width / 200))
            s.fill(shape([(62, 84), (78, 90), (84, 114), (70, 114)]), with: .color(shade.opacity(0.85)))
            s.fill(shape([(138, 84), (122, 90), (116, 114), (130, 114)]), with: .color(shade.opacity(0.6)))
            s.fill(Path(ellipseIn: box(72, 58, 25, 19)), with: .color(shade))
            s.fill(Path(ellipseIn: box(103, 58, 25, 19)), with: .color(shade))
        }
        c.fill(shape([(70, 57), (96, 57), (96, 62), (70, 62)]), with: .color(coat))
        c.fill(shape([(130, 57), (104, 57), (104, 62), (130, 62)]), with: .color(coat))
        c.fill(shape([(97, 66), (103, 66), (107, 91), (93, 91)]), with: .color(shade.opacity(0.45)))

        // Narrow black glasses. What little shows in them turns red when something is wrong.
        let glint = trouble ? Color(red: 0.90, green: 0.20, blue: 0.14) : Color(red: 0.72, green: 0.76, blue: 0.74)
        c.fill(Path(box(63, 63, 74, 3.4)), with: .color(.black))
        for side in [CGFloat(-1), 1] {
            func at(_ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) { (100 + side * x, y) }
            let glass = shape([at(4, 63), at(35, 63), at(32.5, 75), at(27, 79), at(11, 79), at(6.5, 74)])
            c.fill(glass, with: .linearGradient(Gradient(colors: [.black, Color(red: 0.07, green: 0.08, blue: 0.09)]), startPoint: CGPoint(x: 100, y: 63), endPoint: CGPoint(x: 100, y: 80)))
            c.drawLayer { l in
                l.clip(to: glass)
                let x = 100 + side * 20
                l.addFilter(.blur(radius: r.width / 200))
                l.fill(shape([(x + 3, 62), (x + 9, 62), (x - 1, 80), (x - 7, 80)]), with: .color(glint.opacity(trouble ? 0.9 : 0.2)))
            }
        }

        // A mouth with no opinion.
        var mouth = Path()
        mouth.move(to: CGPoint(x: 83, y: 107))
        mouth.addLine(to: CGPoint(x: 117, y: 107))
        c.stroke(mouth, with: .color(coat), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

        // Flat hair with a ragged fringe.
        c.fill(shape([(61, 62), (60, 32), (68, 19), (100, 14), (132, 19), (140, 32), (139, 62), (133, 46), (126, 40),
                      (118, 45), (110, 39), (101, 45), (92, 39), (84, 45), (75, 40), (67, 47)]), with: .color(coat))
    }
}

enum MenuBarIcon {
    /// His face: outlined when calm, solid when something needs attention.
    static func image(trouble: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
            // Long face with a heavy, rounded jaw.
            let face = NSBezierPath()
            face.move(to: pt(4.75, 14))
            face.line(to: pt(4.75, 9))
            face.curve(to: pt(9, 4.6), controlPoint1: pt(4.75, 6.4), controlPoint2: pt(6.6, 4.6))
            face.curve(to: pt(13.25, 9), controlPoint1: pt(11.4, 4.6), controlPoint2: pt(13.25, 6.4))
            face.line(to: pt(13.25, 14))
            face.lineWidth = 1.1
            // Flat-topped hair, swept into one low fringe.
            let hair = NSBezierPath()
            hair.move(to: pt(4.2, 10.8))
            hair.line(to: pt(4.2, 14.4))
            hair.curve(to: pt(7, 17.5), controlPoint1: pt(4.2, 16.6), controlPoint2: pt(5.2, 17.5))
            hair.line(to: pt(11, 17.5))
            hair.curve(to: pt(13.8, 14.4), controlPoint1: pt(12.8, 17.5), controlPoint2: pt(13.8, 16.6))
            hair.line(to: pt(13.8, 10.8))
            hair.curve(to: pt(12.2, 13.4), controlPoint1: pt(13.5, 12.2), controlPoint2: pt(13, 13))
            hair.curve(to: pt(5.8, 13.4), controlPoint1: pt(10.2, 14.2), controlPoint2: pt(7.8, 14.2))
            hair.curve(to: pt(4.2, 10.8), controlPoint1: pt(5, 13), controlPoint2: pt(4.5, 12.2))
            hair.close()
            hair.fill()
            // Ears grow out of the head: wide at the top, narrowing to the lobe.
            for s in [CGFloat(-1), 1] {
                let ear = NSBezierPath()
                ear.move(to: pt(9 + 4 * s, 11.6))
                ear.curve(to: pt(9 + 6.7 * s, 10.9), controlPoint1: pt(9 + 4.9 * s, 12.3), controlPoint2: pt(9 + 6.6 * s, 12.4))
                ear.curve(to: pt(9 + 4 * s, 7.9), controlPoint1: pt(9 + 6.8 * s, 9.4), controlPoint2: pt(9 + 5.4 * s, 7.5))
                ear.close()
                ear.fill()
            }
            // The collar of his coat.
            for s in [CGFloat(-1), 1] {
                let collar = NSBezierPath()
                collar.move(to: pt(9 + 3.3 * s, 5.2))
                collar.line(to: pt(9 + 5.2 * s, 4.2))
                collar.line(to: pt(9 + 7.6 * s, 0.4))
                collar.line(to: pt(9 + 0.9 * s, 0.4))
                collar.close()
                collar.fill()
            }
            if trouble { face.fill() } else { face.stroke() }
            NSGraphicsContext.current?.compositingOperation = trouble ? .destinationOut : .sourceOver
            // Dark glasses.
            for s in [CGFloat(-1), 1] {
                let glass = NSBezierPath()
                glass.move(to: pt(9, 12.2))
                glass.line(to: pt(9 + 4.1 * s, 12.2))
                glass.line(to: pt(9 + 3.6 * s, 9.9))
                glass.line(to: pt(9 + 1.2 * s, 9.9))
                glass.line(to: pt(9 + 0.6 * s, 11.2))
                glass.line(to: pt(9, 11.2))
                glass.close()
                glass.fill()
            }
            let mouth = NSBezierPath()
            mouth.move(to: pt(7.3, 7))
            mouth.line(to: pt(10.7, 7))
            mouth.lineWidth = 1
            mouth.lineCapStyle = .round
            mouth.stroke()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = trouble ? "Lurch: needs attention" : "Lurch: all quiet"
        return image
    }
}
