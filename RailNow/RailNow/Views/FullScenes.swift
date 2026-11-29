import SwiftUI

// 안내 화면 전체를 채우는 지하철역 그림(잇고가 직접 그린 그림).
// 통로 한가운데 서서 앞을 바라보는 한 점 투시로 그린다: 실제 치수(미터)로 잡은 점을 화면에 투영한다.
// 위 30%쯤은 안내 띠에, 아래 21%쯤은 정보 띠에 가려지므로 소실점을 화면 54% 높이에 둔다.

private enum P {
    static let amber = Color(hex: "#FFE27A")
    static let ledGreen = Color(hex: "#8FF5C8")
    static let ledRed = Color(hex: "#FF8F8F")
}

// MARK: - 투시 도구

/// 공간의 한 점(미터). x: 왼쪽(-)·오른쪽(+), y: 바닥에서 높이, z: 앞으로 거리
private struct V3 {
    let x: Double
    let y: Double
    let z: Double
    init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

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

/// 눈높이 eye(미터)에서 앞을 보는 카메라
private struct Cam {
    let cx: Double
    let cy: Double
    let f: Double
    let eye: Double

    /// fov: 화면 너비에 대한 초점 거리 비율(작을수록 넓게 보인다)
    init(size: CGSize, eye: Double, fov: Double = 0.62) {
        cx = Double(size.width) / 2
        cy = Double(size.height) * 0.545
        f = Double(size.width) * fov
        self.eye = eye
    }

    func p(_ v: V3) -> CGPoint {
        CGPoint(x: cx + f * v.x / v.z, y: cy - f * (v.y - eye) / v.z)
    }
}

/// 옆면(x 고정) 네모
private func wx(_ x: Double, _ y0: Double, _ y1: Double, _ z0: Double, _ z1: Double) -> [V3] {
    [V3(x, y0, z0), V3(x, y0, z1), V3(x, y1, z1), V3(x, y1, z0)]
}

/// 바닥·천장처럼 누운 면(y 고정) 네모
private func fy(_ y: Double, _ x0: Double, _ x1: Double, _ z0: Double, _ z1: Double) -> [V3] {
    [V3(x0, y, z0), V3(x0, y, z1), V3(x1, y, z1), V3(x1, y, z0)]
}

/// 정면을 보는 면(z 고정) 네모
private func fz(_ z: Double, _ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double) -> [V3] {
    [V3(x0, y0, z), V3(x1, y0, z), V3(x1, y1, z), V3(x0, y1, z)]
}

/// 투영해서 그리는 붓. 멀수록 fog 색으로 조금씩 흐려진다.
private struct Pen {
    var ctx: GraphicsContext
    let cam: Cam
    let size: CGSize
    let fog: RGB
    let fogDiv: Double
    let fogMax: Double

    func on(_ other: GraphicsContext) -> Pen {
        var p = self
        p.ctx = other
        return p
    }

    func k(_ z: Double) -> Double {
        min(fogMax, max(0, (z - 0.3) / fogDiv))
    }

    func tone(_ c: RGB, _ z: Double, _ a: Double = 1) -> Color {
        c.mix(fog, k(z)).color(a)
    }

    func path(_ pts: [V3]) -> Path {
        var p = Path()
        for (i, v) in pts.enumerated() {
            let q = cam.p(v)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    var full: Path { Path(CGRect(origin: .zero, size: size)) }

    func fill(_ pts: [V3], _ c: RGB) {
        ctx.fill(path(pts), with: .color(tone(c, pts[0].z)))
    }

    func fill(_ pts: [V3], _ c: RGB, z: Double) {
        ctx.fill(path(pts), with: .color(tone(c, z)))
    }

    func fill(_ pts: [V3], color: Color) {
        ctx.fill(path(pts), with: .color(color))
    }

    func fill(_ pts: [V3], from a: V3, to b: V3, _ stops: [Gradient.Stop]) {
        ctx.fill(path(pts), with: .linearGradient(Gradient(stops: stops), startPoint: cam.p(a), endPoint: cam.p(b)))
    }

    func fill(path: Path, from a: V3, to b: V3, _ stops: [Gradient.Stop]) {
        ctx.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: cam.p(a), endPoint: cam.p(b)))
    }

    /// 모서리를 둥글린 다각형을 길에 더한다(rm: 미터 단위 반지름, 가장 짧은 변의 cap 비율을 넘지 않는다)
    func addRounded(_ pts: [V3], _ rm: Double, cap: Double = 0.3, into path: inout Path) {
        let q = pts.map { cam.p($0) }
        let n = q.count
        guard n >= 3 else { return }
        var minSide = Double.greatestFiniteMagnitude
        var zr = Double.greatestFiniteMagnitude
        for i in 0..<n {
            let a = q[i]
            let b = q[(i + 1) % n]
            let dx = Double(a.x - b.x)
            let dy = Double(a.y - b.y)
            minSide = min(minSide, (dx * dx + dy * dy).squareRoot())
            zr = min(zr, pts[i].z)
        }
        let r = CGFloat(min(cam.f * rm / max(zr, 0.6), minSide * cap))
        let start = CGPoint(x: (q[n - 1].x + q[0].x) / 2, y: (q[n - 1].y + q[0].y) / 2)
        path.move(to: start)
        for i in 0..<n {
            let a = q[i]
            let b = q[(i + 1) % n]
            let mid = i == n - 1 ? start : CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            path.addArc(tangent1End: a, tangent2End: mid, radius: r)
        }
        path.closeSubpath()
    }

    func rounded(_ pts: [V3], _ rm: Double, cap: Double = 0.3) -> Path {
        var p = Path()
        addRounded(pts, rm, cap: cap, into: &p)
        return p
    }

    /// 마무리: 따뜻한 조명 번짐 · 소실점 쪽 옅은 빛 · 가장자리만 아주 살짝 따뜻하게 어둡게
    func finish(lights: [[V3]], haze: Double) {
        var glowCtx = ctx
        glowCtx.blendMode = .plusLighter
        glowCtx.drawLayer { layer in
            layer.addFilter(.blur(radius: 24))
            let glow = on(layer)
            for quad in lights {
                glow.fill(quad, color: Color(hex: "#FFF0D2").opacity(0.12))
            }
        }
        let warm = Color(hex: "#FFF8E8")
        let center = CGPoint(x: cam.cx, y: cam.cy - 6)
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [warm.opacity(haze), warm.opacity(0)]),
            center: center, startRadius: 0, endRadius: size.width * 0.22))
        let edge = Color(hex: "#78503C")
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [edge.opacity(0), edge.opacity(0.07)]),
            center: CGPoint(x: cam.cx, y: cam.cy), startRadius: size.width * 0.35, endRadius: size.height * 0.75))
    }

    /// 스테인리스 봉: 점들을 부드럽게 잇고 가운데에 빛을 얹는다
    func pipe(_ pts: [V3], radius: Double) {
        guard pts.count >= 2 else { return }
        let q = pts.map { cam.p($0) }
        var z = Double.greatestFiniteMagnitude
        for v in pts { z = min(z, v.z) }
        let lw = max(1.6, cam.f * radius * 3.2 / z)
        var path = Path()
        path.move(to: q[0])
        if q.count > 2 {
            for i in 1..<(q.count - 1) {
                let mid = CGPoint(x: (q[i].x + q[i + 1].x) / 2, y: (q[i].y + q[i + 1].y) / 2)
                path.addQuadCurve(to: mid, control: q[i])
            }
        }
        path.addLine(to: q[q.count - 1])
        ctx.stroke(path, with: .color(tone(RGB(hex: "#A9B7C8"), z)), style: StrokeStyle(lineWidth: CGFloat(lw), lineCap: .round, lineJoin: .round))
        ctx.stroke(path, with: .color(tone(RGB(hex: "#DDE6EF"), z)), style: StrokeStyle(lineWidth: CGFloat(lw * 0.62), lineCap: .round, lineJoin: .round))
        ctx.stroke(path, with: .color(tone(RGB(hex: "#F6F8FA"), z)), style: StrokeStyle(lineWidth: CGFloat(lw * 0.22), lineCap: .round, lineJoin: .round))
    }

    func line(_ a: V3, _ b: V3, _ color: Color, _ width: Double, round: Bool = false) {
        var p = Path()
        p.move(to: cam.p(a))
        p.addLine(to: cam.p(b))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: CGFloat(width), lineCap: round ? .round : .butt))
    }

    /// 화면 가장자리를 살짝 어둡게
    func vignette(_ strength: Double) {
        let c = CGPoint(x: cam.cx, y: cam.cy)
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [.black.opacity(0), .black.opacity(strength)]),
            center: c, startRadius: size.width * 0.2, endRadius: size.height * 0.7))
    }
}

/// 그라디언트 한 점
private func st(_ location: Double, _ color: Color) -> Gradient.Stop {
    Gradient.Stop(color: color, location: CGFloat(location))
}

/// 늘 같은 무늬가 나오는 난수(바닥 점박이, 입자)
private struct LCG {
    var s: UInt64
    init(seed: UInt64) { s = seed }
    mutating func next() -> Double {
        s = (s &* 1103515245 &+ 12345) & 0x7fffffff
        return Double(s) / Double(0x7fffffff)
    }
}

/// 작은 승객과 고양이. 카메라를 마주 보는 납작한 그림(거리 z에서 f/z 배율)으로 그린다.
private enum Folk {
    enum Pose {
        case seated(side: Double)   // 긴 의자에 앉아 다리를 통로 쪽으로
        case bench                  // 승강장 의자에 앉음
        case standing
    }

    private static func oval(_ c: CGPoint, _ rx: Double, _ ry: Double) -> Path {
        Path(ellipseIn: CGRect(x: Double(c.x) - rx, y: Double(c.y) - ry, width: rx * 2, height: ry * 2))
    }

