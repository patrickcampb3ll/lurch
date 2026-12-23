import AppKit
import SwiftUI

/// The look: a graveyard at night. All of it is drawn here; there are no image files.
enum Style {
    static let night = Color(red: 0.028, green: 0.032, blue: 0.042)
    static let soil = Color(red: 0.050, green: 0.055, blue: 0.066)
    static let slab = Color(red: 0.088, green: 0.095, blue: 0.110)
    static let moon = Color(red: 0.80, green: 0.82, blue: 0.80)
    static let text = Color(red: 0.80, green: 0.81, blue: 0.81)
    static let faint = Color(red: 0.52, green: 0.54, blue: 0.56)
    static let line = Color.white.opacity(0.08)
    static let blood = Color(red: 0.60, green: 0.13, blue: 0.12)
}

/// Moon, bare tree, leaning stones, fog, and Lurch waiting among them. Laid out on a 330 by 110 field and scaled to fit.
struct Graveyard: View {
    var trouble = false

    var body: some View {
        Canvas { context, size in
            var g = context
            let s = max(size.width / 330, size.height / 110)
            g.translateBy(x: (size.width - 330 * s) / 2, y: size.height - 110 * s)
            g.scaleBy(x: s, y: s)
            g.fill(Path(CGRect(x: 0, y: 0, width: 330, height: 110)), with: .linearGradient(
                Gradient(colors: [Style.night, Color(red: 0.10, green: 0.12, blue: 0.145)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: 100)))

            let light = trouble ? Color(red: 0.62, green: 0.20, blue: 0.16) : Style.moon
            let m = CGPoint(x: 236, y: 38)
            g.fill(Path(ellipseIn: CGRect(x: m.x - 75, y: m.y - 75, width: 150, height: 150)), with: .radialGradient(
                Gradient(colors: [light.opacity(0.26), .clear]), center: m, startRadius: 12, endRadius: 75))
            g.fill(Path(ellipseIn: CGRect(x: m.x - 16, y: m.y - 16, width: 32, height: 32)), with: .linearGradient(
                Gradient(colors: [light, light.opacity(0.62)]),
                startPoint: CGPoint(x: m.x - 10, y: m.y - 14), endPoint: CGPoint(x: m.x + 10, y: m.y + 16)))
            // Thin cloud across the moon.
            g.drawLayer { c in
                c.addFilter(.blur(radius: 3))
                c.fill(Path(ellipseIn: CGRect(x: 195, y: 41, width: 95, height: 6)), with: .color(Style.night.opacity(0.75)))
            }

            // Far hill and its small stones, paler with distance.
            let far = Color(red: 0.072, green: 0.085, blue: 0.103)
            hill(g, from: 80, peak: 70, to: 84, color: far)
            let small: [(CGFloat, CGFloat, Double)] = [(118, 11, -3), (138, 8, 4), (171, 12, 2), (190, 9, -5), (222, 10, 3), (270, 11, -4)]
            for (x, h, lean) in small { stone(g, x: x, ground: 79, width: h * 1.05, height: h, lean: lean, color: far) }

            // Near ground: the tree and the big stones are only outlines.
            let near = Style.night
            Self.tree(g, at: CGPoint(x: 292, y: 98), height: 27, color: near)
            hill(g, from: 94, peak: 87, to: 95, color: near)
            stone(g, x: 34, ground: 95, width: 24, height: 19, lean: -4, color: near)
            cross(g, x: 72, ground: 95, height: 27, lean: 5, color: near)
            stone(g, x: 253, ground: 95, width: 25, height: 22, lean: -2, color: near)
            Butler.draw(g, in: CGRect(x: 104, y: 8, width: 100, height: 100), trouble: trouble)

            g.drawLayer { f in
                f.addFilter(.blur(radius: 7))
                let banks: [(CGFloat, CGFloat, CGFloat, Double)] = [(-20, 88, 190, 0.13), (130, 92, 170, 0.15), (230, 84, 140, 0.10)]
                for (x, y, w, a) in banks {
                    f.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: 11)), with: .color(Style.moon.opacity(a)))
                }
            }
            g.fill(Path(CGRect(x: 0, y: 82, width: 330, height: 28)), with: .linearGradient(
                Gradient(colors: [.clear, Style.soil]), startPoint: CGPoint(x: 0, y: 84), endPoint: CGPoint(x: 0, y: 109)))
        }
        .accessibilityHidden(true)
    }

    private func hill(_ g: GraphicsContext, from: CGFloat, peak: CGFloat, to: CGFloat, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: from))
        p.addQuadCurve(to: CGPoint(x: 330, y: to), control: CGPoint(x: 175, y: peak))
        p.addLine(to: CGPoint(x: 330, y: 110))
        p.addLine(to: CGPoint(x: 0, y: 110))
        p.closeSubpath()
        g.fill(p, with: .color(color))
    }

    private func leaning(_ g: GraphicsContext, _ x: CGFloat, _ ground: CGFloat, _ degrees: Double) -> GraphicsContext {
        var c = g
        c.translateBy(x: x, y: ground)
        c.rotate(by: .degrees(degrees))
        return c
    }

    private func stone(_ g: GraphicsContext, x: CGFloat, ground: CGFloat, width: CGFloat, height: CGFloat,
                       lean: Double, color: Color) {
        let shape = Headstone().path(in: CGRect(x: -width / 2, y: -height, width: width, height: height + 5))
        leaning(g, x, ground, lean).fill(shape, with: .color(color))
    }

    private func cross(_ g: GraphicsContext, x: CGFloat, ground: CGFloat, height: CGFloat, lean: Double, color: Color) {
        let c = leaning(g, x, ground, lean)
        c.fill(Path(CGRect(x: -2, y: -height, width: 4, height: height + 5)), with: .color(color))
        c.fill(Path(CGRect(x: -8, y: -height + 7, width: 16, height: 4)), with: .color(color))
    }

    static func tree(_ g: GraphicsContext, at root: CGPoint, height: Double, color: Color) {
        func limb(_ from: CGPoint, _ angle: Double, _ length: Double, _ width: Double, _ depth: Int) {
            let bend = angle + (depth % 2 == 0 ? 0.16 : -0.2)
            let mid = CGPoint(x: from.x + cos(angle) * length * 0.5, y: from.y - sin(angle) * length * 0.5)
            let to = CGPoint(x: mid.x + cos(bend) * length * 0.5, y: mid.y - sin(bend) * length * 0.5)
            var p = Path()
            p.move(to: from)
            p.addLine(to: mid)
            p.addLine(to: to)
            g.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            guard depth > 0 else { return }
            limb(to, bend + 0.52, length * 0.72, width * 0.62, depth - 1)
            limb(to, bend - 0.40, length * 0.78, width * 0.62, depth - 1)
            if depth > 2 { limb(mid, bend - 0.95, length * 0.55, width * 0.45, depth - 2) }
        }
        limb(root, 1.78, height, height * 0.19, 5)
    }
}

