import SwiftUI

// 안내 화면 전체를 채우는 지하철 그림(잇고가 직접 그린 그림).
// 정면에서 바라본 모습을 타일 한 장 한 장까지 세밀하게 그린다. 치수는 화면 너비 390 기준(u)이고 높이는 화면 비율로 잡는다.
// 위 30%쯤은 안내 띠에, 아래 21%쯤은 정보 띠에 가려지므로 중요한 그림은 그 사이에 둔다.
// 구도와 소품(노선도 광고판 · 나무 의자 · 분리수거함 · 둥근 기둥 · 소화전)은 잇고만의 것이다.

private enum P {
    static let amber = Color(hex: "#FFB400")
    static let ledGreen = Color(hex: "#7CFF8A")
    static let ledRed = Color(hex: "#FF5A4E")
}

// MARK: - 그리기 도구

/// 섞고 어둡게 할 수 있는 색
private struct RGB {
    let r: Double
    let g: Double
    let b: Double

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: String) {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x888888
        r = Double((v >> 16) & 0xFF) / 255
        g = Double((v >> 8) & 0xFF) / 255
        b = Double(v & 0xFF) / 255
    }

    func mix(_ o: RGB, _ t: Double) -> RGB {
        RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t)
    }

    func shade(_ k: Double) -> RGB {
        RGB(min(1, max(0, r * k)), min(1, max(0, g * k)), min(1, max(0, b * k)))
    }

    func color(_ a: Double = 1) -> Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

/// 16진수 색
private func hx(_ hex: String, _ a: Double = 1) -> Color {
    Color(hex: hex).opacity(a)
}

/// 0~255 값으로 쓰는 색
private func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
    Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
}

/// 그라디언트 한 점
private func st(_ location: Double, _ color: Color) -> Gradient.Stop {
    Gradient.Stop(color: color, location: CGFloat(location))
}

/// 늘 같은 무늬가 나오는 난수(타일 얼룩, 바닥 점박이)
private struct LCG {
    var s: UInt64
    init(seed: UInt64) { s = seed }
    mutating func next() -> Double {
        s = (s &* 1103515245 &+ 12345) & 0x7fffffff
        return Double(s) / Double(0x7fffffff)
    }
}

/// 값이 갑자기 바뀌어도 부드럽게 따라가게 한다(열차 진입, 창밖 전환)
private final class Smoother {
    var value: Double?
    var last: Double?

    func step(to target: Double, at t: Double, rate: Double) -> Double {
        guard let v = value, let l = last else {
            value = target
            last = t
            return target
        }
        let dt = max(0, min(t - l, 0.2))
        let next = v + (target - v) * min(1, dt * rate)
        value = next
        last = t
        return next
    }
}

/// 창밖 스크롤 위치를 속도에 맞춰 누적한다(속도가 바뀌어도 튀지 않게).
private final class Scroller {
    var position: Double = 0
    var last: Double?
    func advance(to t: Double, speed: Double) -> Double {
        if let last { position += max(0, min(t - last, 0.2)) * speed }
        last = t
        return position
    }
}

/// 붓: 네모 · 둥근 네모 · 그라디언트 · 원 · 선. 소실점을 기준으로 깊이만큼 키워 그릴 수 있다(깊이 1 = 맞은편 벽, 클수록 우리 쪽).
private struct Brush {
    let ctx: GraphicsContext
    let size: CGSize
    let u: Double
    let vx: Double
    let vy: Double

    init(_ ctx: GraphicsContext, _ size: CGSize, vanishY: Double = 0.47) {
        self.ctx = ctx
        self.size = size
        u = Double(size.width) / 390
        vx = Double(size.width) / 2
        vy = (Double(size.height) * vanishY).rounded()
    }

    private init(ctx: GraphicsContext, size: CGSize, u: Double, vx: Double, vy: Double) {
        self.ctx = ctx
        self.size = size
        self.u = u
        self.vx = vx
        self.vy = vy
    }

    var w: Double { Double(size.width) }
    var h: Double { Double(size.height) }

    func on(_ other: GraphicsContext) -> Brush {
        Brush(ctx: other, size: size, u: u, vx: vx, vy: vy)
    }

    /// 벽 좌표 x가 깊이 s에서 화면에 놓이는 자리
    func px(_ x: Double, _ s: Double) -> Double { vx + (x - vx) * s }
    func py(_ y: Double, _ s: Double) -> Double { vy + (y - vy) * s }

    /// 벽 좌표로 그리면 깊이 s만큼 앞으로 나와 보이는 붓
    func at(_ s: Double) -> Brush {
        var c = ctx
        c.translateBy(x: CGFloat(vx), y: CGFloat(vy))
        c.scaleBy(x: CGFloat(s), y: CGFloat(s))
        c.translateBy(x: CGFloat(-vx), y: CGFloat(-vy))
        return on(c)
    }

    func poly(_ pts: [(Double, Double)]) -> Path {
        var p = Path()
        for (i, pt) in pts.enumerated() {
            let q = CGPoint(x: pt.0, y: pt.1)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    func quad(_ pts: [(Double, Double)], _ c: Color) {
        ctx.fill(poly(pts), with: .color(c))
    }

    /// 깊이 s0에서 s1까지 튀어나온 상자의 보이는 옆면·윗면·밑면(앞면은 at(s1)로 따로 그린다)
    func sides(_ x: Double, _ y: Double, _ w: Double, _ h: Double, from s0: Double, to s1: Double, side: Color, top: Color, bottom: Color) {
        let ax0 = px(x, s0), ay0 = py(y, s0), ax1 = px(x + w, s0), ay1 = py(y + h, s0)
        let bx0 = px(x, s1), by0 = py(y, s1), bx1 = px(x + w, s1), by1 = py(y + h, s1)
        if bx0 > ax0 { quad([(ax0, ay0), (bx0, by0), (bx0, by1), (ax0, ay1)], side) }
        if bx1 < ax1 { quad([(ax1, ay0), (bx1, by0), (bx1, by1), (ax1, ay1)], side) }
        if by0 > ay0 { quad([(ax0, ay0), (ax1, ay0), (bx1, by0), (bx0, by0)], top) }
        if by1 < ay1 { quad([(ax0, ay1), (ax1, ay1), (bx1, by1), (bx0, by1)], bottom) }
    }

    /// 화면 높이의 비율을 좌표로
    func y(_ f: Double) -> Double { (h * f).rounded() }

    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: CGFloat(r))
    }

    /// 위쪽과 아래쪽 모서리 둥글기가 다른 네모
    func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double, top: Double, bottom: Double) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h),
             cornerRadii: RectangleCornerRadii(topLeading: CGFloat(top), bottomLeading: CGFloat(bottom),
                                               bottomTrailing: CGFloat(bottom), topTrailing: CGFloat(top)))
    }

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
        ctx.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(c))
    }

    func rrect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ c: Color) {
        ctx.fill(round(x, y, w, h, r), with: .color(c))
    }

    func fill(_ path: Path, _ c: Color) {
        ctx.fill(path, with: .color(c))
    }

    /// 두 점 사이 그라디언트로 채운다
    func grad(_ path: Path, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ stops: [Gradient.Stop]) {
        ctx.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x0, y: y0), endPoint: CGPoint(x: x1, y: y1)))
    }

    /// 네모를 위에서 아래로 그라디언트
    func vgrad(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ stops: [Gradient.Stop]) {
        grad(Path(CGRect(x: x, y: y, width: w, height: h)), 0, y, 0, y + h, stops)
    }

    /// 네모를 왼쪽에서 오른쪽으로 그라디언트
    func hgrad(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ stops: [Gradient.Stop]) {
        grad(Path(CGRect(x: x, y: y, width: w, height: h)), x, 0, x + w, 0, stops)
    }

    func dot(_ cx: Double, _ cy: Double, _ r: Double, _ c: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(c))
    }

    func oval(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ c: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)), with: .color(c))
    }

    /// 고운 입자(필름 느낌)
    func grain(in area: CGRect) {
        var rng = LCG(seed: 31337)
        var light = Path()
        var dark = Path()
        for _ in 0..<2400 {
            let x = Double(area.minX) + rng.next() * Double(area.width)
            let y = Double(area.minY) + rng.next() * Double(area.height)
            if rng.next() > 0.5 { light.addRect(box(x, y, 1, 1)) } else { dark.addRect(box(x, y, 1, 1)) }
        }
        ctx.fill(light, with: .color(.white.opacity(0.05)))
        ctx.fill(dark, with: .color(rgb(30, 20, 10, 0.05)))
    }

    /// 흐리게 번진 그림자나 빛을 그린다
    func soft(_ radius: Double, _ draw: (Brush) -> Void) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: CGFloat(radius)))
            draw(on(layer))
        }
    }

    func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ c: Color, _ width: Double, round: Bool = false) {
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        p.addLine(to: CGPoint(x: x1, y: y1))
        ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: CGFloat(width), lineCap: round ? .round : .butt))
    }

    /// 둥글게 번지는 빛(네모 안에만)
    func glow(_ cx: Double, _ cy: Double, from r0: Double, to r1: Double, _ stops: [Gradient.Stop], in rect: CGRect) {
        ctx.fill(Path(rect), with: .radialGradient(Gradient(stops: stops), center: CGPoint(x: cx, y: cy),
                                                    startRadius: CGFloat(r0), endRadius: CGFloat(r1)))
    }
}

/// 저녁 7시~아침 6시는 밤 승강장
private func isNight(_ date: Date) -> Bool {
    let hour = KST.calendar.component(.hour, from: date)
    return hour >= 19 || hour < 6
}

/// 승강장 천장에 매달린 전광판(검은 판 · 점으로 찍힌 글자 느낌)
private struct LEDPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#0B0C0E"))
            .overlay {
                Canvas { ctx, size in
                    var grid = Path()
                    var x: CGFloat = 0
                    while x < size.width {
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                        x += 2
                    }
                    var y: CGFloat = 0
                    while y < size.height {
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                        y += 2
                    }
                    ctx.stroke(grid, with: .color(.black.opacity(0.38)), lineWidth: 0.5)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color(hex: "#33373C"), lineWidth: 2.5))
            .shadow(color: Color(hex: "#281E0A").opacity(0.35), radius: 4, y: 3)
    }
}

// MARK: - 승강장

/// 승강장: 타일 벽은 우리를 정면으로 보고(깊이 1), 나머지는 저마다의 깊이(1보다 크면 우리 쪽)에 놓인 작은 무대.
/// 물건은 "벽 좌표"(벽에 붙어 있고 발이 바닥선에 닿은 것처럼)로 그리고, 깊이만큼 소실점 기준으로 키워 앞으로 꺼낸다.
/// 타일 벽(포인트 타일)과 노선색 띠 · 노선도 광고판 · 원목 의자 · 화분 · 둥근 타일 기둥 · 자판기 · 꼬마전구 ·
/// 천장 보와 매달린 등·전광판 · 점자 블록 · 승강장 끝돌 · 위에서 내려다본 선로
private enum PlatformArt {
    static let top = 0.24
    static let ceil = 0.372
    static let floor = 0.572
    static let end = 0.87
    static let band = 0.513
    static let vanish = 0.47
    // 바닥을 따라 우리 쪽으로 나온 깊이
    static let sTact = 1.86
    static let sEdge = 2.12
    static let sFace = 2.3
    static let sLamp = 1.9
    static let sBoard = 1.4

    static func brush(_ ctx: GraphicsContext, _ size: CGSize) -> Brush {
        Brush(ctx, size, vanishY: vanish)
    }

    /// 매달린 전광판 앞면 자리
    static func boardRect(_ size: CGSize) -> CGRect {
        let u = Double(size.width) / 390
        let vx = Double(size.width) / 2
        let vy = (Double(size.height) * vanish).rounded()
        let y = (Double(size.height) * ceil).rounded() + 12 * u
        return CGRect(x: vx + (136 * u - vx) * sBoard, y: vy + (y - vy) * sBoard, width: 118 * u * sBoard, height: 25 * u * sBoard)
    }

    /// 벽에 붙은 역명판 자리
    static func signRect(_ size: CGSize) -> CGRect {
        let u = Double(size.width) / 390
        let vx = Double(size.width) / 2
        let vy = (Double(size.height) * vanish).rounded()
        let y = (Double(size.height) * 0.452).rounded()
        let s = 1.025
        return CGRect(x: vx + (128 * u - vx) * s, y: vy + (y - vy) * s, width: 134 * u * s, height: 24 * u * s)
    }

    static func scene(_ ctx: GraphicsContext, size: CGSize, tint: RGB, night: Bool) {
        let b = brush(ctx, size)
        var rng = LCG(seed: 4242)
        wall(b, tint: tint, rng: &rng)
        ceiling(b)
        fairyLights(b)
        ground(b, tint: tint, rng: &rng)
        lightBox(b, tint: tint)
        vending(b)
        plant(b, x: 108 * b.u, depth: 1.12, scale: 0.6)
        bench(b)
        plant(b, x: 250 * b.u, depth: 1.32, scale: 0.92)
        column(b, tint: tint, rng: &rng)
        lamps(b)
        boardBox(b)
        lighting(b, night: night)
    }

    /// 타일 벽: 한 장씩 밝기가 조금 다르고 위아래로 그늘이 진다
    private static func wall(_ b: Brush, tint: RGB, rng: inout LCG) {
        let u = b.u, w = b.w
        let yCeil = b.y(ceil), yFloor = b.y(floor)
        let tile = 13 * u
        b.rect(0, yCeil, w, yFloor - yCeil, hx("#D8C6A4"))
        let cream = RGB(hex: "#F3E5C8")
        var bevel = Path()
        var shadeLine = Path()
        var stains = Path()
        for ty in stride(from: yCeil, to: yFloor, by: tile) {
            for tx in stride(from: -tile * 0.5, to: w, by: tile) {
                let v = (rng.next() - 0.5) * 0.05
                b.rect(tx + 0.6, ty + 0.6, tile - 1.2, tile - 1.2, cream.shade(1 + v).color())
                bevel.addRect(b.box(tx + 0.6, ty + 0.6, tile - 1.2, 1))
                shadeLine.addRect(b.box(tx + 0.6, ty + tile - 1.6, tile - 1.2, 1))
                if rng.next() > 0.93 { stains.addRect(b.box(tx + 2, ty + 2, tile - 4, tile - 4)) }
            }
        }
        b.fill(bevel, .white.opacity(0.35))
        b.fill(shadeLine, rgb(120, 100, 70, 0.10))
        b.fill(stains, rgb(170, 150, 110, 0.07))
        // 드문드문 놓인 파스텔 포인트 타일
        let accents = [hx("#F6C9C0"), hx("#CFE3F2"), hx("#F7E3A8"), tint.mix(RGB(hex: "#FFFFFF"), 0.55).color()]
        var accentShine = Path()
        var row = 0
        for ty in stride(from: yCeil, to: yFloor, by: tile) {
            var col = 0
            for tx in stride(from: -tile * 0.5, to: w, by: tile) {
                if (row * 3 + col) % 7 == 0 && row % 2 == 0 {
                    b.rect(tx + 0.6, ty + 0.6, tile - 1.2, tile - 1.2, accents[(row + col) % accents.count])
                    accentShine.addRect(b.box(tx + 0.6, ty + 0.6, tile - 1.2, 1))
                }
                col += 1
            }
            row += 1
        }
        b.fill(accentShine, .white.opacity(0.5))
        // 노선색 작은 타일 두 줄
        let bandY = b.y(band)
        let small = tile / 2
        var shine = Path()
        for r in 0..<2 {
            for tx in stride(from: -small * 0.5, to: w, by: small) {
                let y = bandY + Double(r) * small
                b.rect(tx + 0.5, y + 0.5, small - 1, small - 1, tint.shade(0.92 + rng.next() * 0.2).color())
                shine.addRect(b.box(tx + 0.5, y + 0.5, small - 1, 0.8))
            }
        }
        b.fill(shine, .white.opacity(0.3))
        // 세월의 흔적: 천장 턱 아래로 흘러내린 옅은 얼룩
        let drips: [(Double, Double, Double)] = [(52, 46, 0.10), (118, 30, 0.07), (203, 58, 0.09), (286, 34, 0.08), (351, 50, 0.10)]
        for drip in drips {
            b.vgrad(drip.0 * u, yCeil, 5 * u, drip.1 * u, [st(0, rgb(120, 90, 50, drip.2)), st(1, rgb(120, 90, 50, 0))])
        }
        b.rect(0, yFloor - 6 * u, w, 6 * u, hx("#8E8676"))
        b.rect(0, yFloor - 6 * u, w, 1, .white.opacity(0.3))
        b.vgrad(0, yCeil, w, yFloor - yCeil,
                [st(0, rgb(60, 45, 20, 0.30)), st(0.16, rgb(60, 45, 20, 0)), st(0.7, rgb(60, 45, 20, 0)), st(1, rgb(60, 45, 20, 0.22))])
    }