    /// x: 몸 가운데, base: 앉거나 선 바닥 높이
    static func person(_ pen: Pen, x: Double, base: Double, z: Double, pose: Pose, body: RGB, hair: RGB,
                       phase k: Double, time t: Double, bob amp: Double) {
        let cam = pen.cam
        let ctx = pen.ctx
        let u = cam.f / z
        let bob = sin(t * 2.1 + k * 1.9) * amp
        func pt(_ dx: Double, _ y: Double) -> CGPoint { cam.p(V3(x + dx, base + y + bob, z)) }
        var look = 0.0
        var bodyY = 0.3
        ctx.fill(oval(cam.p(V3(x, base + 0.01, z)), u * 0.2, u * 0.045), with: .color(Color(hex: "#3C283C").opacity(0.18)))
        let pants = body.shade(0.72).color()
        switch pose {
        case .seated(let s):
            look = -s
            for o in [-0.05, 0.07] {
                var leg = Path()
                leg.move(to: pt(-s * 0.02, 0.04))
                leg.addLine(to: cam.p(V3(x - s * 0.26, base + 0.01, z + o)))
                leg.addLine(to: cam.p(V3(x - s * 0.27, base - 0.26, z + o)))
                ctx.stroke(leg, with: .color(pants), style: StrokeStyle(lineWidth: CGFloat(u * 0.11), lineCap: .round, lineJoin: .round))
                ctx.fill(oval(cam.p(V3(x - s * 0.3, base - 0.33, z + o)), u * 0.085, u * 0.05), with: .color(.white))
            }
        case .standing:
            look = -1
            bodyY = 0.82
            for o in [-0.07, 0.07] {
                var leg = Path()
                leg.move(to: pt(o, 0.5))
                leg.addLine(to: cam.p(V3(x + o, base + 0.06, z)))
                ctx.stroke(leg, with: .color(pants), style: StrokeStyle(lineWidth: CGFloat(u * 0.11), lineCap: .round))
                ctx.fill(oval(cam.p(V3(x + o - 0.02, base + 0.04, z)), u * 0.09, u * 0.05), with: .color(.white))
            }
        case .bench:
            look = -1
        }
        // 몸
        let bc = pt(0, bodyY)
        ctx.fill(oval(bc, u * 0.19, u * 0.29), with: .color(body.color()))
        let shine = CGPoint(x: Double(bc.x) + look * u * 0.05, y: Double(bc.y) - u * 0.08)
        ctx.fill(oval(shine, u * 0.07, u * 0.12), with: .color(.white.opacity(0.22)))
        // 머리와 머리카락
        let hc = pt(look * 0.02, bodyY + 0.43)
        let hr = u * 0.165
        let hx = Double(hc.x), hy = Double(hc.y)
        ctx.fill(oval(hc, hr, hr), with: .color(Color(hex: "#FFE3CC")))
        var cap = Path()
        cap.move(to: CGPoint(x: hx - hr * 1.03, y: hy - hr * 0.06))
        cap.addCurve(to: CGPoint(x: hx + hr * 1.03, y: hy - hr * 0.06),
                     control1: CGPoint(x: hx - hr * 1.03, y: hy - hr * 1.42), control2: CGPoint(x: hx + hr * 1.03, y: hy - hr * 1.42))
        cap.addQuadCurve(to: CGPoint(x: hx - hr * 1.03, y: hy - hr * 0.06), control: CGPoint(x: hx, y: hy - hr * 0.35))
        ctx.fill(cap, with: .color(hair.color()))
        // 얼굴: 가끔 깜빡이는 눈 · 볼 · 웃는 입
        let fx = hx + look * hr * 0.22
        let blink = sin(t * 0.9 + k * 2.3) > 0.985 ? 0.15 : 1.0
        let ink = Color(hex: "#3B2E3A")
        for e in [-0.36, 0.36] {
            ctx.fill(oval(CGPoint(x: fx + e * hr, y: hy + hr * 0.12), hr * 0.09, hr * 0.12 * blink), with: .color(ink))
        }
        for e in [-0.62, 0.62] {
            ctx.fill(oval(CGPoint(x: fx + e * hr, y: hy + hr * 0.38), hr * 0.16, hr * 0.1), with: .color(Color(hex: "#FF8296").opacity(0.55)))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: fx - hr * 0.14, y: hy + hr * 0.37))
        smile.addQuadCurve(to: CGPoint(x: fx + hr * 0.14, y: hy + hr * 0.37), control: CGPoint(x: fx, y: hy + hr * 0.56))
        ctx.stroke(smile, with: .color(ink), style: StrokeStyle(lineWidth: CGFloat(max(0.7, hr * 0.07)), lineCap: .round))
    }

    /// 의자에 앉아 숨 쉬는 고양이(꼬리가 살랑거린다)
    static func cat(_ pen: Pen, x: Double, base: Double, z: Double, side s: Double, phase k: Double, time t: Double) {
        let cam = pen.cam
        let ctx = pen.ctx
        let u = cam.f / z
        let fur = Color(hex: "#FFF3E0")
        let ear = Color(hex: "#FFD9A8")
        ctx.fill(oval(cam.p(V3(x, base + 0.01, z)), u * 0.2, u * 0.04), with: .color(Color(hex: "#3C283C").opacity(0.18)))
        var tail = Path()
        tail.move(to: cam.p(V3(x + s * 0.17, base + 0.1, z)))
        tail.addQuadCurve(to: cam.p(V3(x + s * 0.24, base + 0.4, z)), control: cam.p(V3(x + s * 0.3, base + 0.24 + sin(t * 2 + k) * 0.03, z)))
        ctx.stroke(tail, with: .color(ear), style: StrokeStyle(lineWidth: CGFloat(u * 0.05), lineCap: .round))
        let breathe = 1 + sin(t * 1.6 + k) * 0.02
        ctx.fill(oval(cam.p(V3(x, base + 0.14, z)), u * 0.2, u * 0.14 * breathe), with: .color(fur))
        let hc = cam.p(V3(x - s * 0.12, base + 0.3, z))
        let hr = u * 0.11
        let hx = Double(hc.x), hy = Double(hc.y)
        for e in [-1.0, 1.0] {
            var tri = Path()
            tri.move(to: CGPoint(x: hx + e * hr * 0.95, y: hy - hr * 0.2))
            tri.addLine(to: CGPoint(x: hx + e * hr * 0.75, y: hy - hr * 1.35))
            tri.addLine(to: CGPoint(x: hx + e * hr * 0.15, y: hy - hr * 0.8))
            tri.closeSubpath()
            ctx.fill(tri, with: .color(ear))
        }
        ctx.fill(oval(hc, hr, hr), with: .color(fur))
        let ink = Color(hex: "#5A463F")
        for e in [-0.4, 0.4] {
            var eye = Path()
            eye.move(to: CGPoint(x: hx + e * hr - hr * 0.15, y: hy + hr * 0.02))
            eye.addQuadCurve(to: CGPoint(x: hx + e * hr + hr * 0.15, y: hy + hr * 0.02), control: CGPoint(x: hx + e * hr, y: hy - hr * 0.16))
            ctx.stroke(eye, with: .color(ink), style: StrokeStyle(lineWidth: CGFloat(max(0.7, hr * 0.1)), lineCap: .round))
        }
        ctx.fill(oval(CGPoint(x: hx, y: hy + hr * 0.32), hr * 0.09, hr * 0.09), with: .color(Color(hex: "#FF9FB0")))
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

/// 천장에 매달린 LED 안내판(검은 판 · 점으로 찍힌 글자 느낌)
private struct LEDPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#232A5C"))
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
                    ctx.stroke(grid, with: .color(Color(hex: "#151A40").opacity(0.3)), lineWidth: 0.5)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white, lineWidth: 2))
            .shadow(color: Color(hex: "#966E64").opacity(0.28), radius: 6, y: 3)
    }
}

// MARK: - 승강장

/// 승강장 치수와 그림
private enum PlatformArt {
    static let eye = 1.55
    static let z0 = 0.3
    static let zf = 70.0
    static let psd = -1.9      // 스크린도어 면
    static let wall = 2.4      // 반대쪽 벽
    static let top = 3.3
    static let glass = 2.35    // 유리 높이
    static let module = 2.6    // 스크린도어 한 칸 길이
    static let boardZ = 2.5
    static let fog = RGB(hex: "#FFF4E8")

    static func makePen(_ ctx: GraphicsContext, _ size: CGSize) -> Pen {
        Pen(ctx: ctx, cam: Cam(size: size, eye: eye), size: size, fog: fog, fogDiv: 45, fogMax: 0.55)
    }

