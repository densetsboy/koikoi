import SwiftUI

/// 背景を泳ぐ鯉の影。位置は時刻だけで決まる（状態なし）。
/// PWA/koi.js と同じ計算。片方を変えたらもう片方も合わせる。
struct KoikoiPond: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let start = Date()

    var body: some View {
        let color = Theme.koi(scheme)
        // 画面が隠れている間と「視差効果を減らす」設定では動かさない
        TimelineView(.animation(minimumInterval: 1.0 / 24.0,
                                paused: reduceMotion || scenePhase == .background)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(Self.start)
                for koi in KoikoiFish.school(in: size) {
                    for shape in koi.shapes(at: t, in: size) {
                        context.fill(shape, with: .color(color))
                    }
                }
            }
        }
        .blur(radius: 1)
        .opacity(Theme.koiOpacity(scheme))
        .background(Theme.bg(scheme))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct KoikoiFish {
    /// 中心と半径は画面比。period は1周の秒数（負は逆回り）
    let cx, cy, rx, ry, phase, period, scale: Double
    var length: Double = 0

    private static let segments = 22

    private static let all: [KoikoiFish] = [
        KoikoiFish(cx: 0.52, cy: 0.46, rx: 0.36, ry: 0.34, phase: 0.6, period: 118, scale: 1.00),
        KoikoiFish(cx: 0.40, cy: 0.60, rx: 0.40, ry: 0.30, phase: 3.9, period: -134, scale: 0.86),
        KoikoiFish(cx: 0.66, cy: 0.40, rx: 0.30, ry: 0.42, phase: 2.3, period: 126, scale: 0.74),
        KoikoiFish(cx: 0.30, cy: 0.34, rx: 0.34, ry: 0.30, phase: 5.2, period: -112, scale: 0.92),
        KoikoiFish(cx: 0.74, cy: 0.70, rx: 0.32, ry: 0.32, phase: 1.2, period: -140, scale: 1.08),
        KoikoiFish(cx: 0.50, cy: 0.80, rx: 0.46, ry: 0.26, phase: 4.6, period: 150, scale: 0.70),
        KoikoiFish(cx: 0.84, cy: 0.28, rx: 0.28, ry: 0.34, phase: 0.1, period: 122, scale: 0.82)
    ]

    /// 頭(0)から尾の付け根(1)までの半幅。体長比
    private static let widths: [(u: Double, w: Double)] = [
        (0, 0.028), (0.05, 0.062), (0.14, 0.09), (0.3, 0.104),
        (0.5, 0.09), (0.72, 0.056), (0.9, 0.028), (1, 0.022)
    ]

    /// 画面の広さに合わせた匹数と大きさ
    static func school(in size: CGSize) -> [KoikoiFish] {
        let w = Double(size.width), h = Double(size.height)
        guard w > 0, h > 0 else { return [] }
        let base = min(max(min(w, h) * 0.24, 105), 190)
        let count = min(max(Int((w * h / 150_000).rounded()), 3), all.count)
        return all.prefix(count).map { koi in
            var k = koi
            k.length = base * koi.scale
            return k
        }
    }

    func shapes(at t: Double, in size: CGSize) -> [Path] {
        let seg = Self.segments
        let spine = self.spine(at: t, in: size)

        // 背骨の j 番目から、横に side・後ろに back（体長比）ずらした点
        func at(_ j: Int, _ side: Double, _ back: Double = 0) -> CGPoint {
            let a = spine[max(0, j - 1)], b = spine[min(spine.count - 1, j + 1)]
            let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
            let l = max(hypot(dx, dy), 0.0001)
            let bx = dx / l, by = dy / l
            return CGPoint(x: Double(spine[j].x) + (bx * back - by * side) * length,
                           y: Double(spine[j].y) + (by * back + bx * side) * length)
        }

        var left: [CGPoint] = [], right: [CGPoint] = []
        for j in 0...seg {
            let hw = Self.halfWidth(Double(j) / Double(seg))
            left.append(at(j, hw))
            right.append(at(j, -hw))
        }
        var out = [Self.smooth(left + right.reversed())]

        let flap = 0.02 * sin(t * 1.7 + phase)
        for s in [1.0, -1.0] {
            let pectoral: [CGPoint] = [
                at(5, 0.05 * s), at(5, 0.17 * s, 0.01), at(5, (0.25 + flap) * s, 0.08),
                at(5, (0.23 + flap) * s, 0.15), at(5, 0.15 * s, 0.12), at(7, 0.06 * s)
            ]
            let pelvic: [CGPoint] = [
                at(12, 0.04 * s), at(12, 0.12 * s, 0.03), at(12, 0.15 * s, 0.1),
                at(12, 0.1 * s, 0.1), at(14, 0.03 * s)
            ]
            let tail: [CGPoint] = [
                at(seg - 2, -0.02 * s), at(seg - 1, 0.03 * s), at(seg + 2, 0.09 * s),
                at(seg + 5, 0.15 * s), at(seg + 6, 0.13 * s, 0.03), at(seg + 5, 0.06 * s), at(seg + 3, 0)
            ]
            out += [Self.smooth(pectoral), Self.smooth(pelvic), Self.smooth(tail)]
        }
        return out
    }

    private func position(at t: Double, in size: CGSize) -> CGPoint {
        let p = phase + t * 2 * Double.pi / period
        let x = cx + rx * cos(p) + 0.04 * sin(2 * p + phase)
        let y = cy + ry * sin(p) + 0.04 * cos(2 * p - phase)
        return CGPoint(x: Double(size.width) * x, y: Double(size.height) * y)
    }

    /// 頭から尾へ、泳いできた道筋に沿って背骨を伸ばす
    private func spine(at t: Double, in size: CGSize) -> [CGPoint] {
        let step = length / Double(Self.segments)
        let head = position(at: t, in: size)
        var x = Double(head.x), y = Double(head.y), s = t
        var points: [CGPoint] = []
        for j in 0...(Self.segments + 6) {
            let a = position(at: s - 0.05, in: size), b = position(at: s + 0.05, in: size)
            let vx = Double(b.x - a.x) / 0.1, vy = Double(b.y - a.y) / 0.1
            let v = max(hypot(vx, vy), 1)
            let dx = vx / v, dy = vy / v
            let u = Double(j) / Double(Self.segments)
            let swing = sin(t * 2.6 + phase * 3 - u * 3.4)
            let wave = length * 0.075 * pow(u, 1.6) * swing
            points.append(CGPoint(x: x - dy * wave, y: y + dx * wave))
            x -= dx * step
            y -= dy * step
            s -= step / v
        }
        return points
    }

    private static func halfWidth(_ u: Double) -> Double {
        for i in 1..<widths.count where u <= widths[i].u {
            let a = widths[i - 1], b = widths[i]
            return a.w + (b.w - a.w) * (u - a.u) / (b.u - a.u)
        }
        return widths[widths.count - 1].w
    }

    /// 点列の中点を通る、角のない閉じた曲線
    private static func smooth(_ points: [CGPoint]) -> Path {
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        var path = Path()
        path.move(to: mid(points[points.count - 1], points[0]))
        for i in points.indices {
            path.addQuadCurve(to: mid(points[i], points[(i + 1) % points.count]), control: points[i])
        }
        path.closeSubpath()
        return path
    }
}
