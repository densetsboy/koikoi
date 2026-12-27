import SwiftUI

/// 背景を泳ぐ、文字でできた錦鯉。位置は時刻だけで決まる（状態なし）。
/// PWA/koi.js と同じ計算。片方を変えたらもう片方も合わせる。
struct KoikoiPond: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let start = Date()
    private static let gridStep: CGFloat = 22

    var body: some View {
        // 画面が隠れている間と「視差効果を減らす」設定では動かさない
        TimelineView(.animation(minimumInterval: 1.0 / 15.0,
                                paused: reduceMotion || scenePhase == .background)) { timeline in
            Canvas { context, size in
                drawFish(at: timeline.date.timeIntervalSince(Self.start), in: size, context: context)
            }
        }
        .opacity(Theme.koiOpacity(scheme))
        .background(grid)
        .background(Theme.bg(scheme))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var grid: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: 0, to: size.width, by: Self.gridStep) {
                lines.addRect(CGRect(x: x, y: 0, width: 1, height: size.height))
            }
            for y in stride(from: 0, to: size.height, by: Self.gridStep) {
                lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
            }
            context.fill(lines, with: .color(Theme.grid(scheme)))
        }
    }

    private func drawFish(at t: Double, in size: CGSize, context: GraphicsContext) {
        var glyphs: [Character: GraphicsContext.ResolvedText] = [:]
        // すでに文字を置いた升目。鯉が重なっても文字が二重にならない
        var taken = Set<Int>()
        for koi in KoikoiFish.school(in: size) {
            for mark in koi.marks(at: t, in: size, taken: &taken) {
                var glyph = glyphs[mark.character] ?? context.resolve(
                    Text(String(mark.character)).font(.system(size: 11, weight: .bold, design: .monospaced)))
                glyphs[mark.character] = glyph
                glyph.shading = .color(Theme.koi(mark.tone, scheme))
                context.draw(glyph, at: mark.point)
            }
        }
    }
}

enum KoikoiTone {
    case red, ink, pale, gold, shine, fin
}

struct KoikoiFish {
    enum Kind { case sanke, kohaku, ogon }

    struct Mark {
        let point: CGPoint
        let character: Character
        let tone: KoikoiTone
    }

    private struct Joint {
        let x, y: Double
        /// 尾の向き
        let bx, by: Double
    }

    /// 中心と半径は画面比。period は1周の秒数（負は逆回り）
    let cx, cy, rx, ry, phase, period, scale: Double
    let kind: Kind
    var length: Double = 0

    private static let cell = 8.0
    private static let segments = 20
    private static let tailSegments = 7

    // 文字の濃さ。胴の芯から縁、ひれの先へ向かって軽くなる
    private static let heavy: [Character] = Array("@#8&0%WGQBM$")
    private static let medium: [Character] = Array("zxseao*+")
    private static let light: [Character] = Array("~-;:,.'`")

    private static let all: [KoikoiFish] = [
        KoikoiFish(cx: 0.52, cy: 0.50, rx: 0.36, ry: 0.36, phase: 0.6, period: 118, scale: 1.00, kind: .sanke),
        KoikoiFish(cx: 0.40, cy: 0.56, rx: 0.42, ry: 0.34, phase: 3.4, period: -134, scale: 0.90, kind: .ogon),
        KoikoiFish(cx: 0.62, cy: 0.44, rx: 0.34, ry: 0.42, phase: 2.3, period: 126, scale: 0.80, kind: .kohaku),
        KoikoiFish(cx: 0.34, cy: 0.38, rx: 0.36, ry: 0.32, phase: 5.4, period: -112, scale: 0.94, kind: .kohaku),
        KoikoiFish(cx: 0.72, cy: 0.66, rx: 0.34, ry: 0.32, phase: 1.2, period: -140, scale: 1.06, kind: .ogon),
        KoikoiFish(cx: 0.50, cy: 0.72, rx: 0.46, ry: 0.30, phase: 4.6, period: 150, scale: 0.84, kind: .sanke)
    ]

    /// 頭(0)から尾の付け根(1)までの半幅。体長比
    private static let widths: [(u: Double, w: Double)] = [
        (0, 0.05), (0.06, 0.09), (0.16, 0.12), (0.32, 0.135),
        (0.5, 0.12), (0.72, 0.078), (0.9, 0.045), (1, 0.036)
    ]

    /// 画面の広さに合わせた匹数と大きさ
    static func school(in size: CGSize) -> [KoikoiFish] {
        let w = Double(size.width), h = Double(size.height)
        guard w > 0, h > 0 else { return [] }
        let base = min(max(min(w, h) * 0.34, 170), 250)
        let count = min(max(Int((w * h / 170_000).rounded()), 3), all.count)
        return all.prefix(count).map { koi in
            var k = koi
            k.length = base * koi.scale
            return k
        }
    }