    /// 매달린 전광판이 놓일 자리
    static func boardRect(_ size: CGSize) -> CGRect {
        let cam = Cam(size: size, eye: eye)
        let a = cam.p(V3(-0.95, 2.88, boardZ))
        let b = cam.p(V3(0.95, 2.44, boardZ))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    static func glassPath(_ pen: Pen) -> Path {
        pen.path(wx(psd, 0, glass, z0, zf))
    }

    /// 유리 너머: 선로, 건너편 벽과 광고판
    static func back(_ ctx: GraphicsContext, size: CGSize, tint: RGB) {
        var c = ctx
        let base = makePen(ctx, size)
        c.clip(to: glassPath(base))
        let pen = base.on(c)
        c.fill(pen.full, with: .color(Color(hex: "#2F3A8C")))
        let fw = -6.2
        pen.fill(wx(fw, -1.2, 4, z0, zf), RGB(hex: "#3B4AA8"), z: 6)
        let ads = [RGB(hex: "#FFD6E4"), RGB(hex: "#FFF0B8"), RGB(hex: "#CFF3E4")]
        var n = 0
        for z in stride(from: 1.5, to: zf, by: 7.0) {
            pen.fill(wx(fw + 0.02, 0.6, 2.2, z, z + 3.2), RGB(hex: "#FFFFFF"))
            pen.fill(wx(fw + 0.02, 0.7, 2.1, z + 0.1, z + 3.1), ads[n % 3])
            n += 1
        }
        pen.fill(wx(fw + 0.03, 2.5, 2.75, z0, zf), tint, z: 6)
        // 선로 바닥 · 레일
        pen.fill(fy(-1.15, psd - 0.2, fw, z0, zf), RGB(hex: "#262E70"), z: 6)
        for x in [-3.0, -4.45] {
            pen.fill(fy(-1.0, x, x + 0.08, z0, zf), RGB(hex: "#DCE6F8"), z: 4)
        }
        // 승강장 옆면
        pen.fill(wx(psd - 0.2, 0, -1.15, z0, zf), RGB(hex: "#8E9AC8"), z: 4)
    }

    /// 들어오는 열차(a: 0 = 아직 안 보임, 1 = 승강장에 섬)
    static func train(_ ctx: GraphicsContext, size: CGSize, tint: RGB, arriving a: Double) {
        guard a > 0.01 else { return }
        var c = ctx
        let base = makePen(ctx, size)
        c.clip(to: glassPath(base))
        let pen = base.on(c)
        let cam = pen.cam
        let e = 1 - pow(1 - a, 2.2)
        let front = z0 + (1 - e) * 95 - 6 * e
        let tx = -2.2, tb = -4.95, roof = 3.05, bottom = -0.55
        // 터널 안쪽에서 번지는 전조등 빛
        if front > 4 {
            let p = cam.p(V3(-3.6, 0.4, front))
            let radius = cam.f * 3.5 / front + 30
            let warm = Color(hex: "#FFF4D6")
            c.fill(pen.full, with: .radialGradient(
                Gradient(colors: [warm.opacity(0.95), warm.opacity(0)]),
                center: p, startRadius: 0, endRadius: CGFloat(radius)))
        }
        let zs = max(front, z0)
        let ze = front + 160
        guard ze > z0 else { return }
        // 옆면 차체와 노선색 띠
        pen.fill(wx(tx, bottom, roof, zs, ze), RGB(hex: "#F4F7FB"))
        pen.fill(wx(tx, 1.95, 2.12, zs, ze), tint)
        pen.fill(wx(tx, 0.1, 0.2, zs, ze), tint)
        // 칸마다 문과 불 켜진 창
        var z = front + 0.8
        let limit = min(ze, zf)
        while z < limit {
            if z + 4.9 >= z0 {
                let w0 = max(z + 1.6, z0)
                let w1 = z + 4.4
                if w1 > w0 {
                    pen.fill(wx(tx + 0.01, 0.95, 1.8, w0, w1), RGB(hex: "#FFF3C4"))
                }
                let d0 = max(z, z0)
                let d1 = z + 1.3
                if d1 > d0 {
                    pen.fill(wx(tx + 0.01, 0, 1.9, d0, d1), RGB(hex: "#DCE6F0"))
                    let dw0 = max(z + 0.15, z0)
                    if z + 1.15 > dw0 {
                        pen.fill(wx(tx + 0.02, 1.05, 1.7, dw0, z + 1.15), RGB(hex: "#FFF3C4"))
                    }
                }
            }
            z += 4.9
        }
        // 앞머리: 운전실 창 · 노선색 띠 · 전조등
        if front > z0 {
            pen.fill(fz(front, tx, tb, bottom, roof), RGB(hex: "#FFFFFF"))
            pen.fill(fz(front, tx - 0.25, tb + 0.25, 1.25, 2.4), RGB(hex: "#3B4AA8"))
            pen.fill(fz(front, tx - 0.1, tb + 0.1, 0.0, 0.22), tint)
            for x in [tx - 0.45, tb + 0.45] {
                let p = cam.p(V3(x, 0.55, front))
                let px = Double(p.x), py = Double(p.y)
                let r = max(1.5, cam.f * 0.12 / front)
                let big = r * 3.2
                let halo = CGRect(x: px - big, y: py - big, width: big * 2, height: big * 2)
                c.fill(Path(ellipseIn: halo), with: .radialGradient(
                    Gradient(colors: [Color(hex: "#FFFAE6").opacity(0.9), Color(hex: "#FFFAE6").opacity(0)]),
                    center: p, startRadius: 0, endRadius: CGFloat(big)))
                c.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
    }

    /// 열차를 기다리는 작은 사람들(살짝 까딱거린다)
    static func people(_ ctx: GraphicsContext, size: CGSize, time t: Double) {
        let pen = makePen(ctx, size)
        Folk.person(pen, x: 2.05, base: 0.46, z: 11.6, pose: .bench, body: RGB(hex: "#B9A6FF"), hair: RGB(hex: "#2E2A3A"), phase: 4, time: t, bob: 0.006)
        Folk.person(pen, x: -0.7, base: 0, z: 13, pose: .standing, body: RGB(hex: "#FFB86B"), hair: RGB(hex: "#6B4A3A"), phase: 0, time: t, bob: 0.006)
        Folk.person(pen, x: -0.95, base: 0, z: 8.2, pose: .standing, body: RGB(hex: "#9AD0FF"), hair: RGB(hex: "#2E2A3A"), phase: 1, time: t, bob: 0.006)
        Folk.person(pen, x: 0.9, base: 0, z: 6.4, pose: .standing, body: RGB(hex: "#FF9EC4"), hair: RGB(hex: "#4A3528"), phase: 2, time: t, bob: 0.006)
    }

    /// 승강장 본체: 천장 조명 · 벽 · 바닥 · 점자 블록 · 스크린도어
    static func front(_ ctx: GraphicsContext, size: CGSize, tint: RGB) {
        let pen = makePen(ctx, size)
        let cam = pen.cam
        let white = RGB(hex: "#FFFFFF")
        // 승강장 끝
        pen.fill(fz(zf, psd, wall, 0, top), RGB(hex: "#FBEBDD"))

        // 천장과 긴 조명
        pen.fill(fy(top, psd, wall, z0, zf), RGB(hex: "#FFFFFF"), z: 4)
        // 실제 승강장처럼 띄엄띄엄 놓인 형광등(두 줄)
        var bars: [(x: Double, a: Double, b: Double)] = []
        for x in [-1.05, 0.95] {
            for z in stride(from: z0 + 0.2, to: zf, by: 2.6) {
                bars.append((x, z, z + 1.3))
            }
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 12))
            let glow = pen.on(layer)
            for bar in bars {
                glow.fill(fy(top - 0.02, bar.x - 0.08, bar.x + 0.3, bar.a, bar.b), color: .white.opacity(0.8))
            }
        }
        let housing = RGB(hex: "#FFE9C7")
        for bar in bars {
            pen.fill(fy(top - 0.015, bar.x - 0.04, bar.x + 0.26, bar.a - 0.04, bar.b + 0.04), housing, z: bar.a)
            pen.fill(fy(top - 0.02, bar.x, bar.x + 0.22, bar.a, bar.b), color: .white)
        }

        // 벽: 판 이음 · 노선색 띠 · 역명판 · 의자
        pen.fill(wx(wall, 0, top, z0, zf), RGB(hex: "#FFF8EC"), z: 3)
        // 바닥 쪽과 천장 쪽으로 은은한 그늘
        let low = Color(hex: "#BE9678")
        pen.fill(wx(wall, 0, 1.2, z0, zf), from: V3(wall, 1.2, 2), to: V3(wall, 0, 2), [st(0, low.opacity(0)), st(1, low.opacity(0.10))])
        let high = Color(hex: "#BE9678")
        pen.fill(wx(wall, 2.5, top, z0, zf), from: V3(wall, top, 2), to: V3(wall, 2.5, 2), [st(0, high.opacity(0.10)), st(1, high.opacity(0))])
        pen.fill(wx(wall - 0.005, 2.3, 2.5, z0, zf), tint, z: 3)
        for z in stride(from: 4.0, to: zf, by: 9.0) {
            // 역명판: 벽에서 살짝 뜬 둥근 판과 그 그림자
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 4))
                pen.on(layer).fill(wx(wall - 0.01, 1.38, 2.0, z + 0.03, z + 2.63), color: Color(hex: "#966E64").opacity(0.18))
            }
            let board = pen.rounded(wx(wall - 0.01, 1.45, 2.05, z, z + 2.6), 0.04)
            ctx.fill(board, with: .color(pen.tone(RGB(hex: "#FFFFFF"), z)))
            var clipped = ctx
            clipped.clip(to: board)
            pen.on(clipped).fill(wx(wall - 0.012, 1.45, 2.05, z, z + 0.5), tint)
            pen.fill(wx(wall - 0.012, 1.68, 1.84, z + 0.8, z + 2.2), RGB(hex: "#5B6690"))
        }
        for z in stride(from: 2.2, to: zf, by: 9.0) {
            let z1 = z + 2.2
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 6))
                pen.on(layer).fill(fy(0, wall, wall - 0.6, z - 0.1, z1 + 0.1), color: Color(hex: "#966E64").opacity(0.18))
            }
            pen.fill(path: pen.rounded(wx(wall - 0.05, 0.9, 0.47, z, z1), 0.05), from: V3(wall - 0.05, 0.9, z), to: V3(wall - 0.05, 0.47, z),
                     [st(0, pen.tone(tint.mix(white, 0.45), z)), st(1, pen.tone(tint.mix(white, 0.2), z))])
            pen.fill(path: pen.rounded(fy(0.45, wall, wall - 0.45, z, z1), 0.04), from: V3(wall, 0.45, z), to: V3(wall - 0.45, 0.45, z),
                     [st(0, pen.tone(tint.mix(white, 0.25), z)), st(1, pen.tone(tint.mix(white, 0.55), z))])
            pen.fill(wx(wall - 0.45, 0.45, 0.38, z, z1), tint.mix(white, 0.1))
            for leg in [z + 0.2, z1 - 0.2] {
                pen.fill(fz(leg, wall - 0.35, wall - 0.3, 0, 0.38), RGB(hex: "#C9D3E0"))
            }
        }

        // 바닥: 조명 비침
        pen.fill(fy(0, psd, wall, z0, zf), RGB(hex: "#F3EADF"), z: 3)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 10))
            let glow = pen.on(layer)
            for x in [-1.1, 0.9] {
                glow.fill(fy(0, x, x + 0.4, z0 + 0.3, zf), from: V3(0, 0, zf), to: V3(0, 0, 0.8),
                          [st(0, .white.opacity(0.6)), st(0.7, .white.opacity(0.3)), st(1, .white.opacity(0.08))])
            }
            // 벽의 노선색이 바닥에 살짝 비치고, 벽과 만나는 곳은 어둡다
            glow.fill(fy(0, wall - 0.5, wall - 0.05, z0 + 0.3, zf), color: tint.color(0.10))
            glow.fill(fy(0, wall - 0.25, wall, z0, zf), color: Color(hex: "#966E64").opacity(0.12))
        }
        // 노란 점자 블록
        pen.fill(fy(0.002, psd + 0.35, psd + 0.65, z0, zf), RGB(hex: "#FFD34D"), z: 3)
        let dot = RGB(hex: "#F2B705")
        for z in stride(from: z0 + 0.1, to: 12.0, by: 0.2) {
            let r = max(0.5, cam.f * 0.028 / z)
            let color = pen.tone(dot, z)
            for x in stride(from: psd + 0.42, to: psd + 0.62, by: 0.1) {
                let p = cam.p(V3(x, 0.003, z))
                let dotRect = CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
            }
        }

        // 스크린도어: 유리 · 틀 · 문 띠 · 바닥 승차 위치
        let frame = RGB(hex: "#8E9AB8")
        for z in stride(from: z0 - 1, to: zf, by: module) {
            let d0 = z + 0.55
            let d1 = z + 2.05
            if d1 > z0 {
                pen.fill(wx(psd, 0.02, glass, max(d0, z0), d1), color: Color(hex: "#78AAFF").opacity(0.10))
            }
            if d1 > z0 + 0.2 {
                // 유리에 비스듬히 맺힌 빛
                let s0 = max(z + 0.6, z0)
                pen.fill(wx(psd, 0.12, glass, s0, d1), from: V3(psd, glass, s0), to: V3(psd, 0.12, d1),
                         [st(0, .white.opacity(0.16)), st(0.35, .white.opacity(0.03)), st(0.7, .white.opacity(0)), st(1, .white.opacity(0.10))])
            }
            for edge in [z + 0.5, z + 0.6, d1, d1 + 0.05] where edge > z0 + 0.1 {
                pen.line(V3(psd, 0, edge), V3(psd, glass, edge), pen.tone(frame, edge), max(1, cam.f * 0.078 / edge))
            }
            let mid = (d0 + d1) / 2
            if mid > z0 + 0.1 {
                pen.line(V3(psd, 0, mid), V3(psd, glass, mid), pen.tone(RGB(hex: "#A9B4CC"), mid), max(1, cam.f * 0.042 / mid))
                let s0 = max(d0 + 0.1, z0 + 0.05)
                if d1 - 0.1 > s0 {
                    pen.fill(wx(psd + 0.005, 1.25, 1.33, s0, d1 - 0.1), tint)
                }
                let f0 = max(d0 + 0.2, z0)
                let f1 = d1 - 0.2
                if f1 > f0 {
                    pen.fill(fy(0.003, psd + 0.75, psd + 1.15, f0, f1), color: pen.tone(tint, f0, 0.85))
                }
            }
        }
        // 유리 위 머리판과 아래 문턱
        // 유리 위 머리판: 흰 판에 노선색 가는 줄, 문마다 작은 안내판
        pen.fill(wx(psd, glass, top, z0, zf), RGB(hex: "#FFFFFF"), z: 3)
        pen.fill(wx(psd + 0.01, glass, glass + 0.07, z0, zf), RGB(hex: "#8E9AB8"), z: 3)
        pen.fill(wx(psd + 0.01, glass + 0.62, glass + 0.68, z0, zf), tint, z: 3)
        for z in stride(from: z0 - 1 + 0.55, to: zf, by: module) where z + 1.5 >= z0 {
            pen.fill(wx(psd + 0.01, glass + 0.2, glass + 0.45, max(z + 0.3, z0), z + 1.2), RGB(hex: "#6C7FD8"))
        }
        pen.fill(wx(psd, 0, 0.12, z0, zf), RGB(hex: "#C9D3E0"), z: 3)

        var lights: [[V3]] = []
        for x in [-1.05, 0.95] {
            lights.append(fy(top - 0.02, x - 0.15, x + 0.45, z0, zf))
        }
        pen.finish(lights: lights, haze: 0.25)
        // 전광판 매다는 봉
        for x in [-0.6, 0.6] {
            pen.line(V3(x, top, boardZ), V3(x, 2.88, boardZ), Color(hex: "#C9D3E0"), 2)
        }
    }
}