/// Wide, with square shoulders and a low arch between them.
struct Headstone: Shape {
    func path(in r: CGRect) -> Path {
        let step = r.width * 0.16, rise = r.width * 0.24
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + rise))
        p.addLine(to: CGPoint(x: r.minX + step, y: r.minY + rise))
        p.addQuadCurve(to: CGPoint(x: r.maxX - step, y: r.minY + rise),
                       control: CGPoint(x: r.midX, y: r.minY - rise))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + rise))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The app's icon, drawn at build time (see scripts/build-app.sh): Lurch in front of the moon.
struct AppIconView: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Style.night, Color(red: 0.13, green: 0.155, blue: 0.185)], startPoint: .top, endPoint: .bottom)
            Canvas { g, _ in
                let m = CGPoint(x: 412, y: 370)
                g.fill(Path(ellipseIn: CGRect(x: m.x - 460, y: m.y - 460, width: 920, height: 920)), with: .radialGradient(
                    Gradient(colors: [Style.moon.opacity(0.4), .clear]), center: m, startRadius: 230, endRadius: 460))
                g.fill(Path(ellipseIn: CGRect(x: m.x - 300, y: m.y - 300, width: 600, height: 600)), with: .linearGradient(
                    Gradient(colors: [Style.moon, Style.moon.opacity(0.55)]),
                    startPoint: CGPoint(x: m.x, y: m.y - 300), endPoint: CGPoint(x: m.x, y: m.y + 300)))
                Butler.draw(g, in: CGRect(x: 32, y: 70, width: 760, height: 760), trouble: false)
            }
        }
        .frame(width: 824, height: 824)
        .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .frame(width: 1024, height: 1024)
    }
}