    func marks(at t: Double, in size: CGSize, taken: inout Set<Int>) -> [Mark] {
        let joints = spine(at: t, in: size)
        let flap = 0.02 * sin(t * 1.7 + phase)
        let reach = length * 0.3
        let step = length / Double(Self.segments)
        let cell = Self.cell
        let minX = joints.map(\.x).min() ?? 0, maxX = joints.map(\.x).max() ?? 0
        let minY = joints.map(\.y).min() ?? 0, maxY = joints.map(\.y).max() ?? 0
        let x0 = max(0, Int(((minX - reach) / cell).rounded(.down)))
        let x1 = min(Int((Double(size.width) / cell).rounded(.up)), Int(((maxX + reach) / cell).rounded(.up)))
        let y0 = max(0, Int(((minY - reach) / cell).rounded(.down)))
        let y1 = min(Int((Double(size.height) / cell).rounded(.up)), Int(((maxY + reach) / cell).rounded(.up)))
        guard x0 < x1, y0 < y1 else { return [] }

        var marks: [Mark] = []
        for row in y0..<y1 {
            for column in x0..<x1 {
                let key = row * 4096 + column
                if taken.contains(key) { continue }
                let px = (Double(column) + 0.5) * cell
                let py = (Double(row) + 0.5) * cell
                var best = Double.infinity
                var nearest = 0
                for (j, joint) in joints.enumerated() {
                    let dx = px - joint.x, dy = py - joint.y
                    let q = dx * dx + dy * dy
                    if q < best { best = q; nearest = j }
                }
                if best > reach * reach { continue }
                let joint = joints[nearest]
                let along = (px - joint.x) * joint.bx + (py - joint.y) * joint.by
                if nearest == 0 && along < -step { continue }
                let u = Double(nearest) / Double(Self.segments) + along / length
                let v = ((py - joint.y) * joint.bx - (px - joint.x) * joint.by) / length
                let d = density(u, v, flap)
                if d <= 0 { continue }
                taken.insert(key)
                let set = d > 0.62 ? Self.heavy : d > 0.32 ? Self.medium : Self.light
                marks.append(Mark(point: CGPoint(x: px, y: py),
                                  character: set[Self.noise(column, row) % set.count],
                                  tone: tone(u, v, d)))
            }
        }
        return marks
    }

    /// 体の上の場所（u: 前後, v: 左右。体長比）から濃さ 0〜1 を返す。体の外は 0
    private func density(_ u: Double, _ v: Double, _ flap: Double) -> Double {
        let side = abs(v)
        if u <= 1 {
            let edge = side / Self.halfWidth(max(u, 0))
            if edge < 1 { return 1 - 0.45 * edge * edge * edge }
            // 胸びれと腹びれ。後ろへ流れる
            let pectoral = (side - 0.1) / (0.17 + flap)
            if pectoral > 0, pectoral < 1, abs(u - 0.26 - 0.16 * pectoral) < 0.075 {
                return 0.42 - 0.26 * pectoral
            }
            let pelvic = (side - 0.07) / 0.1
            if pelvic > 0, pelvic < 1, abs(u - 0.6 - 0.1 * pelvic) < 0.045 {
                return 0.36 - 0.2 * pelvic
            }
            return 0
        }
        // 尾びれ。先が二つに割れ、薄く消える
        let k = (u - 1) * Double(Self.segments) / Double(Self.tailSegments)
        if k > 1 || side > 0.045 + 0.15 * k || side < 0.13 * (k - 0.45) { return 0 }
        return 0.56 - 0.46 * k
    }

    /// 模様は体に貼りついて動く
    private func tone(_ u: Double, _ v: Double, _ d: Double) -> KoikoiTone {
        if kind == .ogon {
            return d < 0.5 || sin(u * 17 + v * 30 + phase) > 0.45 ? .shine : .gold
        }
        if d < 0.5 { return .fin }
        let red = sin(u * 11 + phase * 2) + 0.7 * sin(u * 6 - v * 21 + phase)
        let ink = sin(u * 19 + v * 25 + phase * 3) + 0.6 * sin(v * 34 - u * 9 + phase)
        if kind == .sanke, ink > 0.85 { return .ink }
        return red > -0.1 ? .red : .pale
    }

    /// 升目ごとに決まった乱数。鯉が動いても文字がちらつかない
    private static func noise(_ column: Int, _ row: Int) -> Int {
        let n = (Int32(truncatingIfNeeded: column) &* 73_856_093) ^ (Int32(truncatingIfNeeded: row) &* 19_349_663)
        return Int(UInt32(bitPattern: n ^ (n >> 13)) % 997)
    }

    private func position(at t: Double, in size: CGSize) -> (x: Double, y: Double) {
        let p = phase + t * 2 * Double.pi / period
        let x = cx + rx * cos(p) + 0.04 * sin(2 * p + phase)
        let y = cy + ry * sin(p) + 0.04 * cos(2 * p - phase)
        return (Double(size.width) * x, Double(size.height) * y)
    }

    /// 頭から尾へ、泳いできた道筋に沿って背骨を伸ばす
    private func spine(at t: Double, in size: CGSize) -> [Joint] {
        let step = length / Double(Self.segments)
        var (x, y) = position(at: t, in: size)
        var s = t
        var points: [(x: Double, y: Double)] = []
        for j in 0...(Self.segments + Self.tailSegments) {
            let a = position(at: s - 0.05, in: size), b = position(at: s + 0.05, in: size)
            let vx = (b.x - a.x) / 0.1, vy = (b.y - a.y) / 0.1
            let v = max(hypot(vx, vy), 1)
            let dx = vx / v, dy = vy / v
            let u = Double(j) / Double(Self.segments)
            let swing = sin(t * 2.6 + phase * 3 - u * 3.4)
            let wave = length * 0.07 * pow(u, 1.6) * swing
            points.append((x: x - dy * wave, y: y + dx * wave))
            x -= dx * step
            y -= dy * step
            s -= step / v
        }
        return points.indices.map { j in
            let a = points[max(0, j - 1)], b = points[min(points.count - 1, j + 1)]
            let l = max(hypot(b.x - a.x, b.y - a.y), 0.0001)
            return Joint(x: points[j].x, y: points[j].y, bx: (b.x - a.x) / l, by: (b.y - a.y) / l)
        }
    }

    private static func halfWidth(_ u: Double) -> Double {
        for i in 1..<widths.count where u <= widths[i].u {
            let a = widths[i - 1], b = widths[i]
            return a.w + (b.w - a.w) * (u - a.u) / (b.u - a.u)
        }
        return widths[widths.count - 1].w
    }
}