/// 그림 한 겹(값이 같으면 다시 그리지 않는다)
private struct PlatformLayer: View, Equatable {
    enum Kind { case back, front }
    let kind: Kind
    let hex: String
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            let tint = RGB(hex: hex)
            switch kind {
            case .back: PlatformArt.back(ctx, size: size, tint: tint)
            case .front: PlatformArt.front(ctx, size: size, tint: tint)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 승강장: 승강장에 서서 앞을 바라본 모습.
/// 실제 승강장 사진을 보고 그렸다: 띄엄띄엄 놓인 형광등 · 벽과 노선색 띠 · 역명판 · 의자 · 점자 블록 ·
/// 어두운 유리 스크린도어와 흰 머리판, 유리 너머 선로.
/// arriving(0~1)이 1에 가까울수록 열차가 터널에서 들어와 유리 너머에 선다.
struct PlatformFullScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    var arriving: Double = 0
    var destination: String = ""
    var boardTime: String = ""
    @State private var smooth = Smoother()

    var body: some View {
        let target = min(max(arriving, 0), 1)
        GeometryReader { geo in
            let size = geo.size
            let board = PlatformArt.boardRect(size)
            ZStack(alignment: .topLeading) {
                PlatformLayer(kind: .back, hex: line.color, size: size).equatable()
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let a = smooth.step(to: target, at: t, rate: 0.9)
                    Canvas { ctx, size in
                        PlatformArt.train(ctx, size: size, tint: RGB(hex: line.color), arriving: a)
                    }
                }
                PlatformLayer(kind: .front, hex: line.color, size: size).equatable()
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: false)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                    Canvas { ctx, size in
                        PlatformArt.people(ctx, size: size, time: t)
                    }
                }
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let blink = Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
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
                    .frame(width: board.width, height: board.height)
                    .offset(x: board.minX, y: board.minY)
                }
            }
        }
        .background(Color(hex: "#FFF4E8"))
        .accessibilityHidden(true)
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

// MARK: - 열차 안

/// 객실 치수와 그림
private enum TrainArt {
    static let eye = 1.35
    static let fov = 0.52
    static let z0 = 0.3
    static let zEnd = 15.6
    static let hw = 1.5        // 객실 반폭
    static let boardZ = 1.5
    static let fog = RGB(hex: "#FFF4E8")

    /// 코레일이 운영하는 노선(객실 생김새가 다르다)
    static func isKorail(_ lineID: String) -> Bool {
        ["1", "gyeongui", "gyeongchun", "suin", "gyeonggang", "seohae"].contains(lineID)
    }

    enum Kind { case seat, door, prio }
    struct Seg {
        let kind: Kind
        let a: Double
        let b: Double
    }
    struct Win {
        let door: Bool
        let z0: Double
        let z1: Double
        let y0: Double
        let y1: Double
    }

    /// 앞으로 가며 의자 구간과 출입문이 번갈아 놓인다. 맨 끝은 교통약자석.
    static let segs: [Seg] = [
        Seg(kind: .seat, a: z0, b: 2.55), Seg(kind: .door, a: 2.55, b: 3.85),
        Seg(kind: .seat, a: 3.85, b: 7.45), Seg(kind: .door, a: 7.45, b: 8.75),
        Seg(kind: .seat, a: 8.75, b: 12.35), Seg(kind: .door, a: 12.35, b: 13.65),
        Seg(kind: .prio, a: 13.65, b: zEnd),
    ]

    /// 의자 구간마다 큰 창 하나, 출입문마다 좁은 창 둘
    static let windows: [Win] = {
        var out: [Win] = []
        for seg in segs {
            switch seg.kind {
            case .door:
                let mid = (seg.a + seg.b) / 2
                out.append(Win(door: true, z0: seg.a + 0.2, z1: mid - 0.1, y0: 0.98, y1: 1.7))
                out.append(Win(door: true, z0: mid + 0.1, z1: seg.b - 0.2, y0: 0.98, y1: 1.7))
            case .seat:
                let start = max(seg.a + 0.78, z0)
                let end = seg.b - 0.78
                if end - start > 0.3 {
                    out.append(Win(door: false, z0: start, z1: end, y0: 0.94, y1: 1.68))
                }
            case .prio:
                out.append(Win(door: false, z0: seg.a + 0.45, z1: seg.b - 0.35, y0: 0.94, y1: 1.68))
            }
        }
        return out
    }()

    static func makePen(_ ctx: GraphicsContext, _ size: CGSize) -> Pen {
        Pen(ctx: ctx, cam: Cam(size: size, eye: eye, fov: fov), size: size, fog: fog, fogDiv: 46, fogMax: 0.26)
    }

