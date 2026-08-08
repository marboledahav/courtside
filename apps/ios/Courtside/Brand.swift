import SwiftUI

// ============================================================
// The Droma course mark, drawn from the same geometry as the
// web build (apps/web/src/lib/dromaGeometry.ts). Numbers live in
// a 480×480 box: edit them here and the app's mark stays
// pixel-identical to the marketing site's.
//
// The mark is an abstract lowercase "d" as a route: a course that
// starts at a small ring node, curls over the bowl and runs to the
// signal-green endpoint, plus a stem that merges into the same
// baseline. Two origins, one destination.
// ============================================================

enum MarkGeometry {
    static let box: CGFloat = 480
    static let stroke: CGFloat = 22

    static let bowl = (cx: CGFloat(186), cy: CGFloat(285), r: CGFloat(145))
    static let baselineY: CGFloat = bowl.cy + bowl.r        // 430
    static let endRing = (cx: CGFloat(420), r: CGFloat(22), stroke: CGFloat(17))
    static let nodeRing = (cx: CGFloat(240), cy: CGFloat(190), r: CGFloat(20), stroke: CGFloat(15))
    static let stem = (x: CGFloat(354), topY: CGFloat(30), cornerR: CGFloat(126))

    /// Where the baseline stops: the outer edge of the endpoint ring.
    static var baselineEndX: CGFloat { endRing.cx - endRing.r - endRing.stroke / 2 }
    /// Where the stem's corner becomes tangent to the baseline.
    static var stemMergeX: CGFloat { stem.x - stem.cornerR }

    static func onBowl(_ degrees: CGFloat) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: bowl.cx + bowl.r * cos(a), y: bowl.cy + bowl.r * sin(a))
    }

    /// Course waypoints, bracketed by phantom tangent handles so the
    /// spline leaves the node ring pointing up and meets the baseline
    /// pointing right.
    static var courseWaypoints: [CGPoint] {
        var pts: [CGPoint] = [
            CGPoint(x: nodeRing.cx, y: nodeRing.cy + 6),      // phantom head
            CGPoint(x: nodeRing.cx, y: nodeRing.cy - nodeRing.r),
            CGPoint(x: 224, y: 148),
        ]
        pts += stride(from: CGFloat(-82), through: -170, by: -15).map(onBowl)
        pts += stride(from: CGFloat(175), through: 90, by: -15).map(onBowl)
        pts.append(onBowl(90))
        pts.append(CGPoint(x: bowl.cx + 90, y: baselineY))    // phantom tail
        return pts
    }
}

/// Uniform Catmull-Rom through `points` (first and last are tangent
/// handles, not drawn), emitted as cubic Béziers.
private func catmullRom(_ points: [CGPoint], into path: inout Path) {
    guard points.count > 3 else { return }
    path.move(to: points[1])
    for i in 1..<(points.count - 2) {
        let p0 = points[i - 1], p1 = points[i], p2 = points[i + 1], p3 = points[i + 2]
        path.addCurve(
            to: p2,
            control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
            control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        )
    }
}

/// Fits the 480-space mark into `rect`, centered.
private func markTransform(_ rect: CGRect) -> CGAffineTransform {
    let s = min(rect.width, rect.height) / MarkGeometry.box
    return CGAffineTransform(translationX: rect.minX + (rect.width - MarkGeometry.box * s) / 2,
                             y: rect.minY + (rect.height - MarkGeometry.box * s) / 2)
        .scaledBy(x: s, y: s)
}

/// The course: node ring → curl → around the bowl → baseline → endpoint.
struct DromaCourse: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        catmullRom(MarkGeometry.courseWaypoints, into: &p)
        p.addLine(to: CGPoint(x: MarkGeometry.baselineEndX, y: MarkGeometry.baselineY))
        return p.applying(markTransform(rect))
    }
}

/// The approach: stem drops from the top and rounds into the baseline.
struct DromaStem: Shape {
    func path(in rect: CGRect) -> Path {
        let g = MarkGeometry.self
        var p = Path()
        p.move(to: CGPoint(x: g.stem.x, y: g.stem.topY))
        p.addLine(to: CGPoint(x: g.stem.x, y: g.baselineY - g.stem.cornerR))
        // Corner centered at (stem.x − r, baseline − r), sweeping 0°→90°.
        p.addArc(center: CGPoint(x: g.stemMergeX, y: g.baselineY - g.stem.cornerR),
                 radius: g.stem.cornerR,
                 startAngle: .degrees(0), endAngle: .degrees(90),
                 clockwise: false)
        return p.applying(markTransform(rect))
    }
}

/// The complete mark. Strokes take `tint` (default: the current
/// foreground style's white); the endpoint ring is always signal green
/// unless `mono` is set.
struct DromaMark: View {
    var tint: Color = .white
    var mono = false

    var body: some View {
        GeometryReader { geo in
            let g = MarkGeometry.self
            let side = min(geo.size.width, geo.size.height)
            let s = side / g.box
            let inset = CGSize(width: (geo.size.width - side) / 2,
                               height: (geo.size.height - side) / 2)

            ZStack {
                DromaCourse()
                    .stroke(tint, style: .init(lineWidth: g.stroke * s, lineCap: .round))
                DromaStem()
                    .stroke(tint, style: .init(lineWidth: g.stroke * s, lineCap: .round))

                ring(center: CGPoint(x: g.nodeRing.cx, y: g.nodeRing.cy),
                     radius: g.nodeRing.r, width: g.nodeRing.stroke,
                     color: tint, scale: s, inset: inset)

                ring(center: CGPoint(x: g.endRing.cx, y: g.baselineY),
                     radius: g.endRing.r, width: g.endRing.stroke,
                     color: mono ? tint : Theme.signal, scale: s, inset: inset)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func ring(center: CGPoint, radius: CGFloat, width: CGFloat,
                      color: Color, scale s: CGFloat, inset: CGSize) -> some View {
        Circle()
            .strokeBorder(color, lineWidth: width * s)
            .frame(width: (radius * 2 + width) * s, height: (radius * 2 + width) * s)
            .position(x: center.x * s + inset.width, y: center.y * s + inset.height)
    }
}

/// Mark + lowercase wordmark, the app's brand lockup.
struct DromaLockup: View {
    var markSize: CGFloat = 34
    var tint: Color = Theme.forest

    var body: some View {
        HStack(spacing: markSize * 0.3) {
            DromaMark(tint: tint)
                .frame(width: markSize, height: markSize)
            Text("droma")
                .font(.system(size: markSize * 0.86, weight: .medium, design: .rounded))
                .kerning(-markSize * 0.012)
                .foregroundStyle(tint)
        }
        .accessibilityElement()
        .accessibilityLabel("Droma")
    }
}