    /// 천장: 우리 쪽으로 다가오는 면. 이음선이 소실점으로 모이고, 보와 배관은 가까울수록 굵다.
    private static func ceiling(_ b: Brush) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yCeil = b.y(ceil)
        b.vgrad(0, yTop, w, yCeil - yTop, [st(0, hx("#4F4B44")), st(1, hx("#8C8679"))])
        for x in stride(from: -40 * u, to: w + 40 * u, by: 30 * u) {
            b.line(x, yCeil, b.px(x, 3), b.py(yCeil, 3), .black.opacity(0.22), 1)
        }
        // 보: 아래에서 본 밑면과 앞면
        for s in [1.22, 1.55, 1.95, 2.45] {
            let y0 = b.py(yCeil, s), y1 = b.py(yCeil, s + 0.09)
            let drop = 5 * u * s
            b.rect(0, y1, w, y0 - y1, hx("#A39C8D"))
            b.vgrad(0, y0, w, drop, [st(0, hx("#D9D1C0")), st(1, hx("#B5AD9C"))])
            b.rect(0, y0 + drop, w, 2 * u, .black.opacity(0.22))
        }
        for s in [1.38, 1.75] {
            let y = b.py(yCeil + 3 * u, s)
            b.rect(0, y, w, 2.4 * u * s, hx("#9CA1A7"))
            b.rect(0, y, w, 1, .white.opacity(0.45))
            b.rect(0, y + 2.4 * u * s, w, 1.5 * u, .black.opacity(0.25))
        }
        b.vgrad(0, yCeil, w, 18 * u, [st(0, rgb(50, 38, 18, 0.36)), st(1, rgb(50, 38, 18, 0))])
    }

    /// 안쪽으로 물러나는 바닥 돌판 · 노란 점자 블록 · 승강장 끝돌 · 승강장 옆면 · 위에서 내려다본 선로
    private static func ground(_ b: Brush, tint: RGB, rng: inout LCG) {
        let u = b.u, w = b.w
        let yFloor = b.y(floor), yEnd = b.y(end)
        let yTact = b.py(yFloor, sTact), yEdge = b.py(yFloor, sEdge), yFace = b.py(yFloor, sFace)
        let yBed = yFace + 30 * u
        let depth = yTact - yFloor
        b.vgrad(0, yFloor, w, depth, [st(0, hx("#ADA89D")), st(1, hx("#DAD5CA"))])
        let joint = rgb(90, 84, 72, 0.4)
        for x in stride(from: -200 * u, to: w + 200 * u, by: 38 * u) {
            b.line(x, yFloor, b.px(x, sTact), yTact, joint, 1)
        }
        for s in [1.14, 1.3, 1.5, 1.72] {
            b.rect(0, b.py(yFloor, s), w, 1, rgb(90, 84, 72, 0.34))
        }
        var light = Path()
        var dark = Path()
        for _ in 0..<520 {
            let x = rng.next() * w
            let y = yFloor + rng.next() * depth
            if rng.next() > 0.5 { light.addRect(b.box(x, y, 1, 1)) } else { dark.addRect(b.box(x, y, 1, 1)) }
        }
        b.fill(light, .white.opacity(0.35))
        b.fill(dark, rgb(70, 64, 54, 0.25))
        // 벽 아래를 따라 번갈아 놓인 테두리 타일
        let b0 = 1.04, b1 = 1.1
        let borderA = tint.mix(RGB(hex: "#FFFFFF"), 0.35).color()
        let borderB = hx("#F6EEDC")
        var k = 0
        for x in stride(from: -200 * u, to: w + 200 * u, by: 13 * u) {
            b.quad([(b.px(x, b0), b.py(yFloor, b0)), (b.px(x + 13 * u, b0), b.py(yFloor, b0)),
                    (b.px(x + 13 * u, b1), b.py(yFloor, b1)), (b.px(x, b1), b.py(yFloor, b1))], k % 2 == 1 ? borderA : borderB)
            k += 1
        }
        b.rect(0, b.py(yFloor, b0), w, 0.8, rgb(90, 84, 72, 0.45))
        b.rect(0, b.py(yFloor, b1), w, 0.8, rgb(90, 84, 72, 0.45))
        b.vgrad(0, yFloor, w, 14 * u, [st(0, rgb(50, 40, 20, 0.42)), st(1, rgb(50, 40, 20, 0))])
        // 점자 블록
        b.rect(0, yTact, w, yEdge - yTact, hx("#EDBE2B"))
        b.rect(0, yTact, w, 1, rgb(255, 245, 200, 0.8))
        b.rect(0, yEdge - 1, w, 1, rgb(140, 100, 0, 0.5))
        var bumpShade = Path()
        var bump = Path()
        for x in stride(from: -200 * u, to: w + 200 * u, by: 13 * u) {
            b.line(b.px(x, sTact), yTact, b.px(x, sEdge), yEdge, rgb(150, 110, 0, 0.5), 1)
            for i in 0..<4 {
                for j in 0..<3 {
                    let s = sTact + (sEdge - sTact) * (0.2 + Double(j) * 0.3)
                    let px = b.px(x + (1.8 + Double(i) * 3.1) * u, s)
                    let py = b.py(yFloor, s)
                    let r = 0.75 * u * s
                    bumpShade.addEllipse(in: b.box(px - r * 1.15, py + 0.7 - r * 0.75, r * 2.3, r * 1.5))
                    bump.addEllipse(in: b.box(px - r, py - r * 0.65, r * 2, r * 1.3))
                }
            }
        }
        b.fill(bumpShade, hx("#C99A0C"))
        b.fill(bump, hx("#FFE27A"))
        // 끝돌(윗면과 앞 모서리)
        b.vgrad(0, yEdge, w, yFace - yEdge, [st(0, hx("#D9D6CF")), st(1, hx("#BEBBB3"))])
        for x in stride(from: -200 * u, to: w + 200 * u, by: 22 * u) {
            b.line(b.px(x, sEdge), yEdge, b.px(x, sFace), yFace, rgb(60, 58, 52, 0.45), 1)
        }
        b.rect(0, yEdge, w, 1, .white.opacity(0.55))
        b.rect(0, yFace - 2 * u, w, 2 * u, hx("#F2F2EE"))
        // 선로로 떨어지는 승강장 옆면
        b.vgrad(0, yFace, w, yBed - yFace, [st(0, hx("#2E3034")), st(0.5, hx("#4E5156")), st(1, hx("#35373B"))])
        for x in stride(from: 10 * u, to: w, by: 52 * u) {
            b.rect(x, yFace + 3 * u, 1, yBed - yFace - 3 * u, .black.opacity(0.25))
        }
        b.rect(0, yFace, w, 4 * u, .black.opacity(0.4))
        // 위에서 본 선로: 콘크리트 바닥, 부채꼴로 벌어지는 침목, 레일 둘(먼 것은 가늘고 가까운 것은 굵다)
        b.vgrad(0, yBed, w, yEnd - yBed, [st(0, hx("#41454A")), st(0.25, hx("#6A6F75")), st(1, hx("#5C6066"))])
        var grainLight = Path()
        var grainDark = Path()
        for _ in 0..<600 {
            let x = rng.next() * w
            let y = yBed + rng.next() * (yEnd - yBed)
            if rng.next() > 0.5 { grainLight.addRect(b.box(x, y, 1.3, 1)) } else { grainDark.addRect(b.box(x, y, 1.3, 1)) }
        }
        b.fill(grainLight, .white.opacity(0.10))
        b.fill(grainDark, .black.opacity(0.18))
        b.vgrad(0, yBed, w, 14 * u, [st(0, .black.opacity(0.45)), st(1, .black.opacity(0))])
        let railFar = yBed + 16 * u, railNear = yBed + 62 * u
        let sTop = railFar - 7 * u, sBottom = railNear + 13 * u
        func ray(_ x: Double, _ y: Double) -> Double {
            b.vx + (x - b.vx) * (y - b.vy) / (sBottom - b.vy)
        }
        var sleeperShade = Path()
        for x in stride(from: -400 * u, to: w + 400 * u, by: 40 * u) {
            let sleeper = b.poly([(ray(x, sTop), sTop), (ray(x + 19 * u, sTop), sTop), (x + 19 * u, sBottom), (x, sBottom)])
            b.grad(sleeper, 0, sTop, 0, sBottom, [st(0, hx("#7A7F86")), st(1, hx("#989DA4"))])
            sleeperShade.addPath(b.poly([(ray(x + 19 * u, sTop), sTop), (ray(x + 22 * u, sTop), sTop), (x + 22 * u, sBottom), (x + 19 * u, sBottom)]))
        }
        b.fill(sleeperShade, .black.opacity(0.28))
        let rails: [(Double, Double)] = [(railFar, 3.6), (railNear, 6)]
        for rail in rails {
            let ry = rail.0, th = rail.1 * u
            b.rect(0, ry + th, w, th * 0.55, .black.opacity(0.42))
            b.rect(0, ry, w, th, hx("#9BA1A8"))
            b.rect(0, ry, w, th * 0.3, hx("#EEF1F3"))
            b.rect(0, ry + th * 0.72, w, th * 0.28, hx("#565B62"))
            for x in stride(from: -400 * u, to: w + 400 * u, by: 40 * u) {
                let px = ray(x + 5 * u, ry)
                b.rect(px, ry - th * 0.5, th * 1.6, th * 0.5, hx("#33373C"))
                b.rect(px, ry + th, th * 1.6, th * 0.5, hx("#33373C"))
            }
        }
    }

    /// 벽에서 튀어나온 광고판(오른쪽 옆면이 보인다): 잇고 노선도 그림
    private static func lightBox(_ b: Brush, tint: RGB) {
        let u = b.u
        let x = 22 * u, y = b.y(0.398), w = 84 * u
        let h = b.y(0.548) - y
        let s1 = 1.07
        b.soft(5) { s in
            s.rect(x + 8 * u, y + 9 * u, w, h, rgb(50, 38, 18, 0.38))
        }
        b.sides(x, y, w, h, from: 1, to: s1, side: hx("#727980"), top: hx("#8B9198"), bottom: hx("#555B62"))
        let f = b.at(s1)
        f.vgrad(x, y, w, h, [st(0, hx("#DDE1E5")), st(0.5, hx("#B2B8BE")), st(1, hx("#8D939A"))])
        f.rect(x + 4 * u, y + 4 * u, w - 8 * u, h - 8 * u, hx("#FFF8EA"))
        f.rect(x + 4 * u, y + 4 * u, w - 8 * u, 10 * u, tint.mix(RGB(hex: "#FFFFFF"), 0.25).color())
        f.rect(x + 9 * u, y + 7.5 * u, 26 * u, 3 * u, .white.opacity(0.9))
        let ox = x + 9 * u, oy = y + 20 * u
        let colors = ["#58B77A", "#F0975A", "#5FB3D9", "#9B7CC4", "#E57AA8"]
        let routes: [[(Double, Double)]] = [
            [(0, 10), (20, 10), (32, 22), (60, 22)],
            [(6, 0), (6, 30), (18, 42), (66, 42)],
            [(0, 54), (30, 54), (44, 40), (44, 4)],
            [(58, 0), (58, 34), (40, 52), (40, 66)],
            [(0, 34), (68, 34)],
        ]
        for (i, route) in routes.enumerated() {
            // 손으로 그린 듯 모서리를 둥글려 잇는다
            func at(_ k: Int) -> CGPoint { CGPoint(x: ox + route[k].0 * u, y: oy + route[k].1 * u) }
            var p = Path()
            p.move(to: at(0))
            if route.count > 2 {
                for k in 1..<(route.count - 1) {
                    let a = at(k), c = at(k + 1)
                    p.addQuadCurve(to: CGPoint(x: (a.x + c.x) / 2, y: (a.y + c.y) / 2), control: a)
                }
            }
            p.addLine(to: at(route.count - 1))
            f.ctx.stroke(p, with: .color(hx(colors[i])), style: StrokeStyle(lineWidth: CGFloat(2.6 * u), lineCap: .round, lineJoin: .round))
        }
        let stops: [(Double, Double)] = [(20, 10), (6, 30), (44, 40), (58, 34), (32, 22), (18, 42), (40, 52), (30, 54), (6, 10), (44, 22), (58, 22)]
        for stop in stops {
            let r = 2.3 * u
            let circle = Path(ellipseIn: b.box(ox + stop.0 * u - r, oy + stop.1 * u - r, r * 2, r * 2))
            f.fill(circle, .white)
            f.ctx.stroke(circle, with: .color(hx("#3A3A3A")), lineWidth: CGFloat(1 * u))
        }
        f.grad(Path(b.box(x + 4 * u, y + 4 * u, w - 8 * u, h - 8 * u)), x, y, x + w, y + h,
               [st(0, .white.opacity(0.28)), st(0.3, .white.opacity(0)), st(1, .white.opacity(0.06))])
    }

    /// 벽 오른쪽에 기대 선 불 켜진 자판기(깊이 1 → 1.12)
    private static func vending(_ b: Brush) {
        let u = b.u
        let yFloor = b.y(floor)
        let x = b.w - 62 * u, w = 34 * u
        let y = yFloor - 62 * u, h = 62 * u
        let s1 = 1.12
        b.soft(5) { s in
            s.rect(x - 7 * u, y + 8 * u, w, h, rgb(50, 38, 18, 0.36))
        }
        b.sides(x, y, w, h, from: 1, to: s1, side: hx("#2F6E8E"), top: hx("#3C87AC"), bottom: hx("#24566F"))
        let f = b.at(s1)
        f.grad(b.round(x, y, w, h, 2 * u), x, 0, x + w, 0, [st(0, hx("#3A8DB5")), st(0.5, hx("#4FA6CF")), st(1, hx("#3A8DB5"))])
        f.rrect(x + 3 * u, y + 3 * u, w - 6 * u, 7 * u, 1.5 * u, hx("#F7FBFF"))
        f.rect(x + 6 * u, y + 5.5 * u, 12 * u, 2 * u, hx("#3A8DB5"))
        // 불 켜진 진열창과 음료 세 줄
        f.rrect(x + 3 * u, y + 12 * u, w - 6 * u, 30 * u, 1.5 * u, hx("#FFF6DC"))
        let cans = ["#E8554E", "#F2A93B", "#58B77A", "#5FB3D9", "#9B7CC4", "#F27BA8"]
        for r in 0..<3 {
            f.rect(x + 3 * u, y + 21 * u + Double(r) * 10 * u, w - 6 * u, 1, rgb(120, 90, 50, 0.35))
            for i in 0..<5 {
                let cx = x + 5 * u + Double(i) * 5.2 * u
                let cy = y + 14 * u + Double(r) * 10 * u
                f.rrect(cx, cy, 3.6 * u, 7 * u, 1 * u, hx(cans[(r * 2 + i) % 6]))
                f.rect(cx + 0.5 * u, cy + 1 * u, 0.8 * u, 5 * u, .white.opacity(0.55))
            }
        }
        f.grad(Path(b.box(x + 3 * u, y + 12 * u, w - 6 * u, 30 * u)), x, y + 12 * u, x + w, y + 42 * u,
               [st(0, .white.opacity(0.35)), st(0.3, .white.opacity(0)), st(1, .white.opacity(0.08))])
        // 단추, 동전 구멍, 꺼내는 곳
        for i in 0..<5 {
            f.dot(x + 6 * u + Double(i) * 5.4 * u, y + 46 * u, 1.3 * u, hx(i % 2 == 1 ? "#FFD98A" : "#BFE6FF"))
        }
        f.rrect(x + w - 9 * u, y + 49 * u, 5 * u, 6 * u, 1 * u, hx("#24566F"))
        f.rect(x + w - 7.5 * u, y + 51 * u, 2 * u, 0.8 * u, hx("#DDEFF8"))
        f.rrect(x + 4 * u, y + 52 * u, w - 16 * u, 7 * u, 1.5 * u, hx("#1E4860"))
        f.rect(x + 5 * u, y + 53 * u, w - 18 * u, 1, .white.opacity(0.3))
    }

    /// 자판기 불빛이 번지는 자리
    private static func vendingGlow(_ b: Brush) -> CGPoint {
        let u = b.u
        let x = b.w - 62 * u + 17 * u
        let y = b.y(floor) - 62 * u + 27 * u
        return CGPoint(x: b.px(x, 1.12), y: b.py(y, 1.12))
    }

    /// 화분: 흙빛 화분에서 잎이 부채처럼 퍼진다
    private static func plant(_ b: Brush, x px: Double, depth: Double, scale: Double) {
        let yFloor = b.y(floor)
        let m = b.u * scale
        b.soft(3) { s in
            s.oval(b.px(px + 3 * m, depth), b.py(yFloor + 0.5 * m, depth), 11 * m * depth, 3 * m * depth, rgb(50, 38, 18, 0.36))
        }
        let f = b.at(depth)
        let leaves: [(Double, Double, Double)] = [(-0.9, 30, 0.34), (-0.45, 38, 0.3), (0, 42, 0.28), (0.5, 36, 0.3), (0.95, 28, 0.34), (-0.2, 26, 0.4), (0.3, 24, 0.4)]
        let baseY = yFloor - 15 * m
        for (i, leaf) in leaves.enumerated() {
            let angle = leaf.0, length = leaf.1 * m
            let tx = px + sin(angle) * length
            let ty = yFloor - 16 * m - cos(angle) * length
            let nx = cos(angle) * length * leaf.2
            let ny = sin(angle) * length * leaf.2
            let midX = (px + tx) / 2, midY = (baseY + ty) / 2
            var shape = Path()
            shape.move(to: CGPoint(x: px, y: baseY))
            shape.addQuadCurve(to: CGPoint(x: tx, y: ty), control: CGPoint(x: midX - nx, y: midY - ny))
            shape.addQuadCurve(to: CGPoint(x: px, y: baseY), control: CGPoint(x: midX + nx, y: midY + ny))
            shape.closeSubpath()
            let dark = i % 2 == 1 ? "#3E8E55" : "#2F7A48"
            let light = i % 2 == 1 ? "#7CC58A" : "#5FB172"
            f.grad(shape, px, baseY, tx, ty, [st(0, hx(dark)), st(1, hx(light))])
            f.line(px, baseY, tx, ty, .white.opacity(0.35), 0.7)
        }
        let pot = b.poly([(px - 8 * m, yFloor - 16 * m), (px + 8 * m, yFloor - 16 * m), (px + 6 * m, yFloor), (px - 6 * m, yFloor)])
        f.grad(pot, px - 8 * m, 0, px + 8 * m, 0, [st(0, hx("#B5673F")), st(0.4, hx("#E0926A")), st(1, hx("#9E5632"))])
        f.grad(b.round(px - 9 * m, yFloor - 18.5 * m, 18 * m, 4 * m, 1.2 * m), px - 9 * m, 0, px + 9 * m, 0,
               [st(0, hx("#C4754B")), st(0.4, hx("#EDA47C")), st(1, hx("#AA5F38"))])
    }

    /// 천장 턱 아래 늘어뜨린 꼬마전구
    private static func fairyLights(_ b: Brush) {
        let u = b.u
        let y0 = b.y(ceil) + 5 * u
        let sag = 9 * u
        let colors = ["#FFE9A8", "#FFD08A", "#FFF3D0", "#FFC7A0"]
        var n = 0
        for x0 in stride(from: -10 * u, to: b.w, by: 58 * u) {
            let x1 = x0 + 58 * u
            var wire = Path()
            wire.move(to: CGPoint(x: x0, y: y0))
            wire.addQuadCurve(to: CGPoint(x: x1, y: y0), control: CGPoint(x: (x0 + x1) / 2, y: y0 + sag * 2))
            b.ctx.stroke(wire, with: .color(rgb(70, 60, 50, 0.7)), lineWidth: 0.9)
            b.rect(x0 - 1 * u, y0 - 2 * u, 2 * u, 3 * u, hx("#6E665A"))
            for i in 1..<6 {
                let f = Double(i) / 6
                let bx = x0 + (x1 - x0) * f
                let by = y0 + sag * 4 * f * (1 - f) + 1.5 * u
                b.glow(bx, by, from: 0, to: 5 * u, [st(0, rgb(255, 214, 130, 0.4)), st(1, rgb(255, 214, 130, 0))], in: b.box(bx - 5 * u, by - 5 * u, 10 * u, 10 * u))
                b.oval(bx, by, 1.9 * u, 2.5 * u, hx(colors[n % 4]))
                n += 1
            }
        }
    }

    /// 어두운 쇠 틀 위의 원목 살 의자: 등받이는 깊이 1.17, 앞 모서리는 깊이 1.42. 따뜻한 조명이 나뭇결에 비친다.
    private static func bench(_ b: Brush) {
        let u = b.u
        let yFloor = b.y(floor)
        let x = 122 * u, w = 112 * u
        let seat = yFloor - 23 * u
        let sb = 1.17, sf = 1.42
        let woodStops = [st(0, hx("#E9B77A")), st(0.45, hx("#CF9456")), st(1, hx("#A66E38"))]
        b.soft(6) { s in
            s.quad([(b.px(x - 6 * u, sb), b.py(yFloor, sb)), (b.px(x + w + 12 * u, sb), b.py(yFloor, sb)),
                    (b.px(x + w + 16 * u, sf + 0.06), b.py(yFloor, sf + 0.06)), (b.px(x - 4 * u, sf + 0.06), b.py(yFloor, sf + 0.06))],
                   rgb(50, 34, 14, 0.42))
            s.rect(b.px(x, sb) + 8 * u, b.py(seat - 29 * u, sb) + 7 * u, w * sb, 32 * u * sb, rgb(60, 42, 18, 0.26))
        }
        // 뒤쪽: 뒷다리, 어두운 기둥, 등받이 살 넷
        let back = b.at(sb)
        for fx in [x + 5 * u, x + w - 8 * u] {
            back.rect(fx, seat, 3 * u, yFloor - seat, hx("#2E3236"))
        }
        for fx in [x + 4 * u, x + w / 2 - 2 * u, x + w - 8 * u] {
            back.rect(fx, seat - 31 * u, 4 * u, 31 * u, hx("#3A3F45"))
            back.rect(fx, seat - 31 * u, 1, 31 * u, .white.opacity(0.28))
        }
        for i in 0..<4 {
            let y = seat - 30 * u + Double(i) * 7 * u
            back.grad(b.round(x - 1 * u, y, w + 2 * u, 5.6 * u, 1.8 * u), 0, y, 0, y + 5.6 * u, woodStops)
            back.rect(x + 1 * u, y + 0.8, w - 2 * u, 0.9, rgb(255, 238, 200, 0.6))
            back.rect(x + 1 * u, y + 5.6 * u - 1, w - 2 * u, 0.8, rgb(90, 54, 20, 0.3))
            let shift = i % 2 == 1 ? 9.0 : 0.0
            for k in 0..<5 {
                back.rect(x + (7 + Double(k) * 22 + shift) * u, y + 2.6 * u, 11 * u, 0.6, rgb(110, 66, 26, 0.3))
            }
        }
        back.hgrad(x - 1 * u, seat - 30 * u, w + 2 * u, 27 * u,
                   [st(0, rgb(255, 236, 190, 0)), st(0.3, rgb(255, 236, 190, 0.30)), st(0.5, rgb(255, 236, 190, 0.05)), st(1, rgb(255, 236, 190, 0))])
        // 위에서 본 앉는 판: 좌우로 긴 살 다섯
        let slats = 5
        let light = RGB(hex: "#EBBB80"), mid = RGB(hex: "#D9A163")
        for k in 0..<slats {
            let s0 = sb + (sf - sb) * Double(k) / Double(slats) + 0.006
            let s1 = sb + (sf - sb) * Double(k + 1) / Double(slats) - 0.006
            let slat = b.poly([(b.px(x - 2 * u, s0), b.py(seat, s0)), (b.px(x + w + 2 * u, s0), b.py(seat, s0)),
                               (b.px(x + w + 2 * u, s1), b.py(seat, s1)), (b.px(x - 2 * u, s1), b.py(seat, s1))])
            b.grad(slat, 0, b.py(seat, s0), 0, b.py(seat, s1),
                   [st(0, mid.shade(0.86 + Double(k) * 0.05).color()), st(1, light.shade(0.9 + Double(k) * 0.04).color())])
            b.rect(b.px(x - 2 * u, s0), b.py(seat, s0), (w + 4 * u) * s0, 0.9, rgb(255, 240, 206, 0.55))
        }
        let whole = b.poly([(b.px(x - 2 * u, sb), b.py(seat, sb)), (b.px(x + w + 2 * u, sb), b.py(seat, sb)),
                            (b.px(x + w + 2 * u, sf), b.py(seat, sf)), (b.px(x - 2 * u, sf), b.py(seat, sf))])
        b.grad(whole, b.px(x, sb), 0, b.px(x + w, sf), 0,
               [st(0, rgb(255, 236, 190, 0)), st(0.35, rgb(255, 236, 190, 0.34)), st(0.55, rgb(255, 236, 190, 0.04)), st(1, rgb(255, 236, 190, 0))])
        // 앞쪽: 첫 살의 앞 모서리, 어두운 틀, 앞다리와 발
        let front = b.at(sf)
        front.grad(b.round(x - 2 * u, seat, w + 4 * u, 3.6 * u, top: 0, bottom: 1.4 * u), 0, seat, 0, seat + 3.6 * u, [st(0, hx("#C1874A")), st(1, hx("#8E5A2A"))])
        front.rect(x - 2 * u, seat, w + 4 * u, 0.8, rgb(255, 240, 206, 0.7))
        front.rect(x + 1 * u, seat + 3.6 * u, w - 2 * u, 2.6 * u, hx("#2E3236"))
        for fx in [x + 3 * u, x + w - 7 * u] {
            front.rect(fx, seat + 3.6 * u, 4 * u, yFloor - seat - 3.6 * u, hx("#3A3F45"))
            front.rect(fx, seat + 3.6 * u, 1, yFloor - seat - 3.6 * u, .white.opacity(0.3))
            front.rrect(fx - 3 * u, yFloor - 2.4 * u, 10 * u, 2.6 * u, 1, hx("#24272B"))
        }
        // 팔걸이: 앞뒤를 잇는 어두운 쇠 고리 위에 나무 받침
        for ax in [x - 3.5 * u, x + w + 3.5 * u] {
            var loop = Path()
            loop.move(to: CGPoint(x: b.px(ax, sf), y: b.py(seat + 3 * u, sf)))
            loop.addLine(to: CGPoint(x: b.px(ax, sf), y: b.py(seat - 10 * u, sf)))
            loop.addLine(to: CGPoint(x: b.px(ax, sb), y: b.py(seat - 12 * u, sb)))
            loop.addLine(to: CGPoint(x: b.px(ax, sb), y: b.py(seat - 2 * u, sb)))
            b.ctx.stroke(loop, with: .color(hx("#3A3F45")), style: StrokeStyle(lineWidth: CGFloat(3.4 * u), lineCap: .round, lineJoin: .round))
            b.line(b.px(ax, sf) + 0.2 * u, b.py(seat - 11.5 * u, sf), b.px(ax, sb), b.py(seat - 13.4 * u, sb), hx("#D9A163"), 3 * u, round: true)
            b.line(b.px(ax, sf) - 0.8 * u, b.py(seat - 12.3 * u, sf), b.px(ax, sb) - 0.8 * u, b.py(seat - 14.2 * u, sb), rgb(255, 240, 206, 0.7), 0.9)
        }
    }

    /// 깊이 1.58에 선 둥근 타일 기둥: 가장자리로 갈수록 타일이 좁아지고 어두워진다. 노선색 띠와 나가는 곳 표지.
    private static func column(_ b: Brush, tint: RGB, rng: inout LCG) {
        let u = b.u
        let s = 1.58
        let cx = 272 * u, rad = 19 * u
        let yCeil = b.y(ceil), yFloor = b.y(floor)
        let t = 6.5 * u
        let bandY = b.y(band)
        b.soft(7) { sh in
            sh.oval(b.px(cx, s) + 16 * u, b.py(yFloor, s) + 1 * u, rad * s * 1.5, 9 * u, rgb(50, 38, 18, 0.36))
            sh.rect(cx + rad + 6 * u, yCeil, 18 * u, yFloor - yCeil, rgb(60, 45, 20, 0.18))
        }
        let f = b.at(s)
        f.rect(cx - rad, yCeil, rad * 2, yFloor - yCeil, hx("#CFC4AE"))
        let n = 14
        let white = RGB(hex: "#F4EEE0")
        for k in 0..<n {
            let a0 = -Double.pi / 2 + Double.pi * Double(k) / Double(n)
            let a1 = -Double.pi / 2 + Double.pi * Double(k + 1) / Double(n)
            let x0 = cx + sin(a0) * rad
            let x1 = cx + sin(a1) * rad
            let light = 0.58 + 0.46 * cos((a0 + a1) / 2 - 0.35)
            for ty in stride(from: yCeil, to: yFloor, by: t) {
                let inBand = ty >= bandY - 1 && ty < bandY + t * 1.5
                let base = inBand ? tint : white
                let c = base.shade(light * (1 + (rng.next() - 0.5) * 0.04))
                f.rect(x0 + 0.35, ty + 0.35, max(0.4, x1 - x0 - 0.6), t - 0.7, c.color())
            }
        }
        // 기둥을 따라 휜 쇠 테
        let rings: [(Double, Double, Double)] = [(yCeil, 5 * u, 2 * u), (yFloor - 7 * u, 7 * u, 6 * u)]
        for ring in rings {
            var p = Path()
            p.move(to: CGPoint(x: cx - rad - 1.5 * u, y: ring.0))
            p.addLine(to: CGPoint(x: cx + rad + 1.5 * u, y: ring.0))
            p.addLine(to: CGPoint(x: cx + rad + 1.5 * u, y: ring.0 + ring.1))
            p.addQuadCurve(to: CGPoint(x: cx - rad - 1.5 * u, y: ring.0 + ring.1), control: CGPoint(x: cx, y: ring.0 + ring.1 + ring.2))
            p.closeSubpath()
            f.grad(p, cx - rad - 1.5 * u, 0, cx + rad + 1.5 * u, 0,
                   [st(0, hx("#6F757C")), st(0.3, hx("#E6E9EC")), st(0.55, hx("#B4BAC0")), st(1, hx("#5F656C"))])
        }
        // 기둥에 붙은 작은 포스터 둘과 아래쪽 때
        let posters: [(Double, Double, String, String)] = [(-9.5, 0.46, "#F2A65A", "#FCE6C4"), (1.5, 0.468, "#7FB7D9", "#DDEFF8")]
        for poster in posters {
            let px = cx + poster.0 * u, py2 = b.y(poster.1)
            f.rect(px + 0.6 * u, py2 + 0.8 * u, 8 * u, 11 * u, rgb(60, 45, 20, 0.25))
            f.vgrad(px, py2, 8 * u, 11 * u, [st(0, hx(poster.2)), st(1, hx(poster.3))])
            f.dot(px + 4 * u, py2 + 3.6 * u, 1.8 * u, .white.opacity(0.85))
            f.rect(px + 1.5 * u, py2 + 7 * u, 5 * u, 0.9 * u, .white.opacity(0.9))
        }
        f.vgrad(cx - rad, yFloor - 40 * u, rad * 2, 40 * u, [st(0, rgb(110, 84, 50, 0)), st(1, rgb(110, 84, 50, 0.16))])
        // 나가는 곳 표지(노란 판에 화살표)
        let py = b.y(0.418)
        f.rrect(cx - 12 * u, py, 24 * u, 9 * u, 1.5 * u, hx("#F5C518"))
        f.rect(cx - 12 * u, py, 24 * u, 0.8, .white.opacity(0.5))
        let arrow = b.poly([(cx + 8.5 * u, py + 4.5 * u), (cx + 4 * u, py + 2 * u), (cx + 4 * u, py + 3.6 * u), (cx + 0.5 * u, py + 3.6 * u),
                            (cx + 0.5 * u, py + 5.4 * u), (cx + 4 * u, py + 5.4 * u), (cx + 4 * u, py + 7 * u)])
        f.fill(arrow, hx("#1B1B1B"))
        f.rect(cx - 9 * u, py + 2.8 * u, 7 * u, 1.4 * u, hx("#1B1B1B"))
        f.rect(cx - 9 * u, py + 5.2 * u, 5 * u, 1.4 * u, hx("#1B1B1B"))
    }

    /// 등 둘의 벽 좌표(왼쪽 끝과 너비)
    private static func lampSpots(_ b: Brush) -> [(x: Double, w: Double)] {
        [(98 * b.u, 62 * b.u), (230 * b.u, 62 * b.u)]
    }

    private static func lampY(_ b: Brush) -> Double { b.y(ceil) + 16 * b.u }

    /// 등의 화면 위치(빛이 퍼지는 중심)
    private static func lampCenters(_ b: Brush) -> [CGPoint] {
        lampSpots(b).map { CGPoint(x: b.px($0.x + $0.w / 2, sLamp), y: b.py(lampY(b) + 6 * b.u, sLamp)) }
    }

    /// 우리 쪽 가까이(깊이 1.9)에 매달린 등: 상자 모양이라 불 켜진 밑면이 올려다보인다
    private static func lamps(_ b: Brush) {
        let u = b.u
        let yCeil = b.y(ceil)
        let y = lampY(b)
        for lamp in lampSpots(b) {
            let rods = b.at(sLamp)
            for rx in [lamp.x + 8 * u, lamp.x + lamp.w - 10 * u] {
                rods.rect(rx, yCeil, 1.3 * u, y - yCeil, hx("#4E5359"))
            }
            b.sides(lamp.x, y, lamp.w, 4 * u, from: sLamp, to: sLamp + 0.16, side: hx("#9AA0A6"), top: hx("#C9CDD2"), bottom: hx("#FFFDF2"))
            let f = b.at(sLamp + 0.16)
            f.vgrad(lamp.x, y, lamp.w, 4 * u, [st(0, hx("#F1F3F4")), st(1, hx("#B9BEC3"))])
            f.rect(lamp.x, y + 3 * u, lamp.w, 1.4 * u, hx("#FFFDF2"))
        }
    }

    /// 매달린 전광판 상자(글자는 앱이 앞면에 얹는다)와 벽에 진 그림자, 역명판의 두께
    private static func boardBox(_ b: Brush) {
        let u = b.u
        let yCeil = b.y(ceil)
        let x = 136 * u, w = 118 * u, y = yCeil + 12 * u, h = 25 * u
        let s0 = sBoard - 0.1
        let rods = b.at(s0)
        for rx in [x + 14 * u, x + w - 16 * u] {
            rods.rect(rx, yCeil, 1.4 * u, y - yCeil, hx("#4E5359"))
        }
        b.soft(6) { s in
            s.rect(x + 8 * u, y + 10 * u, w, h, rgb(50, 38, 18, 0.16))
        }
        b.sides(x, y, w, h, from: s0, to: sBoard, side: hx("#1C1F23"), top: hx("#2A2E33"), bottom: hx("#14161A"))
        b.at(sBoard).rect(x, y, w, h, hx("#0B0C0E"))
        let sx = 128 * u, sw = 134 * u, sy = b.y(0.452), sh = 24 * u
        b.soft(3) { s in
            s.rect(sx + 3 * u, sy + 5 * u, sw, sh, rgb(50, 38, 18, 0.34))
        }
        b.sides(sx, sy, sw, sh, from: 1, to: 1.025, side: hx("#B9B2A2"), top: hx("#D9D2C2"), bottom: hx("#A9A292"))
    }

    /// 등에서 내려오는 빛기둥과 바닥의 빛 웅덩이. 밤에는 전체를 어둡게 한 뒤 등불이 따뜻하게 번지고 광고판이 환하다.
    private static func lighting(_ b: Brush, night: Bool) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yEnd = b.y(end), yFloor = b.y(floor)
        let yTact = b.py(yFloor, sTact)
        let area = b.box(0, yTop, w, yEnd - yTop)
        if night {
            var dim = b.ctx
            dim.blendMode = .multiply
            dim.fill(Path(area), with: .color(hx("#39325A")))
        }
        var add = b.ctx
        add.blendMode = .plusLighter
        let glow = b.on(add)
        let poolY = b.py(yFloor, sLamp)
        for center in lampCenters(b) {
            let gx = Double(center.x), gy = Double(center.y)
            // 빛기둥
            let cone = b.poly([(gx - 40 * u, gy), (gx + 40 * u, gy), (gx + 120 * u, yTact), (gx - 120 * u, yTact)])
            glow.grad(cone, 0, gy, 0, yTact, [st(0, rgb(255, 244, 214, night ? 0.08 : 0.05)), st(1, rgb(255, 244, 214, 0))])
            // 바닥의 빛 웅덩이(납작한 타원)
            var flat = add
            flat.translateBy(x: CGFloat(gx), y: CGFloat(poolY))
            flat.scaleBy(x: 1, y: 0.3)
            flat.translateBy(x: CGFloat(-gx), y: CGFloat(-poolY))
            let poolColor = night ? rgb(255, 190, 110, 0.2) : rgb(255, 232, 180, 0.14)
            flat.fill(Path(b.box(gx - 100 * u, poolY - 100 * u, 200 * u, 200 * u)), with: .radialGradient(
                Gradient(colors: [poolColor, poolColor.opacity(0)]), center: CGPoint(x: gx, y: poolY), startRadius: 0, endRadius: CGFloat(90 * u)))
            if night {
                glow.ctx.fill(Path(area), with: .radialGradient(
                    Gradient(stops: [st(0, rgb(255, 170, 70, 0.34)), st(0.45, rgb(240, 140, 50, 0.12)), st(1, rgb(240, 140, 50, 0))]),
                    center: CGPoint(x: gx, y: gy + 44 * u), startRadius: 2, endRadius: CGFloat(180 * u)))
                glow.glow(gx, gy, from: 0, to: 46 * u, [st(0, rgb(255, 236, 190, 0.5)), st(1, rgb(255, 236, 190, 0))],
                          in: b.box(gx - 70 * u, gy - 46 * u, 140 * u, 92 * u))
            } else {
                // 낮에도 등 둘레로 따뜻한 빛이 번진다
                glow.ctx.fill(Path(area), with: .radialGradient(
                    Gradient(stops: [st(0, rgb(255, 214, 150, 0.07)), st(0.5, rgb(255, 200, 130, 0.02)), st(1, rgb(255, 200, 130, 0))]),
                    center: CGPoint(x: gx, y: gy + 36 * u), startRadius: 2, endRadius: CGFloat(170 * u)))
                glow.glow(gx, gy, from: 0, to: 38 * u, [st(0, rgb(255, 240, 205, 0.28)), st(1, rgb(255, 240, 205, 0))],
                          in: b.box(gx - 60 * u, gy - 38 * u, 120 * u, 76 * u))
            }
        }
        if night {
            glow.glow(b.px(64 * u, 1.07), b.py(b.y(0.47), 1.07), from: 4, to: 96 * u,
                      [st(0, rgb(255, 244, 220, 0.3)), st(0.5, rgb(255, 230, 190, 0.08)), st(1, rgb(255, 230, 190, 0))], in: area)
        }
        // 자판기 불빛(밤에 더 또렷하다)
        let machine = vendingGlow(b)
        glow.glow(Double(machine.x), Double(machine.y), from: 4, to: 70 * u,
                  [st(0, rgb(255, 236, 190, night ? 0.34 : 0.14)), st(1, rgb(255, 236, 190, 0))], in: area)
        // 전체를 따뜻하게 물들이고, 구석은 어둠으로 빠지며, 고운 입자를 얹는다
        if !night { b.fill(Path(area), rgb(255, 200, 130, 0.06)) }
        b.ctx.fill(Path(area), with: .radialGradient(
            Gradient(colors: [rgb(40, 22, 8, 0), rgb(40, 22, 8, 0.34)]),
            center: CGPoint(x: b.vx, y: b.vy), startRadius: CGFloat(w * 0.3), endRadius: CGFloat(w * 0.85)))
        b.grain(in: area)
    }

    // MARK: 들어오는 열차(옆모습)

    /// a: 0 = 아직 안 보임, 1 = 문이 화면 가운데 오게 섬. open: 문이 열린 정도(0~1)
    static func train(_ ctx: GraphicsContext, size: CGSize, tint: RGB, arriving a: Double, open: Double) {
        guard a > 0.01 else { return }
        let b = brush(ctx, size)
        let u = b.u, w = b.w
        let car = 560 * u
        let e = 1 - pow(1 - a, 2.4)
        let offset = (1 - e) * (w + car + 200 * u)
        let nose = -car - 176 * u + offset
        guard nose < w else { return }
        let yRoof = b.y(0.352), yBody = b.y(0.735), yUnder = b.y(0.775), yEnd = b.y(end)
        let yWinT = b.y(0.405), yWinB = b.y(0.545)
        // 바닥에 드리운 그림자
        b.rect(max(nose, 0), yBody, w, yEnd - yBody, .black.opacity(0.35))
        var k = 0
        while nose + Double(k) * car < w {
            let x0 = nose + Double(k) * car
            if x0 + car > 0 {
                carBody(b, x0: x0, length: car, first: k == 0, tint: tint, open: open,
                        yRoof: yRoof, yBody: yBody, yUnder: yUnder, yWinT: yWinT, yWinB: yWinB)
            }
            k += 1
        }
    }

    private static func carBody(_ b: Brush, x0: Double, length: Double, first: Bool, tint: RGB, open: Double,
                                yRoof: Double, yBody: Double, yUnder: Double, yWinT: Double, yWinB: Double) {
        let u = b.u
        let x = x0 + 3 * u, len = length - 6 * u
        // 지붕 위 장치와 아래 장치
        b.rrect(x + 40 * u, yRoof - 7 * u, len - 80 * u, 9 * u, 3 * u, hx("#6C7279"))
        b.rect(x + 6 * u, yBody - 2 * u, len - 12 * u, yUnder - yBody + 2 * u, hx("#34383D"))
        for bx in [x + 70 * u, x + len - 150 * u] {
            b.rrect(bx, yBody + 3 * u, 80 * u, yUnder - yBody + 6 * u, 3 * u, hx("#262A2E"))
            for wx in [bx + 16 * u, bx + 62 * u] {
                b.dot(wx, yUnder + 4 * u, 12 * u, hx("#1A1C1F"))
                b.dot(wx, yUnder + 4 * u, 8 * u, hx("#5D6269"))
                b.dot(wx, yUnder + 4 * u, 3 * u, hx("#2A2D31"))
            }
        }
        b.rrect(x + 200 * u, yBody + 2 * u, 120 * u, 20 * u, 2 * u, hx("#3F444A"))
        // 차체(스테인리스)
        let body = b.round(x, yRoof, len, yBody - yRoof, top: first ? 16 * u : 9 * u, bottom: 4 * u)
        b.grad(body, 0, yRoof, 0, yBody, [st(0, hx("#F3F5F6")), st(0.25, hx("#DDE1E4")), st(0.7, hx("#C9CDD2")), st(1, hx("#AEB4BA"))])
        var ribs = Path()
        for y in stride(from: yWinB + 26 * u, to: yBody - 6 * u, by: 4 * u) {
            ribs.addRect(b.box(x + 4 * u, y, len - 8 * u, 0.8))
        }
        b.fill(ribs, .white.opacity(0.4))
        b.rect(x + 2 * u, yRoof + 1, len - 4 * u, 1, .white.opacity(0.7))
        // 노선색 띠(창 위와 창 아래)
        b.rect(x, yRoof + 12 * u, len, 5 * u, tint.color())
        b.rect(x, yWinB + 10 * u, len, 9 * u, tint.color())
        b.rect(x, yWinB + 10 * u, len, 1, .white.opacity(0.35))
        // 창과 문
        let doors = [60.0, 340.0]
        let windows: [(Double, Double)] = [(140, 180), (420, 116)]
        for win in windows {
            sideWindow(b, x: x0 + win.0 * u, y: yWinT, w: win.1 * u, h: yWinB - yWinT)
        }
        if first {
            // 운전실 창과 전조등
            b.rrect(x + 10 * u, yWinT, 34 * u, yWinB - yWinT, 8 * u, hx("#1E2630"))
            b.grad(b.round(x + 10 * u, yWinT, 34 * u, yWinB - yWinT, 8 * u), x, yWinT, x + 40 * u, yWinB,
                   [st(0, .white.opacity(0.25)), st(0.5, .white.opacity(0)), st(1, .white.opacity(0.08))])
            b.glow(x + 6 * u, yBody - 16 * u, from: 0, to: 46 * u, [st(0, rgb(255, 246, 214, 0.85)), st(1, rgb(255, 246, 214, 0))],
                   in: b.box(x - 46 * u, yBody - 62 * u, 92 * u, 92 * u))
            b.dot(x + 6 * u, yBody - 16 * u, 4 * u, .white)
        }
        for d in doors {
            sideDoor(b, x: x0 + d * u, w: 62 * u, yTop: yRoof + 20 * u, yBottom: yBody - 3 * u, yWinT: yWinT, yWinB: yWinB, open: open)
        }
        // 칸 사이 틈
        b.rect(x0 + length - 3 * u, yRoof + 8 * u, 6 * u, yBody - yRoof - 8 * u, hx("#22262A"))
    }

    /// 불 켜진 객실이 보이는 옆 창
    private static func sideWindow(_ b: Brush, x: Double, y: Double, w: Double, h: Double) {
        let u = b.u
        let shape = b.round(x, y, w, h, 9 * u)
        b.grad(shape, 0, y, 0, y + h, [st(0, hx("#FFF7E0")), st(0.5, hx("#F3E9CF")), st(1, hx("#D9CFB6"))])
        var inside = b.ctx
        inside.clip(to: shape)
        let c = b.on(inside)
        // 손잡이 봉과 손잡이, 건너편 창틀
        c.rect(x, y + 9 * u, w, 2 * u, hx("#B9BEC4"))
        for hxPos in stride(from: x + 12 * u, to: x + w, by: 17 * u) {
            c.rect(hxPos, y + 11 * u, 1.4 * u, 9 * u, hx("#E8E8E4"))
            var tri = Path()
            tri.move(to: CGPoint(x: hxPos + 0.7 * u, y: y + 19 * u))
            tri.addLine(to: CGPoint(x: hxPos + 5 * u, y: y + 26 * u))
            tri.addLine(to: CGPoint(x: hxPos - 3.6 * u, y: y + 26 * u))
            tri.closeSubpath()
            c.ctx.stroke(tri, with: .color(hx("#8C3A3A")), style: StrokeStyle(lineWidth: CGFloat(1.6 * u), lineJoin: .round))
        }
        c.rrect(x + 14 * u, y + 30 * u, w - 28 * u, h, 6 * u, hx("#2A3138").opacity(0.55))
        c.grad(Path(b.box(x, y, w, h)), x, y, x + w * 0.6, y + h,
               [st(0, .white.opacity(0.30)), st(0.35, .white.opacity(0.02)), st(1, .white.opacity(0.10))])
        b.ctx.stroke(shape, with: .color(hx("#1B1D20")), lineWidth: CGFloat(2.4 * u))
    }

    /// 출입문: 닫혀 있으면 문짝 두 장, 열리면 양옆으로 밀리며 밝은 객실이 보인다
    private static func sideDoor(_ b: Brush, x: Double, w: Double, yTop: Double, yBottom: Double, yWinT: Double, yWinB: Double, open: Double) {
        let u = b.u
        let h = yBottom - yTop
        // 문 안쪽(열렸을 때 보이는 객실)
        b.vgrad(x, yTop, w, h, [st(0, hx("#FFF8E6")), st(0.55, hx("#EFE6D0")), st(0.56, hx("#B9BBBD")), st(1, hx("#A4A7AA"))])
        b.rect(x + w / 2 - 1.2 * u, yTop, 2.4 * u, h * 0.56, hx("#C9CDD2"))
        var clipped = b.ctx
        clipped.clip(to: Path(b.box(x, yTop, w, h)))
        let c = b.on(clipped)
        let half = w / 2
        let slide = half * 0.92 * min(max(open, 0), 1)
        for side in [-1.0, 1.0] {
            let lx = side < 0 ? x - slide : x + half + slide
            c.hgrad(lx, yTop, half, h, [st(0, hx("#B7BCC2")), st(0.3, hx("#E4E7EA")), st(0.6, hx("#CBD0D4")), st(1, hx("#B4B9BF"))])
            let glass = c.round(lx + 7 * u, yWinT + 2 * u, half - 14 * u, yWinB - yWinT - 4 * u, 6 * u)
            c.grad(glass, 0, yWinT, 0, yWinB, [st(0, hx("#FFF7E0")), st(1, hx("#DDD3BA"))])
            c.ctx.stroke(glass, with: .color(hx("#1B1D20")), lineWidth: CGFloat(2 * u))
            c.rect(side < 0 ? lx + half - 1.2 * u : lx, yTop, 1.2 * u, h, hx("#2A2D31"))
        }
        b.ctx.stroke(Path(b.box(x, yTop, w, h)), with: .color(hx("#8E949A")), lineWidth: CGFloat(1.4 * u))
    }
}