    /// 매달린 LED 안내판이 놓일 자리
    static func boardRect(_ size: CGSize) -> CGRect {
        let cam = Cam(size: size, eye: eye, fov: fov)
        let a = cam.p(V3(-0.68, 2.14, boardZ))
        let b = cam.p(V3(0.68, 1.8, boardZ))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    /// 한쪽 벽의 창 모양을 모두 더한 길
    static func windowPath(_ pen: Pen, s: Double, into path: inout Path) {
        for win in windows {
            pen.addRounded(winQuad(s, win), radius(win), into: &path)
        }
    }

    private static func wrap(_ v: Double, _ span: Double) -> Double {
        let m = v.truncatingRemainder(dividingBy: span)
        return m < 0 ? m + span : m
    }

    // MARK: 창밖

    static func outside(_ ctx: GraphicsContext, size: CGSize, tint: RGB, pos: Double, speed: Double,
                        platform: Double, above: Bool, hour: Int, time: Double) {
        let base = makePen(ctx, size)
        let travel = pos * 16
        for s in [-1.0, 1.0] {
            var c = ctx
            var clip = Path()
            windowPath(base, s: s, into: &clip)
            c.clip(to: clip)
            let pen = base.on(c)
            if above {
                sky(pen, s: s, travel: travel, hour: hour)
            } else {
                tunnel(pen, s: s, travel: travel, speed: speed, time: time)
            }
            // 정차 때 왼쪽 창밖은 승강장
            if s < 0 && platform > 0.01 {
                var layerCtx = c
                layerCtx.opacity = platform
                layerCtx.drawLayer { layer in
                    station(pen.on(layer), s: s, travel: travel, tint: tint)
                }
            }
        }
    }

    /// 터널 창밖: 남색 밤 같은 벽에 멀리 반짝이는 작은 불빛, 둥근 등이 빛무리를 달고 지나간다(빠를수록 옆으로 길어진다)
    private static func tunnel(_ pen: Pen, s: Double, travel: Double, speed: Double, time t: Double) {
        let cam = pen.cam
        pen.ctx.fill(pen.full, with: .linearGradient(
            Gradient(colors: [Color(hex: "#27307A"), Color(hex: "#3B4AA8"), Color(hex: "#232B6B")]),
            startPoint: CGPoint(x: 0, y: cam.cy - 120), endPoint: CGPoint(x: 0, y: cam.cy + 120)))
        for k in 0..<26 {
            let z = wrap(Double(k) * 2.3 - travel * 0.35, 60) + 1.2
            let y = 0.7 + Double((k * 37) % 100) / 100 * 1.5
            let p = cam.p(V3(s * 4.2, y, z))
            let twinkle = 0.55 + 0.45 * sin(t * 2.2 + Double(k) * 1.7)
            let r = max(0.6, cam.f * 0.035 / z)
            let dot = CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2)
            pen.ctx.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.75 * twinkle)))
        }
        let gap = 7.0
        let span = gap * 8
        let lamp = Color(hex: "#FFECAA")
        for k in 0..<8 {
            let z = wrap(Double(k) * gap - travel, span) + z0
            let p = cam.p(V3(s * 2.35, 1.5, z))
            let px = Double(p.x), py = Double(p.y)
            let r = max(2, cam.f * 0.09 / z)
            let wide = r * 4 * (1 + speed * 1.5)
            let halo = CGRect(x: px - wide, y: py - r * 4, width: wide * 2, height: r * 8)
            pen.ctx.fill(Path(ellipseIn: halo), with: .radialGradient(
                Gradient(colors: [lamp.opacity(0.55), lamp.opacity(0)]), center: p, startRadius: 0, endRadius: CGFloat(r * 4)))
            let coreWide = r * (1 + speed * 1.2)
            let core = CGRect(x: px - coreWide, y: py - r, width: coreWide * 2, height: r * 2)
            pen.ctx.fill(Path(ellipseIn: core), with: .color(Color(hex: "#FFF3C4")))
        }
    }

    /// 정차 때 창밖: 스크린도어 틀 너머 밝은 승강장 벽, 노선색 띠, 역명판
    private static func station(_ pen: Pen, s: Double, travel: Double, tint: RGB) {
        let cam = pen.cam
        pen.ctx.fill(pen.full, with: .color(Color(hex: "#ECE7DB")))
        for y in stride(from: 0.4, to: 3.0, by: 0.3) {
            pen.line(V3(s * 5, y, z0), V3(s * 5, y, 60), .black.opacity(0.06), 1)
        }
        pen.fill(wx(s * 5, 1.55, 1.7, z0, 60), color: tint.color())
        let signShift = wrap(travel, 7)
        for z in stride(from: 3.0 - signShift, to: 40.0, by: 7.0) where z > z0 {
            pen.fill(wx(s * 5, 1.9, 2.3, z, z + 1.6), color: .white)
            pen.fill(wx(s * 5, 1.9, 2.3, z, z + 0.35), color: tint.color())
        }
        pen.fill(fy(0.05, s * 1.75, s * 5, z0, 60), color: Color(hex: "#CFCBC2"))
        let frameShift = wrap(travel, 1.25)
        for z in stride(from: z0 + 1.65 - frameShift, to: 40.0, by: 1.25) where z > z0 + 0.1 {
            pen.line(V3(s * 1.8, 0, z), V3(s * 1.8, 2.4, z), Color(hex: "#5E646B"), max(1, cam.f * 0.05 / z))
        }
    }

    /// 지상 구간 창밖: 시간대에 맞는 하늘, 지나가는 건물과 전주
    private static func sky(_ pen: Pen, s: Double, travel: Double, hour: Int) {
        let cam = pen.cam
        let day = hour >= 7 && hour < 19
        let colors: [Color]
        if hour >= 7 && hour < 17 {
            colors = [Color(hex: "#6FB6EE"), Color(hex: "#BFE0F7"), Color(hex: "#E6F2FA")]
        } else if hour >= 17 && hour < 19 {
            colors = [Color(hex: "#4B3F7A"), Color(hex: "#E7825A"), Color(hex: "#FFC36E")]
        } else {
            colors = [Color(hex: "#070B1F"), Color(hex: "#16214A"), Color(hex: "#26305A")]
        }
        pen.ctx.fill(pen.full, with: .linearGradient(
            Gradient(colors: colors), startPoint: CGPoint(x: 0, y: cam.cy - 260), endPoint: CGPoint(x: 0, y: cam.cy)))
        let horizon = cam.cy + cam.f * eye / 60
        let ground = CGRect(x: 0, y: horizon, width: Double(pen.size.width), height: Double(pen.size.height))
        pen.ctx.fill(Path(ground), with: .color(Color(hex: day ? "#7C8574" : "#151A24")))
        // 건물(세상은 그대로, 열차가 지나간다 → 가까울수록 빨리 지나감)
        let span = 160.0
        let dayA = RGB(hex: "#9AA8B6"), dayB = RGB(hex: "#C9D2DB"), nightC = RGB(hex: "#1A2038")
        let lit = Color(hex: "#FFD68C").opacity(0.85)
        for k in 0..<14 {
            let seed = (k * 37 + 11) % 97
            let x = s * Double(10 + seed % 7)
            let bw = Double(6 + (seed % 5) * 2)
            let bh = Double(8 + seed % 23)
            let z = wrap(Double(k) * span / 14 - travel, span) + 2
            let c = day ? dayA.mix(dayB, Double(seed % 10) / 10) : nightC
            pen.fill(wx(x, -1, bh, z, z + bw), color: c.color())
            if !day {
                var row = 0
                for r in stride(from: 0.0, to: bh, by: 2.2) {
                    var colIndex = 0
                    for q in stride(from: 0.6, to: bw, by: 1.6) {
                        if (k * 7 + row * 3 + colIndex * 5) % 3 == 0 {
                            pen.fill(wx(x, r, r + 0.9, z + q, z + q + 0.6), color: lit)
                        }
                        colIndex += 1
                    }
                    row += 1
                }
            }
        }
        // 선로 옆 전주와 전차선
        let poleGap = 25.0
        let poleColor = Color(hex: day ? "#4A4F57" : "#0A0C12")
        for k in 0..<6 {
            let z = wrap(Double(k) * poleGap - travel, poleGap * 6) + z0
            pen.line(V3(s * 2.6, 0, z), V3(s * 2.6, 6, z), poleColor, max(1.5, cam.f * 0.18 / z))
        }
        for y in [5.2, 5.6] {
            pen.line(V3(s * 2.2, y, z0 + 0.5), V3(s * 2.2, y, 80), .black.opacity(day ? 0.45 : 0.6), 1)
        }
    }

    // MARK: 객실(움직이지 않는 부분)
    // 실제 전동차 사진을 보고 그렸다. 서울교통공사형: 청록 의자 · 스테인리스 의자 끝판 · 가운데 노선색 바닥 · 긴 형광등.
    // 코레일형(수인분당선 등): 파란 의자 · 흰 의자 끝판 · 청회색 바닥 길 · 네모 조명 · 밤색 손잡이.

    static let wallC = RGB(hex: "#FFFAF2")
    static let frameC = RGB(hex: "#D5DDE8")
    static let pink = RGB(hex: "#FF8FB8")
    static let prio = RGB(hex: "#FFC94A")

    static func seatColor(_ korail: Bool) -> RGB {
        RGB(hex: korail ? "#5B7BFF" : "#2FC4B6")
    }

    static func winQuad(_ s: Double, _ win: Win) -> [V3] {
        wx(s * hw, win.y0, win.y1, win.z0, win.z1)
    }

    static func radius(_ win: Win) -> Double {
        win.door ? 0.1 : 0.17
    }

    static func interior(_ ctx: GraphicsContext, size: CGSize, tint: RGB, korail: Bool) {
        let pen = makePen(ctx, size)
        drawCeiling(pen, tint: tint, korail: korail)
        drawFloor(pen, tint: tint, korail: korail)
        endWall(pen)
        for s in [-1.0, 1.0] {
            sideWall(pen, s: s)
            doors(pen, s: s, tint: tint)
            windowGlass(pen, s: s)
            posters(pen, s: s)
            rack(pen, s: s, korail: korail)
        }
        for s in [-1.0, 1.0] {
            furniture(pen, s: s, korail: korail)
        }
        var lights: [[V3]] = []
        for s in [-1.0, 1.0] {
            lights.append(fy(2.21, s * 0.5, s * 0.86, z0, zEnd))
        }
        pen.finish(lights: lights, haze: 0.3)
        // 천장 모니터 매다는 대
        for x in [-0.4, 0.4] {
            pen.line(V3(x, 2.22, boardZ), V3(x, 2.13, boardZ), Color(hex: "#E3EAF2"), 5)
        }
    }

    /// 천장: 흰 굽은 면 · 가운데 길게 이어진 에어컨 그릴 · 양쪽 조명(서울: 긴 형광등, 코레일: 네모 조명)
    private static func drawCeiling(_ pen: Pen, tint: RGB, korail: Bool) {
        for s in [-1.0, 1.0] {
            let cove = [V3(s * 0.78, 2.22, z0), V3(s * 0.78, 2.22, zEnd), V3(s * hw, 1.96, zEnd), V3(s * hw, 1.96, z0)]
            pen.fill(cove, from: V3(s * 0.78, 2.22, 1.2), to: V3(s * hw, 1.96, 1.2),
                     [st(0, Color(hex: "#FFFFFF")), st(0.5, Color(hex: "#FFFBF4")), st(1, Color(hex: "#FBEFE0"))])
        }
        pen.fill(fy(2.22, -0.78, 0.78, z0, zEnd), RGB(hex: "#FFFFFF"), z: 3)
        pen.fill(fy(2.2, -0.3, 0.3, z0, zEnd), RGB(hex: "#F3F6FA"), z: 3)
        if !korail {
            // 천장을 따라 달리는 노선색 줄
            let trim = tint.mix(RGB(hex: "#FFFFFF"), 0.3)
            for s in [-1.0, 1.0] {
                pen.fill(fy(2.215, s * 0.43, s * 0.47, z0, zEnd), trim, z: 3)
            }
        }
        // 에어컨: 가는 살 대신 통통한 둥근 틈
        var slots = Path()
        var inner = Path()
        for z in stride(from: 1.4, to: zEnd - 0.9, by: 1.25) {
            pen.addRounded(fy(2.195, -0.13, 0.13, z, z + 0.85), 0.08, cap: 0.45, into: &slots)
            pen.addRounded(fy(2.194, -0.07, 0.07, z + 0.14, z + 0.71), 0.04, cap: 0.45, into: &inner)
        }
        pen.ctx.fill(slots, with: .color(Color(hex: "#C9D6E6")))
        pen.ctx.fill(inner, with: .color(Color(hex: "#AFC0D6")))
        // 조명
        var strips: [(s: Double, a: Double, b: Double, x0: Double, x1: Double)] = []
        for s in [-1.0, 1.0] {
            if korail {
                for z in stride(from: z0 + 0.2, to: zEnd - 0.4, by: 1.75) {
                    strips.append((s, z, min(z + 1.2, zEnd - 0.2), 0.5, 0.95))
                }
            } else {
                for z in stride(from: z0, to: zEnd - 0.2, by: 1.3) {
                    strips.append((s, z, min(z + 1.24, zEnd - 0.2), 0.62, 0.78))
                }
            }
        }
        let housing = RGB(hex: "#FFE9C7")
        for strip in strips {
            let quad = fy(2.212, strip.s * (strip.x0 - 0.03), strip.s * (strip.x1 + 0.03), strip.a - 0.02, strip.b + 0.02)
            pen.ctx.fill(pen.rounded(quad, 0.04), with: .color(pen.tone(housing, strip.a)))
        }
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 12))
            let glow = pen.on(layer)
            for strip in strips {
                glow.fill(fy(2.21, strip.s * (strip.x0 - 0.05), strip.s * (strip.x1 + 0.05), strip.a, strip.b), color: Color(hex: "#FFF4D6").opacity(0.95))
            }
        }
        var bright = Path()
        for strip in strips {
            pen.addRounded(fy(2.21, strip.s * strip.x0, strip.s * strip.x1, strip.a, strip.b), 0.04, into: &bright)
        }
        pen.ctx.fill(bright, with: .color(.white))
    }

    /// 바닥: 윤이 나는 밝은 회색 + 가운데 길(서울: 노선색, 코레일: 청회색) + 조명 비침
    private static func drawFloor(_ pen: Pen, tint: RGB, korail: Bool) {
        let lane = korail ? RGB(hex: "#A9B8F0") : tint.mix(RGB(hex: "#FFFFFF"), 0.38)
        pen.fill(fy(0, -hw, hw, z0, zEnd), from: V3(0, 0, zEnd), to: V3(0, 0, 0.9),
                 [st(0, RGB(hex: "#F4EADD").mix(fog, 0.5).color()), st(0.5, Color(hex: "#F1E6D8")), st(1, Color(hex: "#E8DCCD"))])
        pen.fill(fy(0.001, -0.5, 0.5, z0, zEnd - 0.15), from: V3(0, 0, zEnd), to: V3(0, 0, 0.9),
                 [st(0, lane.mix(fog, 0.45).color()), st(0.45, lane.color()), st(1, lane.shade(0.96).color())])
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 7))
            let glow = pen.on(layer)
            for s in [-1.0, 1.0] {
                glow.fill(fy(0, s * 0.58, s * 0.8, z0 + 0.3, zEnd), from: V3(0, 0, zEnd), to: V3(0, 0, 0.8),
                          [st(0, .white.opacity(0.75)), st(0.6, .white.opacity(0.4)), st(1, .white.opacity(0.12))])
            }
            // 가운데 길에 길게 비친 조명
            for x in [-0.2, 0.22] {
                glow.fill(fy(0, x - 0.07, x + 0.07, z0 + 0.5, zEnd), from: V3(0, 0, zEnd), to: V3(0, 0, 0.8),
                          [st(0, .white.opacity(0.55)), st(0.7, .white.opacity(0.3)), st(1, .white.opacity(0.05))])
            }
        }
    }

    /// 객실 끝: 흰 벽 · 옆 칸으로 가는 문 · 소화기 · 작은 표지 · 위쪽 작은 모니터
    private static func endWall(_ pen: Pen) {
        pen.fill([V3(-hw, 0, zEnd), V3(hw, 0, zEnd), V3(hw, 1.96, zEnd), V3(0.78, 2.22, zEnd), V3(-0.78, 2.22, zEnd), V3(-hw, 1.96, zEnd)],
                 RGB(hex: "#FFF8EE"))
        pen.ctx.fill(pen.rounded(fz(zEnd, 0.5, 1.3, 0, 1.95), 0.03), with: .color(pen.tone(RGB(hex: "#DCE6F0"), zEnd)))
        pen.ctx.fill(pen.rounded(fz(zEnd, 0.72, 1.08, 1.0, 1.6), 0.05), with: .color(Color(hex: "#8FB4E8")))
        pen.ctx.stroke(pen.rounded(fz(zEnd, -0.55, 0.1, 0.25, 0.75), 0.02), with: .color(pen.tone(RGB(hex: "#C9CDD1"), zEnd)), lineWidth: 1)
        let red = RGB(hex: "#FF6B6B")
        pen.fill(fz(zEnd, 0.2, 0.36, 0.22, 0.62), red)
        pen.fill(fz(zEnd, -0.2, -0.08, 1.2, 1.34), red)
        pen.fill(fz(zEnd, 0.22, 0.34, 0.72, 0.84), red)
        pen.ctx.fill(pen.rounded(fz(zEnd, -0.42, 0.42, 1.98, 2.17), 0.02), with: .color(pen.tone(RGB(hex: "#F4F5F5"), zEnd)))
        pen.fill(fz(zEnd, -0.38, -0.02, 2.0, 2.15), color: Color(hex: "#3B4AA8"))
        pen.fill(fz(zEnd, 0.02, 0.38, 2.0, 2.15), color: Color(hex: "#3B4AA8"))
    }

    /// 옆벽: 창과 문 유리는 뚫어 두어 뒤의 창밖 그림이 비친다
    private static func sideWall(_ pen: Pen, s: Double) {
        let x = s * hw
        var wall = pen.path(wx(x, 0, 1.96, z0, zEnd))
        windowPath(pen, s: s, into: &wall)
        pen.ctx.fill(wall, with: .linearGradient(
            Gradient(colors: [wallC.color(), wallC.mix(fog, 0.5).color()]),
            startPoint: pen.cam.p(V3(x, 1, z0)), endPoint: pen.cam.p(V3(x, 1, zEnd))), style: FillStyle(eoFill: true))
        let shadow = Color(hex: "#BE9678")
        pen.fill(wx(x, 0, 0.94, z0, zEnd), from: V3(x, 0.94, 1.4), to: V3(x, 0, 1.4),
                 [st(0, shadow.opacity(0)), st(1, shadow.opacity(0.12))])
    }

    /// 출입문: 문틀 · 스테인리스 문짝 두 장 · 검은 유리 고무 · 문턱 · 문 위 노선도
    private static func doors(_ pen: Pen, s: Double, tint: RGB) {
        let x = s * hw
        let cam = pen.cam
        for seg in segs where seg.kind == .door {
            let a = seg.a, b = seg.b
            let mid = (a + b) / 2
            let glass = windows.filter { $0.door && $0.z0 > a && $0.z1 < b }
            var frame = pen.path(wx(x, 0, 1.94, a, b))
            for win in glass { pen.addRounded(winQuad(s, win), radius(win), into: &frame) }
            pen.ctx.fill(frame, with: .color(pen.tone(frameC, a)), style: FillStyle(eoFill: true))

            var leaves = Path()
            leaves.addPath(pen.path(wx(x, 0.02, 1.9, a + 0.05, mid - 0.006)))
            leaves.addPath(pen.path(wx(x, 0.02, 1.9, mid + 0.006, b - 0.05)))
            for win in glass { pen.addRounded(winQuad(s, win), radius(win), into: &leaves) }
            pen.ctx.fill(leaves, with: .linearGradient(
                Gradient(stops: [
                    st(0, pen.tone(RGB(hex: "#CBD8E6"), a)), st(0.3, pen.tone(RGB(hex: "#E3ECF5"), a)),
                    st(0.6, pen.tone(RGB(hex: "#F6FAFD"), a)), st(1, pen.tone(RGB(hex: "#DCE6F0"), a)),
                ]),
                startPoint: cam.p(V3(x, 0.1, a)), endPoint: cam.p(V3(x, 1.85, a))), style: FillStyle(eoFill: true))
            pen.fill(wx(x, 0.02, 0.95, a + 0.05, b - 0.05), from: V3(x, 0.5, a), to: V3(x, 0.5, b),
                     [st(0, .white.opacity(0)), st(0.5, .white.opacity(0.25)), st(1, .white.opacity(0))])
            let rubber = pen.tone(RGB(hex: "#5B6690"), a)
            for win in glass {
                pen.ctx.stroke(pen.rounded(winQuad(s, win), radius(win)), with: .color(rubber),
                               lineWidth: CGFloat(max(1, cam.f * 0.028 / a)))
            }
            pen.line(V3(x, 0.02, mid), V3(x, 1.9, mid), pen.tone(RGB(hex: "#8E9AB8"), a), max(0.8, cam.f * 0.012 / a))
            // 문턱 판과 노란 띠
            pen.fill(fy(0.003, x, s * (hw - 0.14), a + 0.04, b - 0.04), RGB(hex: "#D9E1EA"))
            pen.fill(fy(0.004, s * (hw - 0.14), s * (hw - 0.19), a + 0.04, b - 0.04), RGB(hex: "#FFD34D"))
            // 문 위 노선도(흰 판에 노선색 줄과 역 동그라미)
            pen.ctx.fill(pen.rounded(wx(x, 1.72, 1.93, a + 0.08, b - 0.08), 0.02), with: .color(pen.tone(RGB(hex: "#FFFFFF"), a)))
            pen.fill(wx(x, 1.81, 1.83, a + 0.2, b - 0.2), tint)
            let lineColor = pen.tone(tint, a)
            for z in stride(from: a + 0.3, to: b - 0.25, by: 0.24) {
                let p = cam.p(V3(x, 1.82, z))
                let r = max(1, cam.f * 0.03 / z)
                let dot = Path(ellipseIn: CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2))
                pen.ctx.fill(dot, with: .color(.white))
                pen.ctx.stroke(dot, with: .color(lineColor), lineWidth: CGFloat(max(0.6, cam.f * 0.01 / a)))
            }
        }
    }

    /// 창: 유리에 비친 실내 빛과 두꺼운 검은 고무 테
    private static func windowGlass(_ pen: Pen, s: Double) {
        let x = s * hw
        let cam = pen.cam
        for win in windows where !win.door {
            let shape = pen.rounded(winQuad(s, win), radius(win))
            pen.fill(path: shape, from: V3(x, win.y1, win.z0), to: V3(x, win.y0, win.z1),
                     [st(0, .white.opacity(0.12)), st(0.4, .white.opacity(0.02)), st(0.75, .white.opacity(0)), st(1, .white.opacity(0.08))])
            var clipped = pen.ctx
            clipped.clip(to: shape)
            let y = win.y1 - 0.12
            pen.on(clipped).fill(wx(x, y, y + 0.04, win.z0, win.z1), color: .white.opacity(0.2))
            pen.ctx.stroke(shape, with: .color(pen.tone(RGB(hex: "#5B6690"), win.z0)),
                           lineWidth: CGFloat(max(1.2, cam.f * 0.045 / max(win.z0, 0.8))))
        }
    }

    /// 창 옆 벽의 액자: 파스텔 바탕에 하트 · 별 · 웃는 얼굴 · 구름 · 해 같은 작은 그림
    private static func posters(_ pen: Pen, s: Double) {
        let x = s * hw
        let colors: [(String, String, String)] = [
            ("#FFD6E4", "#FFF0F5", "#FF7FA8"), ("#FFF0B8", "#FFFAE0", "#FFB21E"), ("#CFF3E4", "#EEFBF5", "#2FBF8F"),
            ("#D9E4FF", "#F0F4FF", "#5B7BFF"), ("#FFE0CC", "#FFF4EA", "#FF8A4C"),
        ]
        var n = s > 0 ? 2 : 0
        for seg in segs where seg.kind == .seat {
            let spots = [(seg.a + 0.16, seg.a + 0.6), (seg.b - 0.6, seg.b - 0.16)]
            for spot in spots where spot.0 >= z0 + 0.05 {
                let a = spot.0, b = spot.1
                let kind = n % colors.count
                let pick = colors[kind]
                n += 1
                pen.ctx.fill(pen.rounded(wx(x, 1.0, 1.62, a, b), 0.04), with: .color(pen.tone(RGB(hex: "#FFFFFF"), a)))
                pen.fill(path: pen.rounded(wx(x, 1.03, 1.59, a + 0.03, b - 0.03), 0.03), from: V3(x, 1.59, a), to: V3(x, 1.03, b),
                         [st(0, pen.tone(RGB(hex: pick.0), a)), st(1, pen.tone(RGB(hex: pick.1), a))])
                let ink = RGB(hex: pick.2)
                icon(pen, kind: kind, x: x, y: 1.36, z: (a + b) / 2, r: 0.11, color: pen.tone(ink, a))
                pen.ctx.fill(pen.rounded(wx(x, 1.1, 1.14, a + 0.1, b - 0.1), 0.02), with: .color(pen.tone(ink, a, 0.45)))
            }
        }
    }

    /// 벽면(x 고정)에 그리는 작은 그림. kind: 0 하트 · 1 별 · 2 웃는 얼굴 · 3 구름 · 4 해
    private static func icon(_ pen: Pen, kind: Int, x: Double, y: Double, z: Double, r: Double, color: Color) {
        let cam = pen.cam
        func pt(_ u: Double, _ v: Double) -> CGPoint {
            cam.p(V3(x, y + v * r, z + u * r))
        }
        func oval(_ u: Double, _ v: Double, _ ru: Double, _ rv: Double) -> Path {
            let a = pt(u - ru, v + rv)
            let b = pt(u + ru, v - rv)
            let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: max(abs(b.x - a.x), 1), height: max(abs(b.y - a.y), 1))
            return Path(ellipseIn: rect)
        }
        let unit = cam.f * r / z
        switch kind {
        case 0:
            var heart = Path()
            heart.move(to: pt(0, -0.9))
            heart.addCurve(to: pt(0, 0.45), control1: pt(-1.5, 0.1), control2: pt(-0.8, 1.2))
            heart.addCurve(to: pt(0, -0.9), control1: pt(0.8, 1.2), control2: pt(1.5, 0.1))
            pen.ctx.fill(heart, with: .color(color))
        case 1:
            var star = Path()
            for i in 0..<10 {
                let angle = Double.pi / 2 + Double(i) * Double.pi / 5
                let rr = i % 2 == 1 ? 0.45 : 1.0
                let p = pt(cos(angle) * rr, sin(angle) * rr)
                if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
            }
            star.closeSubpath()
            pen.ctx.stroke(star, with: .color(color), style: StrokeStyle(lineWidth: CGFloat(max(1, unit * 0.25)), lineJoin: .round))
            pen.ctx.fill(star, with: .color(color))
        case 2:
            pen.ctx.fill(oval(0, 0, 1, 1), with: .color(color))
            pen.ctx.fill(oval(-0.38, 0.25, 0.13, 0.13), with: .color(.white))
            pen.ctx.fill(oval(0.38, 0.25, 0.13, 0.13), with: .color(.white))
            var smile = Path()
            smile.move(to: pt(-0.4, -0.25))
            smile.addQuadCurve(to: pt(0.4, -0.25), control: pt(0, -0.7))
            pen.ctx.stroke(smile, with: .color(.white), style: StrokeStyle(lineWidth: CGFloat(max(0.8, unit * 0.12)), lineCap: .round))
        case 3:
            pen.ctx.fill(oval(-0.55, -0.1, 0.55, 0.55), with: .color(color))
            pen.ctx.fill(oval(0.1, 0.25, 0.7, 0.7), with: .color(color))
            pen.ctx.fill(oval(0.7, -0.1, 0.5, 0.5), with: .color(color))
            pen.ctx.fill(oval(0.05, -0.25, 0.6, 0.6), with: .color(color))
        default:
            pen.ctx.fill(oval(0, 0, 0.55, 0.55), with: .color(color))
            var rays = Path()
            for i in 0..<8 {
                let angle = Double(i) * Double.pi / 4
                rays.move(to: pt(cos(angle) * 0.8, sin(angle) * 0.8))
                rays.addLine(to: pt(cos(angle) * 1.15, sin(angle) * 1.15))
            }
            pen.ctx.stroke(rays, with: .color(color), style: StrokeStyle(lineWidth: CGFloat(max(0.8, unit * 0.14)), lineCap: .round))
        }
    }

    /// 의자 위 선반, 선반 그림자, 의자 밑 그늘, 바닥에 비친 의자 색
    private static func rack(_ pen: Pen, s: Double, korail: Bool) {
        let x = s * hw
        for seg in segs where seg.kind != .door {
            let a = max(seg.a + 0.1, z0)
            let b = seg.b - 0.1
            pen.fill(fy(1.78, x, s * 1.14, a, b), RGB(hex: "#E3EAF2"), z: max(a, 2))
            pen.fill(wx(s * 1.14, 1.755, 1.805, a, b), from: V3(s * 1.14, 1.805, 1), to: V3(s * 1.14, 1.755, 1),
                     [st(0, Color(hex: "#FFFFFF")), st(0.5, Color(hex: "#D5DEE8")), st(1, Color(hex: "#B5C0CE"))])
            let dark = Color(hex: "#AA826E")
            pen.fill(wx(x, 1.52, 1.77, a, b), from: V3(x, 1.77, 1.5), to: V3(x, 1.52, 1.5),
                     [st(0, dark.opacity(0.14)), st(1, dark.opacity(0))])
        }
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 7))
            pen.on(layer).fill(fy(0, s * 1.16, s * 0.9, z0, zEnd), color: Color(hex: "#966E64").opacity(0.22))
        }
        let seatTone = seatColor(korail).color(0.16)
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 5))
            let glow = pen.on(layer)
            for seg in segs where seg.kind != .door {
                glow.fill(fy(0, s * 0.98, s * 0.82, max(seg.a + 0.1, z0), seg.b - 0.1), color: seatTone)
            }
        }
    }

    /// 의자 · 의자 끝판 · 곡선 봉을 먼 것부터 그린다
    private static func furniture(_ pen: Pen, s: Double, korail: Bool) {
        let fabric = seatColor(korail)
        for seg in segs.reversed() where seg.kind != .door {
            let a = seg.a, b = seg.b
            let n = seg.kind == .prio ? 3 : 7
            let pad = 0.12
            let sw = (b - a - 2 * pad) / Double(n)
            if seg.kind == .seat { seatEnd(pen, s: s, z: b - 0.05, far: true, korail: korail) }
            let zs = max(a + pad - 0.04, z0)
            let ze = b - pad + 0.04
            if ze > zs {
                // 긴 의자 틀과 의자 밑 판
                pen.fill([V3(s * 1.48, 0.44, zs), V3(s * 1.48, 0.44, ze), V3(s * 1.02, 0.425, ze), V3(s * 1.02, 0.425, zs)], fabric.shade(0.78))
                pen.fill([V3(s * 1.47, 0.46, zs), V3(s * 1.47, 0.46, ze), V3(s * 1.495, 1.0, ze), V3(s * 1.495, 1.0, zs)], fabric.shade(0.78))
                pen.fill([V3(s * 1.05, 0.33, zs), V3(s * 1.05, 0.33, ze), V3(s * 1.13, 0.04, ze), V3(s * 1.13, 0.04, zs)],
                         from: V3(s * 1.05, 0.33, zs), to: V3(s * 1.13, 0.04, zs),
                         [st(0, pen.tone(RGB(hex: "#F1F4F8"), zs)), st(0.5, pen.tone(RGB(hex: "#DCE3EC"), zs)), st(1, pen.tone(RGB(hex: "#C2CCD9"), zs))])
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                let start = a + pad + Double(i) * sw
                let end = start + sw
                if end < z0 + 0.08 { continue }
                var c = fabric
                if seg.kind == .prio {
                    c = prio
                } else if i == n - 1 && a > 3 {
                    c = pink   // 임산부 배려석
                }
                seat(pen, s: s, z0: max(start, z0), z1: end, c)
            }
            if a > z0 + 0.01 { seatEnd(pen, s: s, z: a + 0.05, far: false, korail: korail) }
            // 임산부 배려석 앞 바닥의 분홍 표시
            if seg.kind == .seat && a > 3 {
                pen.fill(fy(0.002, s * 0.92, s * 0.6, b - pad - sw + 0.04, b - pad - 0.06), RGB(hex: "#FF8FB8"), z: b - 1)
            }
        }
    }

    /// 쿠션 하나: 폭신하게 부푼 등받이와 앉는 면, 둥근 앞 모서리, 위에 맺힌 작은 윤기
    private static func seat(_ pen: Pen, s: Double, z0 start: Double, z1 end: Double, _ c: RGB) {
        let a = start + 0.018
        let b = end - 0.018
        guard b > a else { return }
        let top = c.mix(fog, pen.k(a))
        let back = top.shade(0.97)
        // 가까운 의자는 화면 밖으로 길게 뻗어서 둥글림을 줄인다
        let near = a < 2.7
        let cap = near ? 0.22 : 0.44
        let rr = near ? 0.06 : 0.11
        let edge = top.shade(0.8).color(0.7)
        let edgeWidth = CGFloat(max(0.6, pen.cam.f * 0.008 / a))
        let backShape = pen.rounded([V3(s * 1.44, 0.5, a), V3(s * 1.44, 0.5, b), V3(s * 1.49, 1.02, b), V3(s * 1.49, 1.02, a)], rr, cap: cap)
        pen.fill(path: backShape, from: V3(s * 1.44, 0.5, a), to: V3(s * 1.49, 1.02, a),
                 [st(0, back.shade(0.86).color()), st(0.3, back.color()), st(0.7, back.shade(1.1).color()), st(1, back.shade(0.98).color())])
        if !near { pen.ctx.stroke(backShape, with: .color(edge), lineWidth: edgeWidth) }
        let cushion = pen.rounded([V3(s * 1.45, 0.47, a), V3(s * 1.45, 0.47, b), V3(s * 1.0, 0.455, b), V3(s * 1.0, 0.455, a)], rr, cap: cap)
        pen.fill(path: cushion, from: V3(s * 1.45, 0.47, a), to: V3(s * 1.0, 0.455, a),
                 [st(0, top.shade(0.86).color()), st(0.3, top.color()), st(0.8, top.shade(1.12).color()), st(1, top.shade(1.04).color())])
        if !near { pen.ctx.stroke(cushion, with: .color(edge), lineWidth: edgeWidth) }
        pen.fill(path: pen.rounded([V3(s * 1.0, 0.462, a), V3(s * 1.0, 0.462, b), V3(s * 1.04, 0.33, b), V3(s * 1.04, 0.33, a)], 0.03),
                 from: V3(s * 1.0, 0.462, a), to: V3(s * 1.04, 0.33, a),
                 [st(0, top.shade(1.04).color()), st(0.5, top.shade(0.9).color()), st(1, top.shade(0.78).color())])
        guard a < 8 else { return }
        let p = pen.cam.p(V3(s * 1.12, 0.468, a + (b - a) * 0.42))
        let rx = max(1.5, pen.cam.f * 0.05 / a)
        let ry = max(0.6, pen.cam.f * 0.015 / a)
        pen.ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - rx, y: Double(p.y) - ry, width: rx * 2, height: ry * 2)),
                     with: .color(.white.opacity(0.35)))
    }

    /// 의자 끝판(서울: 스테인리스, 코레일: 흰색)과 선반까지 휘어 올라가는 봉, 문 쪽 짧은 가로 봉
    private static func seatEnd(_ pen: Pen, s: Double, z: Double, far: Bool, korail: Bool) {
        guard z > z0 + 0.05 else { return }
        let cam = pen.cam
        var plate = Path()
        plate.move(to: cam.p(V3(s * 1.5, 0.08, z)))
        plate.addLine(to: cam.p(V3(s * 1.0, 0.08, z)))
        plate.addLine(to: cam.p(V3(s * 0.985, 0.5, z)))
        plate.addQuadCurve(to: cam.p(V3(s * 1.2, 0.74, z)), control: cam.p(V3(s * 1.02, 0.62, z)))
        plate.addQuadCurve(to: cam.p(V3(s * 1.5, 1.06, z)), control: cam.p(V3(s * 1.38, 0.98, z)))
        plate.closeSubpath()
        let stops: [Gradient.Stop]
        if korail {
            stops = [st(0, pen.tone(RGB(hex: "#F3EBDD"), z)), st(0.6, pen.tone(RGB(hex: "#FFFFFF"), z)), st(1, pen.tone(RGB(hex: "#F6F0E6"), z))]
        } else {
            stops = [st(0, pen.tone(RGB(hex: "#CBD8E6"), z)), st(0.45, pen.tone(RGB(hex: "#E9F0F7"), z)),
                     st(0.8, pen.tone(RGB(hex: "#FFFFFF"), z)), st(1, pen.tone(RGB(hex: "#D9E3EE"), z))]
        }
        pen.fill(path: plate, from: V3(s * 1.5, 0.5, z), to: V3(s * 1.0, 0.5, z), stops)
        pen.ctx.stroke(plate, with: .color(pen.tone(RGB(hex: "#B5C2D2"), z)), lineWidth: CGFloat(max(0.8, cam.f * 0.012 / z)))
        pen.pipe([V3(s * 0.99, 0.52, z), V3(s * 0.97, 0.95, z), V3(s * 1.1, 1.35, z), V3(s * 1.14, 1.78, z)], radius: 0.017)
        let dz = far ? 0.32 : -0.32
        pen.pipe([V3(s * 1.46, 1.02, z), V3(s * 1.46, 1.02, z + dz * 0.5), V3(s * 1.46, 1.02, z + dz)], radius: 0.014)
    }

    // MARK: 승객과 손잡이(움직임)

    /// 의자에 앉은 작은 승객들과 고양이. 열차가 흔들리면 같이 까딱거린다.
    static func passengers(_ ctx: GraphicsContext, size: CGSize, time t: Double, speed: Double) {
        let pen = makePen(ctx, size)
        let amp = 0.01 * max(speed, 0.15)
        let folks: [(s: Double, z: Double, body: String, hair: String)] = [
            (-1, 11.2, "#FFB86B", "#6B4A3A"), (1, 9.9, "#9AD0FF", "#2E2A3A"), (-1, 6.4, "#FF9EC4", "#4A3528"),
            (1, 5.3, "#B8E986", "#3A2E2A"), (-1, 5.4, "#B9A6FF", "#2E2A3A"),
        ]
        for (k, folk) in folks.enumerated() {
            Folk.person(pen, x: folk.s * 1.2, base: 0.46, z: folk.z, pose: .seated(side: folk.s),
                        body: RGB(hex: folk.body), hair: RGB(hex: folk.hair), phase: Double(k), time: t, bob: amp)
        }
        Folk.cat(pen, x: 1.22, base: 0.46, z: 6.7, side: 1, phase: 3, time: t)
    }


    /// 손잡이 봉과 삼각 손잡이. 실제처럼 통로 방향을 바라본다. 서울: 왼쪽 빨강·오른쪽 노선색, 코레일: 밤색.
    static func handles(_ ctx: GraphicsContext, size: CGSize, time t: Double, speed: Double, tint: RGB, korail: Bool) {
        let pen = makePen(ctx, size)
        let cam = pen.cam
        let strap = RGB(hex: "#F1F1EE")
        let strapEdge = RGB(hex: "#C9CBC9")
        let cuff = RGB(hex: "#FFFFFF")
        let bracket = RGB(hex: "#EDEFF0")
        for s in [-1.0, 1.0] {
            let x = s * 0.98
            let y = 1.93
            // 천장에서 내려온 흰 받침
            for z in stride(from: 1.0, to: zEnd - 0.4, by: 1.3) {
                var arm = Path()
                arm.move(to: cam.p(V3(s * 1.12, 2.1, z)))
                arm.addQuadCurve(to: cam.p(V3(x, y + 0.01, z)), control: cam.p(V3(s * 0.99, 2.08, z)))
                ctx.stroke(arm, with: .color(pen.tone(bracket, z)),
                           style: StrokeStyle(lineWidth: CGFloat(max(1.2, cam.f * 0.04 / z)), lineCap: .round))
            }
            pen.fill(wx(x, y - 0.026, y + 0.026, z0, zEnd - 0.3), from: V3(x, y + 0.026, 1), to: V3(x, y - 0.026, 1),
                     [st(0, Color(hex: "#FFFFFF")), st(0.5, Color(hex: "#D5DEE8")), st(1, Color(hex: "#AEBBCB"))])
            let ring = s < 0 ? RGB(hex: "#FF6B6B") : tint.mix(RGB(hex: "#FFFFFF"), 0.12)
            for seg in segs.reversed() where seg.kind != .door {
                var spots: [Double] = []
                for z in stride(from: seg.a + 0.3, to: seg.b - 0.2, by: 0.4) { spots.append(z) }
                let c = seg.kind == .prio ? RGB(hex: "#FFC94A") : ring
                for z in spots.reversed() where z > z0 + 0.3 {
                    // 느린 흔들림에 잔떨림을 조금 얹는다
                    let swing = sin(t * 1.9 + z * 0.9) * 0.09 + sin(t * 3.1 + z * 1.7) * 0.03
                    let dx = sin(swing * max(speed, 0.05))
                    let unit = cam.f / z
                    let top = V3(x, y, z)
                    let mid = V3(x + dx * 0.2, y - 0.2, z + dx * 0.12)
                    let low = V3(x + dx * 0.28, y - 0.28, z + dx * 0.168)
                    pen.line(top, mid, pen.tone(strap, z), max(1.4, unit * 0.04))
                    pen.line(top, mid, pen.tone(strapEdge, z), max(0.4, unit * 0.006))
                    pen.line(mid, low, pen.tone(cuff, z), max(2.2, unit * 0.06), round: true)
                    let apex = V3(x + dx * 0.275, y - 0.275, z + dx * 0.165)
                    let baseX = x + dx * 0.43
                    let baseZ = z + dx * 0.258
                    let tri = pen.rounded([apex, V3(baseX + 0.095, y - 0.43, baseZ), V3(baseX - 0.095, y - 0.43, baseZ)], 0.045)
                    ctx.stroke(tri, with: .color(pen.tone(c.shade(0.86), z)),
                               style: StrokeStyle(lineWidth: CGFloat(max(2.2, unit * 0.036)), lineJoin: .round))
                    ctx.stroke(tri, with: .color(pen.tone(c.mix(RGB(hex: "#FFFFFF"), 0.3), z)),
                               style: StrokeStyle(lineWidth: CGFloat(max(0.9, unit * 0.013)), lineJoin: .round))
                }
            }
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

/// 화면 전체 열차 안: 통로에 서서 객실 끝을 바라본 모습.
/// 실제 전동차 사진을 보고 그렸다: 천장 에어컨 그릴과 조명 · 삼각 손잡이 · 선반 · 큰 창과 액자 광고 · 출입문과 노선도 ·
/// 긴 의자(임산부 배려석 · 교통약자석)와 의자 끝판 · 가운데 색 바닥 · 매달린 쌍둥이 모니터(이번 역 · 다음 역).
/// 창밖: 달리는 중 터널 등이 지나가고 → 감속하며 느려지다 승강장으로 바뀜. 지상 구간은 시간대에 맞는 하늘과 건물.
/// 달리는 중에만 그림 전체가 느리게 좌우로 흔들리고 손잡이가 따라 흔들린다.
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
            let board = TrainArt.boardRect(size)
            let korail = TrainArt.isKorail(line.id)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let rel = t.truncatingRemainder(dividingBy: 1000)
                let speed = speedSmooth.step(to: motion.speed, at: t, rate: 0.7)
                let platform = platformSmooth.step(to: motion.platform, at: t, rate: 1.1)
                let pos = scroller.advance(to: t, speed: speed)
                let hour = KST.calendar.component(.hour, from: context.date)
                // 달릴 때만: 느린 좌우 흔들림에 잔떨림을 조금 얹고, 몸이 기울듯 아주 살짝 돈다
                let jx = (sin(rel * 1.3) * 1.5 + sin(rel * 2.9) * 0.6 + sin(rel * 19.0) * 0.25) * speed
                let jy = (sin(rel * 4.7) * 0.5 + sin(rel * 7.3) * 0.3 + sin(rel * 23.0) * 0.2) * speed
                let roll = (sin(rel * 0.9) * 0.22 + sin(rel * 2.1) * 0.08) * speed
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        TrainArt.outside(ctx, size: size, tint: RGB(hex: line.color), pos: pos, speed: speed,
                                         platform: platform, above: aboveGround, hour: hour, time: rel)
                    }
                    TrainInteriorLayer(hex: line.color, korail: korail, size: size).equatable()
                    Canvas { ctx, size in
                        TrainArt.passengers(ctx, size: size, time: rel, speed: speed)
                        TrainArt.handles(ctx, size: size, time: rel, speed: speed, tint: RGB(hex: line.color), korail: korail)
                    }
                    TwinMonitor(current: current, next: next)
                        .frame(width: board.width, height: board.height)
                        .offset(x: board.minX, y: board.minY)
                }
                .scaleEffect(1.03)
                .rotationEffect(.degrees(roll))
                .offset(x: jx, y: jy)
            }
        }
        .background(Color(hex: "#FFF4E8"))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// 천장에 매달린 쌍둥이 모니터(흰 몸체에 화면 둘): 왼쪽은 이번 역, 오른쪽은 다음 역.
/// 역이 바뀌면 새 이름이 아래에서 위로 밀려 올라온다.
private struct TwinMonitor: View {
    let current: String
    let next: String?

    var body: some View {
        HStack(spacing: 4) {
            screen(label: "이번 역", name: current, color: P.ledGreen)
            screen(label: "다음 역", name: next ?? "종착", color: P.amber)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            LinearGradient(colors: [Color.white, Color(hex: "#F1F5FA")], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color(hex: "#D5DEE8"), lineWidth: 1))
        .shadow(color: Color(hex: "#966E64").opacity(0.28), radius: 6, y: 4)
        .animation(.easeInOut(duration: 0.35), value: current)
    }

    private func screen(label: String, name: String, color: Color) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text(name)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.6), radius: 2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .id(name)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)))
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#2B3270"), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .clipped()
    }
}