/// 승강장 그림(값이 같으면 다시 그리지 않는다)
private struct PlatformLayer: View, Equatable {
    let hex: String
    let night: Bool
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            PlatformArt.scene(ctx, size: size, tint: RGB(hex: hex), night: night)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 승강장: 선로 쪽에서 승강장을 정면으로 바라본 모습.
/// 타일 벽은 정면, 의자·기둥·등·전광판은 앞으로 나와 옆면과 그림자가 보인다. 밤에는 등불이 따뜻하게 번진다.
/// arriving(0~1)이 1에 가까울수록 열차가 오른쪽에서 들어와 서고, 다 서면 문이 열린다.
struct PlatformFullScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    var arriving: Double = 0
    var destination: String = ""
    var boardTime: String = ""
    @State private var smooth = Smoother()
    @State private var doorSmooth = Smoother()

    var body: some View {
        let target = min(max(arriving, 0), 1)
        GeometryReader { geo in
            let size = geo.size
            let board = PlatformArt.boardRect(size)
            let sign = PlatformArt.signRect(size)
            ZStack(alignment: .topLeading) {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    PlatformLayer(hex: line.color, night: isNight(context.date), size: size).equatable()
                }
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let blink = Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
                    boardView(target: target, blink: blink)
                        .frame(width: board.width, height: board.height)
                        .offset(x: board.minX, y: board.minY)
                }
                signView
                    .frame(width: sign.width, height: sign.height)
                    .offset(x: sign.minX, y: sign.minY)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let a = smooth.step(to: target, at: t, rate: 0.9)
                    let open = doorSmooth.step(to: a > 0.985 ? 1 : 0, at: t, rate: 1.6)
                    Canvas { ctx, size in
                        PlatformArt.train(ctx, size: size, tint: RGB(hex: line.color), arriving: a, open: open)
                    }
                }
            }
        }
        .background(Color(hex: "#D6CAB4"))
        .accessibilityHidden(true)
    }

    /// 전광판: 행선지와 남은 시간(곧 들어올 때 깜빡임), 아래 줄에 지금 역 ▸ 다음 역
    private func boardView(target: Double, blink: Bool) -> some View {
        LEDPanel {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(destination.isEmpty ? "다음 열차" : destination)
                        .foregroundStyle(P.ledGreen)
                        .shadow(color: P.ledGreen.opacity(0.6), radius: 2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text(boardTime.isEmpty ? "--:--" : boardTime)
                        .foregroundStyle(target > 0.6 ? P.ledRed : P.amber)
                        .shadow(color: (target > 0.6 ? P.ledRed : P.amber).opacity(0.6), radius: 2)
                        .opacity(target > 0.02 && target < 0.6 && !blink ? 0.45 : 1)
                }
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                if let next {
                    Text("\(station) ▸ \(next)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }

    /// 벽 역명판: 흰 판에 노선 배지와 역 이름, 아래 노선색 줄
    private var signView: some View {
        HStack(spacing: 6) {
            LineBadge(line: line, size: 20)
            Text(station)
                .font(.pre(16, .bold))
                .foregroundStyle(Color(hex: "#14161A"))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: line.color)).frame(height: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color(hex: "#CFC8B8"), lineWidth: 1))
        .shadow(color: Color(hex: "#281E0A").opacity(0.3), radius: 2, y: 2)
    }
}

/// 열차 움직임 상태: 달리는 중 · 감속(0~1, 1이면 거의 멈춤) · 정차
enum RideMotion: Equatable {
    case moving
    case slowing(Double)
    case stopped

    /// 창밖 불빛 속도(1 = 최고)
    var speed: Double {
        switch self {
        case .moving: return 1
        case .slowing(let f): return max(0, 1 - f * f)
        case .stopped: return 0
        }
    }

    /// 창밖이 승강장으로 바뀐 정도(0~1)
    var platform: Double {
        switch self {
        case .moving: return 0
        case .slowing(let f): return max(0, (f - 0.7) / 0.3)
        case .stopped: return 1
        }
    }
}

/// 지상으로 달리는 구간(일부 노선의 확인된 지상·고가역). 이 역에 닿거나 떠나는 구간은 창밖을 하늘로 그린다.
enum AboveGround {
    private static let byLine: [String: Set<String>] = [
        // 1호선: 서울역~청량리 지하 구간 밖은 지상
        "1": [],
        "2": ["신답", "용답", "한양대", "뚝섬", "성수", "건대입구", "구의", "강변", "잠실나루",
              "신도림", "대림", "구로디지털단지", "신대방", "문래", "당산", "도림천"],
        "3": ["지축"],
        "4": ["불암산", "당고개", "상계", "노원", "창동", "동작", "금정", "산본", "수리산", "대야미", "반월",
              "상록수", "한대앞", "중앙", "고잔", "초지", "안산", "신길온천", "정왕", "오이도"],
        "7": ["뚝섬유원지"],
        "arex": ["계양", "검암", "청라국제도시", "영종", "운서"],
    ]
    private static let line1Underground: Set<String> = ["서울", "시청", "종각", "종로3가", "종로5가", "동대문", "동묘앞", "신설동", "제기동", "청량리"]
    private static let wholeLine: Set<String> = ["gyeongui", "gyeongchun"]

    static func contains(lineID: String, from a: String, to b: String?) -> Bool {
        if wholeLine.contains(lineID) { return true }
        if lineID == "1" {
            return !line1Underground.contains(a) && !(b.map { line1Underground.contains($0) } ?? false)
        }
        guard let set = byLine[lineID] else { return false }
        return set.contains(a) || (b.map { set.contains($0) } ?? false)
    }
}

// MARK: - 열차 안

/// 긴 의자에 앉아 맞은편을 바라본 객실(바닥과 천장이 안쪽으로 물러나고, 바로 앞의 봉과 손잡이는 크게, 맞은편 손잡이는 작게 보인다): 창과 창밖 · 긴 의자 다섯 자리 · 양옆 출입문과 문 위 노선도 ·
/// 천장 조명과 광고 · 선반 · 손잡이. 실제 전동차 사진을 보고 그렸다.
/// 서울교통공사형: 청록 의자 · 스테인리스 의자 끝판 · 노선색 바닥 길. 코레일형(수인분당선 등): 파란 의자 · 흰 끝판 · 청회색 바닥 길 · 밤색 손잡이.
private enum TrainArt {
    static let top = 0.24
    static let cove = 0.325
    static let adBottom = 0.368
    static let rack = 0.378
    static let winTop = 0.405
    static let winBottom = 0.545
    static let seatBack = 0.553
    static let seat = 0.612
    static let lip = 0.622
    static let kick = 0.652
    static let end = 0.87
    static let rail = 0.366
    static let vanish = 0.47

    /// 바닥·천장의 선이 소실점으로 모이게: (x, yRef)를 지나는 선이 높이 y에서 갖는 x
    private static func ray(_ b: Brush, _ x: Double, _ yRef: Double, _ y: Double) -> Double {
        let vx = b.w / 2
        let vy = b.y(vanish)
        return vx + (x - vx) * (y - vy) / (yRef - vy)
    }

    /// 코레일이 운영하는 노선(객실 생김새가 다르다)
    static func isKorail(_ lineID: String) -> Bool {
        ["1", "gyeongui", "gyeongchun", "suin", "gyeonggang", "seohae"].contains(lineID)
    }

    static func seatColor(_ korail: Bool) -> RGB {
        RGB(hex: korail ? "#2A3F9C" : "#2FA596")
    }

    /// 천장 가운데 안내 표시기 자리
    static func monitorRect(_ size: CGSize) -> CGRect {
        let u = Double(size.width) / 390
        // 위 안내 띠가 두 줄로 길어져도 가리지 않게 조금 아래에 둔다
        let y = (Double(size.height) * 0.326).rounded()
        return CGRect(x: 80 * u, y: y, width: 230 * u, height: 28 * u)
    }

    private struct Glass {
        let x: Double
        let y: Double
        let w: Double
        let h: Double
        let r: Double
    }

    private static func window(_ b: Brush) -> Glass {
        Glass(x: 76 * b.u, y: b.y(winTop), w: 238 * b.u, h: b.y(winBottom) - b.y(winTop), r: 12 * b.u)
    }

    /// 양옆 출입문의 왼쪽 끝과 너비
    private static func doors(_ b: Brush) -> [(x: Double, w: Double)] {
        [(-10 * b.u, 62 * b.u), (b.w - 52 * b.u, 62 * b.u)]
    }

    private static func doorGlass(_ b: Brush, _ dx: Double) -> Glass {
        Glass(x: dx + 13 * b.u, y: b.y(winTop) + 2 * b.u, w: 36 * b.u, h: b.y(0.535) - b.y(winTop), r: 8 * b.u)
    }

    private static func glassPath(_ b: Brush) -> Path {
        var p = Path()
        var all = [window(b)]
        for d in doors(b) { all.append(doorGlass(b, d.x)) }
        for g in all {
            p.addRoundedRect(in: b.box(g.x, g.y, g.w, g.h), cornerSize: CGSize(width: g.r, height: g.r))
        }
        return p
    }

    // MARK: 창밖

    static func outside(_ ctx: GraphicsContext, size: CGSize, tint: RGB, pos: Double, speed: Double,
                        platform: Double, above: Bool, hour: Int, time: Double) {
        let base = Brush(ctx, size)
        var clipped = ctx
        clipped.clip(to: glassPath(base))
        let b = base.on(clipped)
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let scroll = pos * 520 * u
        let all = b.box(0, b.y(top), w, b.y(end) - b.y(top))
        if above {
            sky(b, scroll: scroll, hour: hour, time: time, area: all)
        } else {
            tunnel(b, scroll: scroll, speed: speed, area: all)
        }
        if platform > 0.01 {
            var layerCtx = clipped
            layerCtx.opacity = platform
            layerCtx.drawLayer { layer in
                station(base.on(layer), scroll: scroll, tint: tint, area: all)
            }
        }
        // 유리에 비친 실내 빛
        let win = window(b)
        var streaks = Path()
        for x0 in [win.x + 30 * u, win.x + 150 * u] {
            streaks.move(to: CGPoint(x: x0, y: y0))
            streaks.addLine(to: CGPoint(x: x0 + 26 * u, y: y0))
            streaks.addLine(to: CGPoint(x: x0 - 14 * u, y: y1))
            streaks.addLine(to: CGPoint(x: x0 - 40 * u, y: y1))
            streaks.closeSubpath()
        }
        b.fill(streaks, .white.opacity(0.07))
        b.vgrad(0, y0, w, 16 * u, [st(0, .white.opacity(0.16)), st(1, .white.opacity(0))])
    }

    /// 선로를 따라 되풀이되는 것들: 화면에 걸친 것마다 draw(x, 순번)를 부른다. factor가 작을수록 멀리 있어 천천히 지나간다.
    private static func each(_ b: Brush, gap: Double, factor: Double, offset: Double, scroll: Double, _ draw: (Double, Int) -> Void) {
        let sc = scroll * factor
        let k0 = Int((sc / gap).rounded(.down))
        let count = Int((b.w / gap).rounded(.up)) + 3
        for k in (k0 - 2)..<(k0 + count) {
            draw(Double(k) * gap - sc + offset, k)
        }
    }

    /// 순번마다 늘 같은 0~1 값
    private static func hash(_ k: Int, _ m: Int) -> Double {
        let raw = (k * 37 + m * 101) % 97
        let wrapped = (raw + 97) % 97
        return Double(wrapped) / 97.0
    }

    /// 터널: 판을 댄 벽과 전선, 불 켜진 광고판, 초록 비상구 표지, 작은 파란 표시등, 빠를수록 길게 늘어지는 등불
    private static func tunnel(_ b: Brush, scroll: Double, speed: Double, area: CGRect) {
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let h = y1 - y0
        b.grad(Path(area), 0, y0, 0, y1, [st(0, hx("#0E1014")), st(0.45, hx("#20252B")), st(1, hx("#0B0D10"))])
        each(b, gap: 86 * u, factor: 1, offset: 0, scroll: scroll) { x, _ in
            b.rect(x, y0, 2, h, .white.opacity(0.05))
            b.rect(x + 2, y0, 1, h, .black.opacity(0.3))
        }
        b.rect(0, y0 + h * 0.62, w, h * 0.38, .black.opacity(0.25))
        b.rect(0, y0 + h * 0.62, w, 1.5 * u, rgb(190, 200, 210, 0.28))
        let cables: [(Double, String, Double)] = [(0.30, "#3D4248", 2), (0.36, "#2D3237", 1.5), (0.44, "#474C52", 2.5)]
        for cable in cables {
            b.rect(0, y0 + h * cable.0, w, cable.2 * u, hx(cable.1))
        }
        each(b, gap: 43 * u, factor: 1, offset: 0, scroll: scroll) { x, _ in
            b.rect(x, y0 + h * 0.29, 3 * u, h * 0.18, hx("#22262A"))
        }
        // 안에서 불이 켜진 광고판(가끔)
        let adColors: [(String, String)] = [("#FFB65C", "#FFE7B8"), ("#6FC7E8", "#D5F1FB"), ("#F58FB4", "#FCD9E6")]
        each(b, gap: 640 * u, factor: 1, offset: 260 * u, scroll: scroll) { x, k in
            let index = ((k % 3) + 3) % 3
            let pick = adColors[index]
            let y = y0 + h * 0.5, ah = h * 0.36, aw = 110 * u
            b.glow(x + aw / 2, y + ah / 2, from: 4, to: aw * 0.9, [st(0, rgb(255, 236, 200, 0.30)), st(1, rgb(255, 236, 200, 0))],
                   in: b.box(x - aw * 0.4, y - ah, aw * 1.8, ah * 3))
            b.rrect(x - 2 * u, y - 2 * u, aw + 4 * u, ah + 4 * u, 2 * u, hx("#5B6067"))
            b.grad(Path(b.box(x, y, aw, ah)), x, y, x + aw, y + ah, [st(0, hx(pick.0)), st(1, hx(pick.1))])
            b.dot(x + 18 * u, y + ah / 2, ah * 0.3, .white.opacity(0.85))
            b.rect(x + 36 * u, y + ah * 0.28, 56 * u, ah * 0.16, .white.opacity(0.9))
            b.rect(x + 36 * u, y + ah * 0.58, 38 * u, ah * 0.12, .white.opacity(0.7))
        }
        // 초록 비상구 표지와 작은 파란 표시등
        each(b, gap: 410 * u, factor: 1, offset: 90 * u, scroll: scroll) { x, _ in
            let sy = y0 + h * 0.12
            b.glow(x + 8 * u, sy + 4.5 * u, from: 0, to: 24 * u, [st(0, rgb(60, 220, 130, 0.35)), st(1, rgb(60, 220, 130, 0))],
                   in: b.box(x - 20 * u, y0, 56 * u, h * 0.5))
            b.rrect(x, sy, 16 * u, 9 * u, 1.5 * u, hx("#19A15B"))
            b.rect(x + 3 * u, sy + 3 * u, 6 * u, 3 * u, .white.opacity(0.9))
        }
        each(b, gap: 128 * u, factor: 1, offset: 30 * u, scroll: scroll) { x, _ in
            let y = y0 + h * 0.7
            b.glow(x, y, from: 0, to: 10 * u, [st(0, rgb(110, 180, 255, 0.7)), st(1, rgb(110, 180, 255, 0))], in: b.box(x - 10 * u, y - 10 * u, 20 * u, 20 * u))
            b.dot(x, y, 1.4 * u, hx("#CFE6FF"))
        }
        // 따뜻한 등불
        let lamp = rgb(255, 226, 160)
        each(b, gap: 300 * u, factor: 1, offset: 120 * u, scroll: scroll) { x, _ in
            let y = y0 + h * 0.2
            let len = (6 + 60 * speed) * u
            b.glow(x + 4 * u, y + 1.7 * u, from: 0, to: 34 * u, [st(0, rgb(255, 214, 140, 0.5)), st(1, rgb(255, 214, 140, 0))],
                   in: b.box(x - 36 * u, y - 36 * u, 72 * u + len, 72 * u))
            b.grad(b.round(x, y, len, 3.4 * u, 1.7 * u), x, 0, x + len, 0, [st(0, lamp), st(1, lamp.opacity(0))])
        }
    }

    /// 정차 때 창밖: 타일 벽이 미끄러져 들어온다(노선색 띠, 역명판, 기둥)
    private static func station(_ b: Brush, scroll: Double, tint: RGB, area: CGRect) {
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let h = y1 - y0
        b.fill(Path(area), hx("#EFE7D6"))
        let tile = 13 * u
        let off = scroll.truncatingRemainder(dividingBy: tile)
        let grout = rgb(120, 100, 70, 0.22)
        var lines = Path()
        for x in stride(from: -off, to: w, by: tile) { lines.addRect(b.box(x, y0, 1, h)) }
        for y in stride(from: y0 + 4 * u, to: y1, by: tile) { lines.addRect(b.box(0, y, w, 1)) }
        b.fill(lines, grout)
        b.rect(0, y0 + h * 0.62, w, 7 * u, tint.color())
        let span = 260 * u
        let s0 = Int((scroll / span).rounded(.down))
        for k in (s0 - 1)...(s0 + 3) {
            let x = Double(k) * span - scroll + 60 * u
            let py = y0 + h * 0.2
            b.rrect(x, py, 92 * u, 24 * u, 3 * u, .white)
            b.rect(x, py + 20 * u, 92 * u, 4 * u, tint.color())
            b.rect(x + 22 * u, py + 7 * u, 48 * u, 6 * u, hx("#2A2C30"))
            b.rect(x + 150 * u, y0 - 4 * u, 30 * u, h + 8 * u, hx("#F6F1E4"))
            b.rect(x + 150 * u, y0 - 4 * u, 4 * u, h + 8 * u, .black.opacity(0.12))
            b.rect(x + 176 * u, y0 - 4 * u, 4 * u, h + 8 * u, .black.opacity(0.18))
        }
        for k in (s0 - 1)...(s0 + 3) {
            let x = Double(k) * span - scroll + 60 * u
            let py = y0 + h * 0.2
            let posters: [(Double, String, String)] = [(104, "#F2B36B", "#FBE3BF"), (124, "#7FB7D9", "#D6ECF7")]
            for poster in posters {
                let px = x + poster.0 * u
                b.rrect(px - 1 * u, py - 1 * u, 16 * u, 26 * u, 1.5 * u, hx("#C9C2B2"))
                b.vgrad(px, py, 14 * u, 24 * u, [st(0, hx(poster.1)), st(1, hx(poster.2))])
                b.dot(px + 7 * u, py + 8 * u, 3.4 * u, .white.opacity(0.8))
                b.rect(px + 3 * u, py + 15 * u, 8 * u, 1.6 * u, .white.opacity(0.85))
            }
            b.glow(x + 46 * u, y0 + 2 * u, from: 0, to: 80 * u, [st(0, rgb(255, 214, 150, 0.55)), st(1, rgb(255, 214, 150, 0))],
                   in: b.box(x - 40 * u, y0, 172 * u, h))
            b.rrect(x + 16 * u, y0 + 3 * u, 60 * u, 3 * u, 1.5 * u, hx("#FFF6DC"))
        }
        b.vgrad(0, y0, w, h, [st(0, rgb(255, 236, 200, 0.22)), st(1, rgb(70, 45, 20, 0.20))])
    }

    /// 지상 구간: 시간대에 맞는 하늘(해·달·별·구름), 먼 산, 탑이 있는 먼 도시, 강과 다리, 아파트, 나무, 전주.
    /// 멀리 있는 것일수록 천천히 지나간다.
    private static func sky(_ b: Brush, scroll: Double, hour: Int, time t: Double, area: CGRect) {
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let h = y1 - y0
        let day = hour >= 7 && hour < 17
        let dusk = hour >= 17 && hour < 19
        let night = !day && !dusk
        let colors: [Color]
        if day {
            colors = [hx("#5FAEEC"), hx("#A9D6F5"), hx("#E4F3FB")]
        } else if dusk {
            colors = [hx("#3F3A7A"), hx("#C96A7A"), hx("#FFB36B"), hx("#FFE0A0")]
        } else {
            colors = [hx("#060A1E"), hx("#121C46"), hx("#263566")]
        }
        b.ctx.fill(Path(area), with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1)))
        // 해 또는 달
        let win = window(b)
        let sx = win.x + win.w * 0.78
        let sy = y0 + h * (dusk ? 0.62 : 0.22)
        let halo = night ? rgb(220, 230, 255, 0.45) : (dusk ? rgb(255, 220, 150, 0.9) : rgb(255, 250, 220, 0.85))
        b.glow(sx, sy, from: 0, to: 46 * u, [st(0, halo), st(1, rgb(255, 240, 200, 0))], in: b.box(sx - 50 * u, sy - 50 * u, 100 * u, 100 * u))
        b.dot(sx, sy, (night ? 7 : 9) * u, hx(night ? "#F4F1DC" : (dusk ? "#FFD98A" : "#FFFBE6")))
        if night {
            b.dot(sx + 3.4 * u, sy - 2 * u, 6 * u, hx("#121C46"))
            var starsA = Path()
            var starsB = Path()
            for k in 0..<40 {
                let star = b.box(Double((k * 53) % 390) * u, y0 + Double((k * 29) % 70) * u, 1.3, 1.3)
                if k % 2 == 0 { starsA.addRect(star) } else { starsB.addRect(star) }
            }
            // 두 무리가 번갈아 반짝인다
            let twinkle = 0.5 + 0.5 * sin(t * 1.6)
            b.fill(starsA, .white.opacity(0.4 + 0.45 * twinkle))
            b.fill(starsB, .white.opacity(0.85 - 0.45 * twinkle))
        }
        // 구름
        let cloud = night ? rgb(120, 135, 180, 0.35) : (dusk ? rgb(255, 225, 205, 0.8) : Color.white.opacity(0.9))
        let puffs: [(Double, Double, Double)] = [(0, 2, 8), (11, 0, 11), (24, 2, 8), (12, 5, 8), (36, 4, 6)]
        var clouds = Path()
        each(b, gap: 150 * u, factor: 0.02, offset: 0, scroll: scroll) { x, k in
            let lift = 10 + hash(k, 1) * 26
            let y = y0 + lift * u
            let s = 0.8 + hash(k, 2) * 0.6
            for puff in puffs {
                let r = puff.2 * u * s
                clouds.addEllipse(in: b.box(x + puff.0 * u * s - r, y + puff.1 * u * s - r, r * 2, r * 2))
            }
        }
        b.fill(clouds, cloud)
        // 먼 산
        var hills = Path()
        hills.move(to: CGPoint(x: 0, y: y1))
        for x in stride(from: -20 * u, through: w + 20 * u, by: 10 * u) {
            let xs = x + scroll * 0.015
            let slow = sin(xs / (46 * u)) * 0.10
            let quick = sin(xs / (19 * u) + 1.3) * 0.05
            let rise = 0.30 + slow + quick
            hills.addLine(to: CGPoint(x: x, y: y1 - h * rise))
        }
        hills.addLine(to: CGPoint(x: w, y: y1))
        hills.closeSubpath()
        b.fill(hills, hx(day ? "#8FB3CF" : (dusk ? "#7A5F8C" : "#111938")))
        // 탑이 있는 먼 도시
        let far = hx(day ? "#9CB2C8" : (dusk ? "#6C5A86" : "#182247"))
        let lit = rgb(255, 214, 140, 0.85)
        var farShapes = Path()
        var farLit = Path()
        var beacons = Path()
        each(b, gap: 30 * u, factor: 0.06, offset: 0, scroll: scroll) { x, k in
            let bh = (18 + hash(k, 3) * 30) * u
            let top = y1 - h * 0.16 - bh
            farShapes.addRect(b.box(x, top, 26 * u, bh + h * 0.16))
            if !day {
                var row = 0
                for yy in stride(from: top + 3 * u, to: y1 - 6 * u, by: 5 * u) {
                    var col = 0
                    for xx in stride(from: x + 3 * u, to: x + 23 * u, by: 5 * u) {
                        let pick = (k * 7 + row * 3 + col) % 4
                        if pick == 0 { farLit.addRect(b.box(xx, yy, 2 * u, 2.4 * u)) }
                        col += 1
                    }
                    row += 1
                }
            }
            let slot = ((k % 11) + 11) % 11
            if slot == 4 {
                farShapes.addRect(b.box(x + 11 * u, top - 22 * u, 3 * u, 22 * u))
                farShapes.addEllipse(in: b.box(x + 6.5 * u, top - 19 * u, 12 * u, 6 * u))
                beacons.addEllipse(in: b.box(x + 11.3 * u, top - 24.2 * u, 2.4 * u, 2.4 * u))
            }
        }
        b.fill(farShapes, far)
        b.fill(farLit, lit)
        if night { b.fill(beacons, hx("#FF6B5E")) }
        // 강과 물비늘, 이따금 지나가는 다리
        let ry = y1 - h * 0.2
        b.vgrad(0, ry, w, y1 - ry, [st(0, hx(day ? "#7FB8DE" : (dusk ? "#C98A86" : "#16214A"))), st(1, hx(day ? "#4F8FC0" : (dusk ? "#7B5C8C" : "#0C1330")))])
        let shimmer = night ? rgb(255, 214, 140, 0.35) : Color.white.opacity(0.55)
        var glints = Path()
        each(b, gap: 22 * u, factor: 0.12, offset: 0, scroll: scroll) { x, k in
            let dx = hash(k, 5) * 12 * u
            let dy = 3 + hash(k, 6) * h * 0.14
            let len = (6 + hash(k, 7) * 10) * u
            glints.addRect(b.box(x + dx, ry + dy, len, 1))
        }
        b.fill(glints, shimmer)
        let bridge = hx(day ? "#E9EDF1" : (dusk ? "#F3D9C8" : "#3A4670"))
        each(b, gap: 520 * u, factor: 0.14, offset: 120 * u, scroll: scroll) { x, _ in
            b.rect(x, ry - 5 * u, 240 * u, 3 * u, bridge)
            for i in 0...6 {
                let px = x + Double(i) * 40 * u
                b.rect(px - 1.5 * u, ry - 5 * u, 3 * u, h * 0.2, bridge)
                if i < 6 {
                    var arch = Path()
                    arch.move(to: CGPoint(x: px, y: ry - 5 * u))
                    arch.addQuadCurve(to: CGPoint(x: px + 40 * u, y: ry - 5 * u), control: CGPoint(x: px + 20 * u, y: ry - 22 * u))
                    b.ctx.stroke(arch, with: .color(bridge), lineWidth: CGFloat(1.6 * u))
                }
            }
        }
        // 가까운 아파트
        let near = hx(day ? "#C9D3DC" : (dusk ? "#8A6F8E" : "#0E1533"))
        let roof = hx(day ? "#AEB9C4" : (dusk ? "#705A78" : "#0A1028"))
        let paneLit = day ? Color.white.opacity(0.75) : rgb(255, 214, 140, 0.95)
        let paneDark = day ? rgb(120, 150, 180, 0.55) : rgb(20, 28, 60, 0.8)
        var blocks = Path()
        var roofs = Path()
        var blockShade = Path()
        var panesOn = Path()
        var panesOff = Path()
        each(b, gap: 64 * u, factor: 0.3, offset: 0, scroll: scroll) { x, k in
            if hash(k, 8) < 0.35 { return }
            let bh = (38 + hash(k, 9) * 36) * u
            let bw = 48 * u
            let top = y1 - bh
            blocks.addRect(b.box(x, top, bw, bh))
            roofs.addRect(b.box(x, top, bw, 2 * u))
            blockShade.addRect(b.box(x + bw - 5 * u, top, 5 * u, bh))
            var row = 0
            for yy in stride(from: top + 6 * u, to: y1 - 4 * u, by: 6.5 * u) {
                var col = 0
                for xx in stride(from: x + 4 * u, to: x + bw - 8 * u, by: 6.5 * u) {
                    let pick = (k * 5 + row * 2 + col) % 3
                    let pane = b.box(xx, yy, 4 * u, 3.4 * u)
                    if pick == 0 { panesOn.addRect(pane) } else { panesOff.addRect(pane) }
                    col += 1
                }
                row += 1
            }
        }
        b.fill(blocks, near)
        b.fill(roofs, roof)
        b.fill(blockShade, .black.opacity(0.10))
        b.fill(panesOff, paneDark)
        b.fill(panesOn, paneLit)
        // 선로 옆 나무
        let leaf = hx(day ? "#4E9A5B" : (dusk ? "#5B5A6A" : "#0B1A22"))
        let leafLight = hx(day ? "#6DB56F" : (dusk ? "#7A6A72" : "#10242C"))
        let trunk = hx(day ? "#6B4A2E" : "#141414")
        var trunks = Path()
        var crowns = Path()
        var crownLights = Path()
        each(b, gap: 26 * u, factor: 0.55, offset: 0, scroll: scroll) { x, k in
            let r = (7 + hash(k, 10) * 5) * u
            trunks.addRect(b.box(x + r - 1 * u, y1 - r * 1.3, 2 * u, r * 1.3))
            crowns.addEllipse(in: b.box(x, y1 - r * 2.5, r * 2, r * 2))
            let small = r * 0.6
            crownLights.addEllipse(in: b.box(x + r - r * 0.3 - small, y1 - r * 1.7 - small, small * 2, small * 2))
        }
        b.fill(trunks, trunk)
        b.fill(crowns, leaf)
        b.fill(crownLights, leafLight)
        // 선로 바로 옆 전주와 전차선
        let pole = hx(day ? "#4A4F57" : (dusk ? "#3B2F45" : "#05070F"))
        each(b, gap: 190 * u, factor: 1, offset: 0, scroll: scroll) { x, _ in
            b.rect(x, y0 - 10 * u, 4 * u, h + 20 * u, pole)
            b.rect(x - 12 * u, y0 + 16 * u, 28 * u, 2 * u, pole)
        }
        b.rect(0, y0 + 12 * u, w, 1, .black.opacity(day ? 0.45 : 0.6))
    }

    // MARK: 객실(움직이지 않는 부분)

    static func interior(_ ctx: GraphicsContext, size: CGSize, tint: RGB, korail: Bool) {
        let b = Brush(ctx, size)
        var rng = LCG(seed: 977)
        walls(b)
        ceiling(b)
        luggageRack(b)
        for d in doors(b) { door(b, x: d.x, w: d.w, tint: tint) }
        floorArea(b, tint: tint, korail: korail, rng: &rng)
        bench(b, korail: korail)
        // 따뜻한 실내등: 전체를 살짝 물들이고, 천장 등에서 빛이 번지고, 구석은 어둡게, 고운 입자
        let area = b.box(0, b.y(top), b.w, b.y(end) - b.y(top))
        b.fill(Path(area), rgb(255, 206, 140, 0.06))
        var add = b.ctx
        add.blendMode = .plusLighter
        b.on(add).vgrad(0, b.y(0.30), b.w, 90 * b.u, [st(0, rgb(255, 226, 170, 0.14)), st(1, rgb(255, 226, 170, 0))])
        b.vgrad(0, b.y(cove), b.w, b.y(end) - b.y(cove), [st(0, rgb(255, 240, 214, 0.05)), st(0.55, .black.opacity(0)), st(1, rgb(30, 18, 10, 0.20))])
        b.ctx.fill(Path(area), with: .radialGradient(
            Gradient(colors: [rgb(40, 22, 8, 0), rgb(40, 22, 8, 0.26)]),
            center: CGPoint(x: b.w / 2, y: b.y(0.5)), startRadius: CGFloat(b.w * 0.35), endRadius: CGFloat(b.w * 0.9)))
        b.grain(in: area)
    }

    /// 흰 벽판(유리 자리는 뚫어 둔다)과 창틀
    private static func walls(_ b: Brush) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yCove = b.y(cove), yKick = b.y(kick), yEnd = b.y(end), yRack = b.y(rack)
        var wall = Path(b.box(0, yTop, w, yEnd - yTop))
        wall.addPath(glassPath(b))
        b.ctx.fill(wall, with: .linearGradient(
            Gradient(stops: [st(0, hx("#F6F6F4")), st(0.6, hx("#EFEFEC")), st(1, hx("#E2E2DE"))]),
            startPoint: CGPoint(x: 0, y: yCove), endPoint: CGPoint(x: 0, y: yKick)), style: FillStyle(eoFill: true))
        let win = window(b)
        for x in [win.x - 10 * u, win.x + win.w + 10 * u] {
            b.rect(x, yRack, 1, yKick - yRack, rgb(120, 125, 130, 0.25))
        }
        b.ctx.stroke(b.round(win.x, win.y, win.w, win.h, win.r), with: .color(hx("#17191C")), lineWidth: CGFloat(3.2 * u))
        b.ctx.stroke(b.round(win.x - 2.6 * u, win.y - 2.6 * u, win.w + 5.2 * u, win.h + 5.2 * u, 14 * u), with: .color(hx("#C9CDD2")), lineWidth: CGFloat(1 * u))
        b.rect(win.x + win.w / 2 - 1.5 * u, win.y, 3 * u, win.h, hx("#17191C"))
        b.vgrad(win.x, win.y + win.h + 3 * u, win.w, 9 * u, [st(0, rgb(40, 44, 50, 0.16)), st(1, rgb(40, 44, 50, 0))])
    }

    /// 천장과 긴 조명, 깔끔한 굽은 면
    private static func ceiling(_ b: Brush) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yCove = b.y(cove), yAd = b.y(adBottom)
        b.vgrad(0, yTop, w, yCove - yTop, [st(0, .white), st(1, hx("#F1F1EF"))])
        // 천장 판 이음이 맞은편 벽 쪽으로 모인다
        for x in stride(from: -240 * u, to: w + 240 * u, by: 48 * u) {
            b.line(x, yCove, ray(b, x, yCove, yTop), yTop, rgb(120, 125, 130, 0.28), 1)
        }
        let yLight = b.y(0.309)
        b.rrect(-4 * u, yLight, w + 8 * u, 5 * u, 2 * u, hx("#D5D8DB"))
        b.rrect(-4 * u, yLight + 1.2 * u, w + 8 * u, 3 * u, 1.5 * u, .white)
        var add = b.ctx
        add.blendMode = .plusLighter
        b.on(add).vgrad(0, yLight, w, 40 * u, [st(0, .white.opacity(0.35)), st(1, .white.opacity(0))])
        b.vgrad(0, yCove, w, yAd - yCove, [st(0, hx("#E9E9E6")), st(1, hx("#F4F4F2"))])
        b.rect(0, yCove, w, 1, rgb(120, 125, 130, 0.35))
    }

    /// 벽에서 튀어나온 선반: 구멍 뚫린 밑면이 올려다보이고 앞에 봉이 있다
    private static func luggageRack(_ b: Brush) {
        let u = b.u
        let yAd = b.y(adBottom), yRack = b.y(rack)
        let win = window(b)
        let x0 = win.x - 8 * u, x1 = win.x + win.w + 8 * u
        let sR = 1.2
        b.quad([(b.px(x0, 1), b.py(yRack, 1)), (b.px(x1, 1), b.py(yRack, 1)), (b.px(x1, sR), b.py(yRack, sR)), (b.px(x0, sR), b.py(yRack, sR))], hx("#C6CBD0"))
        var holes = Path()
        for f in [0.3, 0.6, 0.85] {
            let s = 1 + (sR - 1) * f
            for x in stride(from: x0 + 4 * u, to: x1, by: 5 * u) {
                holes.addRect(b.box(b.px(x, s), b.py(yRack, s) - 0.6, 1.6 * u, 1.2 * u))
            }
        }
        b.fill(holes, rgb(60, 66, 74, 0.5))
        b.vgrad(x0, yRack + 1 * u, x1 - x0, 15 * u, [st(0, rgb(40, 44, 50, 0.22)), st(1, rgb(40, 44, 50, 0))])
        for k in 0..<5 {
            let x = x0 + 4 * u + Double(k) * (x1 - x0 - 8 * u) / 4
            var arm = Path()
            arm.move(to: CGPoint(x: x, y: yAd + 1 * u))
            arm.addQuadCurve(to: CGPoint(x: b.px(x, sR), y: b.py(yRack, sR)), control: CGPoint(x: x, y: yRack + 2 * u))
            b.ctx.stroke(arm, with: .color(hx("#A7ADB3")), lineWidth: CGFloat(2.4 * u))
        }
        b.at(sR).vgrad(x0 - 2 * u, yRack - 1.5 * u, x1 - x0 + 4 * u, 3.5 * u, [st(0, hx("#F4F6F8")), st(0.5, hx("#AEB4BA")), st(1, hx("#7B8188"))])
    }

    /// 출입문: 문틀 · 문 위 노선도 · 결이 있는 스테인리스 문짝 · 검은 고무 테 · 주의 표시 · 문턱
    private static func door(_ b: Brush, x dx: Double, w dw: Double, tint: RGB) {
        let u = b.u
        let yAd = b.y(adBottom), yKick = b.y(kick)
        b.rect(dx - 4 * u, yAd, dw + 8 * u, yKick - yAd + 2 * u, hx("#9EA4AA"))
        b.rrect(dx, yAd + 3 * u, dw, 13 * u, 2 * u, hx("#FBFBF9"))
        b.rect(dx + 6 * u, yAd + 9 * u, dw - 12 * u, 1.6 * u, tint.color())
        for x in stride(from: dx + 9 * u, to: dx + dw - 6 * u, by: 9 * u) {
            let stop = Path(ellipseIn: b.box(x - 2 * u, yAd + 7.8 * u, 4 * u, 4 * u))
            b.fill(stop, .white)
            b.ctx.stroke(stop, with: .color(tint.color()), lineWidth: CGFloat(1.1 * u))
        }
        let g = doorGlass(b, dx)
        let glass = b.round(g.x, g.y, g.w, g.h, g.r)
        var leaf = Path(b.box(dx, yAd + 19 * u, dw, yKick - yAd - 19 * u))
        leaf.addPath(glass)
        b.ctx.fill(leaf, with: .linearGradient(
            Gradient(stops: [st(0, hx("#B7BCC2")), st(0.25, hx("#E2E5E8")), st(0.5, hx("#C9CDD2")), st(0.75, hx("#E8EBED")), st(1, hx("#B4B9BF"))]),
            startPoint: CGPoint(x: dx, y: 0), endPoint: CGPoint(x: dx + dw, y: 0)), style: FillStyle(eoFill: true))
        var grain = Path()
        for y in stride(from: yAd + 22 * u, to: yKick, by: 3 * u) {
            grain.addRect(b.box(dx, y, dw, 0.6))
        }
        var clipped = b.ctx
        clipped.clip(to: leaf, style: FillStyle(eoFill: true))
        clipped.fill(grain, with: .color(.white.opacity(0.22)))
        b.ctx.stroke(glass, with: .color(hx("#1B1D20")), lineWidth: CGFloat(2.6 * u))
        let seam = dx < 0 ? dx + dw - 1.5 * u : dx
        b.rect(seam, yAd + 19 * u, 1.5 * u, yKick - yAd - 19 * u, hx("#2A2D31"))
        let sx = g.x + g.w / 2
        let sy = g.y + g.h + 14 * u
        var caution = Path()
        caution.move(to: CGPoint(x: sx, y: sy - 6 * u))
        caution.addLine(to: CGPoint(x: sx + 6 * u, y: sy + 4 * u))
        caution.addLine(to: CGPoint(x: sx - 6 * u, y: sy + 4 * u))
        caution.closeSubpath()
        b.fill(caution, hx("#F2C230"))
        b.rect(sx - 0.7 * u, sy - 2.5 * u, 1.4 * u, 4 * u, hx("#1B1B1B"))
        b.rect(dx - 4 * u, yKick - 2 * u, dw + 8 * u, 4 * u, hx("#7C8288"))
        b.rect(dx - 4 * u, yKick + 2 * u, dw + 8 * u, 3 * u, hx("#E2B92F"))
    }

    /// 한 칸의 자리 수
    static let seats = 5
    /// 의자가 벽에서 우리 쪽으로 나온 깊이
    static let sSeat = 1.2
    /// 등받이 아래쪽 깊이(등받이가 살짝 누워 있다)
    static let sBack = 1.05

    /// 깊이 s에서 바닥의 화면 높이
    private static func floorY(_ b: Brush, _ s: Double) -> Double {
        b.py(b.y(kick) + 5 * b.u, s)
    }

    /// 바닥: 점박이 회색 바탕 · 맞은편으로 모이는 이음 · 색 길(서울: 가라앉힌 노선색, 코레일: 짙은 남색) · 의자 그림자
    private static func floorArea(_ b: Brush, tint: RGB, korail: Bool, rng: inout LCG) {
        let u = b.u, w = b.w
        let yKick = b.y(kick), yEnd = b.y(end)
        let y0 = yKick + 5 * u
        b.vgrad(0, y0, w, yEnd - yKick, [st(0, hx("#B9BBBD")), st(0.3, hx("#C9CBCD")), st(1, hx("#BFC1C4"))])
        b.rect(0, y0, w, 1, .black.opacity(0.12))
        var light = Path()
        var dark = Path()
        for _ in 0..<420 {
            let x = rng.next() * w
            let y = y0 + 1 * u + rng.next() * (yEnd - yKick)
            if rng.next() > 0.5 { light.addRect(b.box(x, y, 1.2, 1)) } else { dark.addRect(b.box(x, y, 1.2, 1)) }
        }
        b.fill(light, .white.opacity(0.3))
        b.fill(dark, rgb(60, 64, 70, 0.22))
        for x in stride(from: -400 * u, to: w + 400 * u, by: 70 * u) {
            b.line(x, yEnd, ray(b, x, yEnd, y0), y0, rgb(70, 74, 80, 0.28), 1)
        }
        // 색 길은 한 톤 가라앉힌다
        let lane = korail ? RGB(hex: "#3F4E78") : tint.mix(RGB(hex: "#5A6B60"), 0.4).shade(0.86)
        let yLane = floorY(b, 1.5)
        b.vgrad(0, yLane, w, yEnd - yLane, [st(0, lane.shade(0.92).color()), st(0.2, lane.color()), st(1, lane.shade(1.05).color())])
        b.rect(0, yLane, w, 1, .white.opacity(0.35))
        b.vgrad(0, yLane + 8 * u, w, 18 * u, [st(0, .white.opacity(0)), st(0.5, .white.opacity(0.28)), st(1, .white.opacity(0))])
        for x in stride(from: -400 * u, to: w + 400 * u, by: 70 * u) {
            b.line(x, yEnd, ray(b, x, yEnd, yLane), yLane, .white.opacity(0.14), 1)
        }
        let bx = 74 * u, bw = 242 * u
        // 의자가 바닥에 드리운 깊은 그림자
        let far = sSeat + 0.1
        b.soft(7) { s in
            s.quad([(b.px(bx - 8 * u, 1), floorY(b, 1)), (b.px(bx + bw + 8 * u, 1), floorY(b, 1)),
                    (b.px(bx + bw + 10 * u, far), floorY(b, far)), (b.px(bx - 10 * u, far), floorY(b, far))], rgb(14, 16, 22, 0.42))
        }
    }

    /// 긴 의자 다섯 자리. 등받이는 벽에 기대 있고 방석이 우리 쪽으로 나온다. 자리 사이는 굴곡과 봉제선으로 나뉜다.
    /// 의자 밑 온풍기 통풍구(긴 틈) · 양 끝 유리 칸막이와 선반까지 올라가는 봉.
    private static func bench(_ b: Brush, korail: Bool) {
        let u = b.u
        let ySeatB = b.y(seatBack), ySeat = b.y(seat), yKick = b.y(kick), yRack = b.y(rack)
        let bx = 74 * u, bw = 242 * u
        let n = seats
        let sw = bw / Double(n)
        let fabric = seatColor(korail)
        // 의자 밑 판: 가로로 긴 온풍기 틈 세 줄, 방석 바로 아래는 깊은 그늘
        let under = b.at(sSeat - 0.06)
        let y0 = ySeat + 4 * u
        let hh = yKick + 5 * u - y0
        under.vgrad(bx + 3 * u, y0, bw - 6 * u, hh, [st(0, hx("#4E5459")), st(0.2, hx("#C9CDD1")), st(0.65, hx("#B9BEC3")), st(1, hx("#8E949A"))])
        for r in 0..<3 {
            let y = y0 + hh * (0.36 + Double(r) * 0.2)
            for x in stride(from: bx + 12 * u, to: bx + bw - 30 * u, by: 28 * u) {
                under.rrect(x, y, 23 * u, 1.8 * u, 0.9 * u, rgb(30, 34, 40, 0.62))
                under.rect(x + 1 * u, y + 1.8 * u, 21 * u, 0.7, .white.opacity(0.5))
            }
        }
        under.vgrad(bx + 3 * u, y0, bw - 6 * u, hh * 0.32, [st(0, rgb(10, 12, 16, 0.55)), st(1, rgb(10, 12, 16, 0))])
        // 천 뒤와 밑의 어두운 틀
        b.fill(b.round(bx - 1 * u, ySeatB - 2 * u, bw + 2 * u, ySeat - ySeatB + 5 * u, top: 5 * u, bottom: 0), fabric.shade(0.36).color())
        let dark = fabric.shade(0.34).color()
        b.rect(b.px(bx, sBack), ySeat - 2 * u, bw * sBack, b.py(ySeat, sBack) - ySeat + 3 * u, dark)
        b.quad([(b.px(bx, sBack), b.py(ySeat, sBack)), (b.px(bx + bw, sBack), b.py(ySeat, sBack)),
                (b.px(bx + bw, sSeat), b.py(ySeat, sSeat)), (b.px(bx, sSeat), b.py(ySeat, sSeat))], dark)
        for i in 0..<n {
            let x = bx + Double(i) * sw
            seatPad(b, x0: x + 0.5 * u, x1: x + sw - 0.5 * u, color: fabric)
        }
        // 양 끝 유리 칸막이(스테인리스 테)와 앞쪽 봉
        let ends: [(Double, Double)] = [(bx - 5 * u, 1), (bx + bw + 5 * u, -1)]
        let sf = sSeat + 0.02
        for end in ends {
            let ex = end.0, dir = end.1
            let tbx = b.px(ex, 1), tby = b.py(b.y(0.5), 1)
            let tfx = b.px(ex, sf), tfy = b.py(b.y(0.5), sf)
            let bfy = floorY(b, sf), bby = floorY(b, 1)
            let glass = b.poly([(tbx, tby), (tfx, tfy), (tfx, bfy), (tbx, bby)])
            b.fill(glass, rgb(190, 220, 232, 0.34))
            b.grad(glass, tbx, tby, tfx, bfy, [st(0, .white.opacity(0.5)), st(0.35, .white.opacity(0.05)), st(1, .white.opacity(0.22))])
            var frame = Path()
            frame.move(to: CGPoint(x: tbx, y: bby))
            frame.addLine(to: CGPoint(x: tbx, y: tby))
            frame.addLine(to: CGPoint(x: tfx, y: tfy))
            b.ctx.stroke(frame, with: .color(hx("#AEB4BA")), style: StrokeStyle(lineWidth: CGFloat(2.2 * u), lineJoin: .round))
            b.line(tbx, tby - 0.8 * u, tfx, tfy - 0.8 * u, .white.opacity(0.7), 0.8)
            var pipe = Path()
            pipe.move(to: CGPoint(x: tfx, y: bfy - 1 * u))
            pipe.addLine(to: CGPoint(x: tfx, y: b.py(b.y(0.44), sSeat)))
            pipe.addQuadCurve(to: CGPoint(x: b.px(ex + dir * 3 * u, 1.2), y: b.py(yRack, 1.2)), control: CGPoint(x: tfx, y: b.py(yRack, 1.2) + 6 * u))
            let coats: [(Double, String)] = [(4.8, "#7C838A"), (3, "#CDD2D7"), (1, "#F8FAFB")]
            for coat in coats {
                b.ctx.stroke(pipe, with: .color(hx(coat.1)), style: StrokeStyle(lineWidth: CGFloat(coat.0 * u), lineCap: .round))
            }
        }
    }

    /// 모켓 천 무늬: 줄마다 어긋나게 놓인 밝은 점과 어두운 짧은 줄
    private static func moquette(_ light: inout Path, _ dark: inout Path, row: Int, x0: Double, x1: Double, y: Double, scale: Double, u: Double) {
        let step = 4.4 * u
        let shift = row % 2 == 1 ? 2.2 * u : 0
        var k = 0
        for x in stride(from: x0 + 1.5 * u + shift, to: x1, by: step) {
            if (row + k) % 3 == 0 {
                dark.addRect(CGRect(x: x - 0.8 * u * scale, y: y, width: 2.2 * u * scale, height: 0.8 * u))
            } else {
                light.addRect(CGRect(x: x, y: y, width: 0.9 * u * scale, height: 0.9 * u))
            }
            k += 1
        }
    }

    /// 자리 하나: 날렵한 등받이(위가 살짝 볼록하고 허리가 들어감), 모켓 천 무늬, 어깨 봉제선, 위쪽과 앞 모서리에 조명 빛
    private static func seatPad(_ b: Brush, x0 a0: Double, x1 a1: Double, color c: RGB) {
        let u = b.u
        let ySeatB = b.y(seatBack), ySeat = b.y(seat)
        let white = RGB(hex: "#FFFFFF")
        let lightDot = c.mix(white, 0.5)
        let darkDash = c.shade(0.7)
        let warm = rgb(255, 244, 220)
        // 등받이: 위는 벽(깊이 1), 아래는 조금 앞(sBack)
        let tlx = b.px(a0, 1), trx = b.px(a1, 1), topY = b.py(ySeatB, 1)
        let blx = b.px(a0, sBack), brx = b.px(a1, sBack), footY = b.py(ySeat, sBack)
        let height = footY - topY, width = trx - tlx
        let rr = 6 * u
        var back = Path()
        back.move(to: CGPoint(x: blx, y: footY))
        back.addQuadCurve(to: CGPoint(x: tlx, y: topY + rr), control: CGPoint(x: tlx + 1.2 * u, y: topY + height * 0.5))
        back.addQuadCurve(to: CGPoint(x: tlx + rr, y: topY), control: CGPoint(x: tlx, y: topY + 0.5 * u))
        back.addQuadCurve(to: CGPoint(x: trx - rr, y: topY), control: CGPoint(x: tlx + width / 2, y: topY - 2 * u))
        back.addQuadCurve(to: CGPoint(x: trx, y: topY + rr), control: CGPoint(x: trx, y: topY + 0.5 * u))
        back.addQuadCurve(to: CGPoint(x: brx, y: footY), control: CGPoint(x: trx - 1.2 * u, y: topY + height * 0.5))
        back.closeSubpath()
        b.grad(back, 0, topY, 0, footY, [st(0, c.shade(1.14).color()), st(0.4, c.color()), st(1, c.shade(0.72).color())])
        var backClip = b.ctx
        backClip.clip(to: back)
        let inBack = b.on(backClip)
        var dots = Path()
        var dashes = Path()
        var row = 0
        for y in stride(from: topY + 3 * u, to: footY, by: 3.4 * u) {
            moquette(&dots, &dashes, row: row, x0: tlx, x1: trx, y: y, scale: 1, u: u)
            row += 1
        }
        inBack.fill(dashes, darkDash.color(0.55))
        inBack.fill(dots, lightDot.color(0.6))
        // 몸의 굴곡: 양옆과 발치는 어둡고 위쪽은 조명을 받는다
        inBack.hgrad(tlx - 2, topY - 3 * u, width + 4, height + 3 * u,
                     [st(0, .black.opacity(0.26)), st(0.2, .black.opacity(0)), st(0.8, .black.opacity(0)), st(1, .black.opacity(0.28))])
        inBack.vgrad(tlx - 2, topY - 3 * u, width + 4, height * 0.3 + 3 * u, [st(0, warm.opacity(0.42)), st(1, warm.opacity(0))])
        inBack.vgrad(tlx - 2, footY - height * 0.22, width + 4, height * 0.22, [st(0, .black.opacity(0)), st(1, .black.opacity(0.26))])
        // 어깨를 가로지르는 봉제선(박음질 한 줄과 땀 한 줄)
        let seamY = topY + height * 0.27
        var seam = Path()
        seam.move(to: CGPoint(x: tlx + 1 * u, y: seamY))
        seam.addQuadCurve(to: CGPoint(x: trx - 1 * u, y: seamY), control: CGPoint(x: tlx + width / 2, y: topY + height * 0.34))
        b.ctx.stroke(seam, with: .color(c.shade(0.5).color(0.75)), lineWidth: 0.9)
        var stitch = Path()
        stitch.move(to: CGPoint(x: tlx + 1 * u, y: seamY + 1.6 * u))
        stitch.addQuadCurve(to: CGPoint(x: trx - 1 * u, y: seamY + 1.6 * u), control: CGPoint(x: tlx + width / 2, y: topY + height * 0.34 + 1.6 * u))
        b.ctx.stroke(stitch, with: .color(c.mix(white, 0.6).color(0.7)), style: StrokeStyle(lineWidth: 0.7, dash: [CGFloat(1.6 * u), CGFloat(1.6 * u)]))
        // 위 모서리에 맺힌 빛
        var edge = Path()
        edge.move(to: CGPoint(x: tlx + rr, y: topY + 0.7 * u))
        edge.addQuadCurve(to: CGPoint(x: trx - rr, y: topY + 0.7 * u), control: CGPoint(x: tlx + width / 2, y: topY - 1.3 * u))
        b.ctx.stroke(edge, with: .color(rgb(255, 246, 226, 0.75)), lineWidth: 1.1)
        // 방석 윗면: 등받이 발치에서 둥근 앞 모서리까지
        let cbl = b.px(a0, sBack), cbr = b.px(a1, sBack)
        let cfl = b.px(a0 - 0.3 * u, sSeat), cfr = b.px(a1 + 0.3 * u, sSeat), frontY = b.py(ySeat, sSeat)
        var cushion = Path()
        cushion.move(to: CGPoint(x: cbl, y: footY))
        cushion.addLine(to: CGPoint(x: cbr, y: footY))
        cushion.addLine(to: CGPoint(x: cfr, y: frontY - 3.5 * u))
        cushion.addQuadCurve(to: CGPoint(x: cfr - 4.5 * u, y: frontY), control: CGPoint(x: cfr, y: frontY))
        cushion.addLine(to: CGPoint(x: cfl + 4.5 * u, y: frontY))
        cushion.addQuadCurve(to: CGPoint(x: cfl, y: frontY - 3.5 * u), control: CGPoint(x: cfl, y: frontY))
        cushion.closeSubpath()
        b.grad(cushion, 0, footY, 0, frontY, [st(0, c.shade(0.5).color()), st(0.35, c.shade(0.9).color()), st(1, c.shade(1.12).color())])
        var cushionClip = b.ctx
        cushionClip.clip(to: cushion)
        let inCushion = b.on(cushionClip)
        var seatDots = Path()
        var seatDashes = Path()
        var seatRow = 0
        for f in [0.2, 0.42, 0.64, 0.86] {
            let s = sBack + (sSeat - sBack) * f
            moquette(&seatDots, &seatDashes, row: seatRow, x0: b.px(a0, s), x1: b.px(a1, s), y: b.py(ySeat, s), scale: s, u: u)
            seatRow += 1
        }
        inCushion.fill(seatDashes, darkDash.color(0.5))
        inCushion.fill(seatDots, lightDot.color(0.55))
        inCushion.hgrad(cfl - 2, footY, cfr - cfl + 4, frontY - footY,
                        [st(0, .black.opacity(0.24)), st(0.18, .black.opacity(0)), st(0.82, .black.opacity(0)), st(1, .black.opacity(0.26))])
        inCushion.vgrad(cfl - 2, frontY - 5 * u, cfr - cfl + 4, 5 * u, [st(0, warm.opacity(0)), st(1, warm.opacity(0.40))])
        // 얇고 둥근 앞 모서리
        let front = b.at(sSeat)
        let lipShape = b.round(a0 - 0.2 * u, ySeat - 1 * u, a1 - a0 + 0.4 * u, 7 * u, top: 2 * u, bottom: 3.5 * u)
        front.grad(lipShape, 0, ySeat - 1 * u, 0, ySeat + 6 * u, [st(0, c.shade(1.22).color()), st(0.3, c.color()), st(1, c.shade(0.5).color())])
        front.grad(lipShape, a0, 0, a1, 0, [st(0, .black.opacity(0.22)), st(0.18, .black.opacity(0)), st(0.82, .black.opacity(0)), st(1, .black.opacity(0.24))])
        front.rrect(a0 + 3 * u, ySeat - 0.5 * u, a1 - a0 - 6 * u, 1.1 * u, 0.5 * u, rgb(255, 246, 226, 0.6))
    }

    // MARK: 바로 앞의 봉과 손잡이(흔들림)

    /// 우리 쪽 봉(가까워서 굵다)과 손잡이 열. 열차가 흔들리면 손잡이가 따라 흔들린다. 서울: 왼쪽 빨강·오른쪽 노선색, 코레일: 밤색.
    static func handles(_ ctx: GraphicsContext, size: CGSize, time t: Double, speed: Double, tint: RGB, korail: Bool) {
        let b = Brush(ctx, size)
        let u = b.u
        let yRail = b.y(rail)
        let yTop = b.y(top) - 20 * u, yEnd = b.y(end) + 20 * u
        for px in [20 * u, b.w - 29 * u] {
            b.rect(px + 7 * u, yTop, 9 * u, yEnd - yTop, rgb(20, 24, 28, 0.16))
            b.hgrad(px, yTop, 9 * u, yEnd - yTop, [st(0, hx("#6F767D")), st(0.3, hx("#F4F6F8")), st(0.55, hx("#BCC2C8")), st(1, hx("#5F666D"))])
        }
        b.vgrad(-20 * u, yRail - 2.4 * u, b.w + 40 * u, 4.8 * u, [st(0, hx("#F6F8FA")), st(0.5, hx("#B9BFC5")), st(1, hx("#7C838A"))])
        // 손잡이는 한 줄, 한 색으로 가지런히(창 위에서 끝난다)
        let ring = korail ? RGB(hex: "#7A2E2E") : tint
        let cuff = hx(korail ? "#5A2323" : "#FBFBFA")
        for k in 0..<7 {
            let x = (57 + Double(k) * 46) * u
            let swing = sin(t * 1.9 + Double(k) * 0.8) * 0.10 + sin(t * 3.3 + Double(k) * 1.9) * 0.03
            let sway = swing * max(speed, 0.06)
            let length = 15 * u
            let ex = x + sin(sway) * length
            let ey = yRail + cos(sway) * length
            b.line(x, yRail + 2 * u, ex, ey, hx("#F2F2EF"), 3 * u)
            // 끈 방향을 따라 돌린 좌표로 손잡이를 그린다
            func pt(_ dx: Double, _ dy: Double) -> CGPoint {
                CGPoint(x: ex + dx * cos(sway) + dy * sin(sway), y: ey - dx * sin(sway) + dy * cos(sway))
            }
            var cuffPath = Path()
            cuffPath.move(to: pt(0, -0.5 * u))
            cuffPath.addLine(to: pt(0, 5 * u))
            ctx.stroke(cuffPath, with: .color(cuff), style: StrokeStyle(lineWidth: CGFloat(5.6 * u), lineCap: .round))
            var tri = Path()
            tri.move(to: pt(0, 5.5 * u))
            tri.addLine(to: pt(8 * u, 18 * u))
            tri.addLine(to: pt(-8 * u, 18 * u))
            tri.closeSubpath()
            ctx.stroke(tri, with: .color(ring.shade(0.7).color()), style: StrokeStyle(lineWidth: CGFloat(4 * u), lineJoin: .round))
            ctx.stroke(tri, with: .color(ring.shade(1.15).color()), style: StrokeStyle(lineWidth: CGFloat(1.7 * u), lineJoin: .round))
        }
    }
}

/// 객실 그림(값이 같으면 다시 그리지 않는다)
private struct TrainInteriorLayer: View, Equatable {
    let hex: String
    let korail: Bool
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            TrainArt.interior(ctx, size: size, tint: RGB(hex: hex), korail: korail)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 열차 안: 긴 의자에 앉아 맞은편을 바라본 모습.
/// 창밖: 달리는 중 터널 등이 지나가고 → 감속하며 느려지다 승강장 벽이 미끄러져 들어온다. 지상 구간은 시간대에 맞는 하늘과 건물.
/// 달리는 중에만 그림 전체가 아주 살짝 흔들리고 손잡이가 따라 흔들린다.
struct TrainFullScene: View {
    let line: SubwayLine
    let current: String
    let next: String?
    var motion: RideMotion = .moving
    var aboveGround = false
    @State private var scroller = Scroller()
    @State private var speedSmooth = Smoother()
    @State private var platformSmooth = Smoother()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let monitor = TrainArt.monitorRect(size)
            let korail = TrainArt.isKorail(line.id)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let rel = t.truncatingRemainder(dividingBy: 1000)
                let speed = speedSmooth.step(to: motion.speed, at: t, rate: 0.7)
                let platform = platformSmooth.step(to: motion.platform, at: t, rate: 1.1)
                let pos = scroller.advance(to: t, speed: speed)
                let hour = KST.calendar.component(.hour, from: context.date)
                // 달릴 때만: 느린 좌우 흔들림에 잔떨림을 조금
                let jx = (sin(rel * 1.3) * 1.2 + sin(rel * 2.9) * 0.5 + sin(rel * 19.0) * 0.2) * speed
                let jy = (sin(rel * 4.7) * 0.4 + sin(rel * 7.3) * 0.25 + sin(rel * 23.0) * 0.15) * speed
                // 가까운 것일수록 더 크게 흔들려서 깊이가 느껴진다
                ZStack(alignment: .topLeading) {
                    Group {
                        Canvas { ctx, size in
                            TrainArt.outside(ctx, size: size, tint: RGB(hex: line.color), pos: pos, speed: speed,
                                             platform: platform, above: aboveGround, hour: hour, time: rel)
                        }
                        TrainInteriorLayer(hex: line.color, korail: korail, size: size).equatable()
                        StationTicker(line: line, current: current, next: next, phase: rel)
                            .frame(width: monitor.width, height: monitor.height)
                            .offset(x: monitor.minX, y: monitor.minY)
                    }
                    .offset(x: jx, y: jy)
                    Canvas { ctx, size in
                        TrainArt.handles(ctx, size: size, time: rel, speed: speed, tint: RGB(hex: line.color), korail: korail)
                    }
                    .offset(x: jx * 2.4, y: jy * 1.6)
                }
                .scaleEffect(1.02)
            }
        }
        .background(Color(hex: "#EFEFEC"))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// 천장 가운데 안내 화면: 노선 배지, 이번 역(밝게)과 다음 역, 그 사이로 흐르는 화살표, 아래 노선색 줄.
/// 역이 바뀌면 새 이름이 아래에서 위로 밀려 올라온다.
private struct StationTicker: View {
    let line: SubwayLine
    let current: String
    let next: String?
    /// 화살표가 흐르는 박자(초)
    let phase: Double

    var body: some View {
        let tint = Color.lineOnDark(line.color)
        HStack(spacing: 8) {
            LineBadge(line: line, size: 18)
            station(label: "이번 역", name: current, tint: tint, strong: true)
            if let next {
                arrows(tint)
                station(label: "다음 역", name: next, tint: tint, strong: false)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: "#1B2130"), Color(hex: "#0E1119")], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) {
            LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 9)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(tint).frame(height: 2.5) }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(LinearGradient(colors: [Color(hex: "#E6E9EC"), Color(hex: "#8D939A")], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
        .animation(.easeInOut(duration: 0.35), value: current)
    }

    private func station(label: String, name: String, tint: Color, strong: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(tint)
            Text(name)
                .font(.system(size: 13, weight: strong ? .heavy : .bold))
                .foregroundStyle(strong ? Color.white : Color.white.opacity(0.72))
                .shadow(color: tint.opacity(strong ? 0.7 : 0), radius: 3)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .id(name)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    /// 다음 역 쪽으로 차례로 밝아지는 화살표 셋
    private func arrows(_ tint: Color) -> some View {
        HStack(spacing: -2) {
            ForEach(0..<3, id: \.self) { i in
                let wave = sin(phase * 3.2 - Double(i) * 0.9)
                let glow = 0.25 + 0.75 * max(0, wave)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(tint)
                    .opacity(glow)
            }
        }
    }
}
