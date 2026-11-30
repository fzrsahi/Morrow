import SwiftUI

/// The idle & official notch mascot for #44 / #485.
/// Draws **Tomo**, Morrow's dual-mode pocket notch buddy, in both smooth Modern
/// and 16-bit Pixel finishes selected by `islandUITheme`.
/// Uses a dedicated standby expression cycle on `MascotTimeline(interval: 0.12)`
/// so `MascotAnimationGate` freezes it cleanly at the `t = 0` `^ ‿ ^` pose
/// when the collapsed notch is settled.
struct MorrowIdleMascotView: View {
    var status: MascotAgentStatus = .idle
    var size: CGFloat = 27
    @AppStorage(SettingsKey.islandUITheme) private var islandUITheme = SettingsDefaults.islandUITheme

    private var isPixel: Bool { islandUITheme == IslandUITheme.pixel.rawValue }

    // Modern palette: porcelain silver-blue → indigo shell, dark Dynamic Island screen, glowing cyan face.
    private static let shellTop = Color(red: 241 / 255, green: 245 / 255, blue: 249 / 255)
    private static let shellMid = Color(red: 203 / 255, green: 213 / 255, blue: 225 / 255)
    private static let shellBottom = Color(red: 148 / 255, green: 163 / 255, blue: 248 / 255)
    private static let modernNub = Color(red: 108 / 255, green: 123 / 255, blue: 1)
    private static let modernLed = Color(red: 1, green: 226 / 255, blue: 154 / 255)
    private static let modernScreenTop = Color(red: 8 / 255, green: 11 / 255, blue: 20 / 255)
    private static let modernScreenBottom = Color(red: 18 / 255, green: 24 / 255, blue: 44 / 255)
    private static let modernScreenRim = Color(red: 125 / 255, green: 211 / 255, blue: 252 / 255)
    private static let modernFace = Color(red: 165 / 255, green: 236 / 255, blue: 1)

    // Pixel palette: hard 16-bit handheld bevels, pitch-black CRT screen, crisp cyan face.
    private static let pixelWhite = Color.white
    private static let pixelSilver = Color(red: 226 / 255, green: 232 / 255, blue: 240 / 255)
    private static let pixelBevel = Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255)
    private static let pixelIndigo = Color(red: 82 / 255, green: 100 / 255, blue: 232 / 255)
    private static let pixelLed = Color(red: 1, green: 226 / 255, blue: 154 / 255)
    private static let pixelScreen = Color(red: 8 / 255, green: 11 / 255, blue: 20 / 255)
    private static let pixelCyan = Color(red: 155 / 255, green: 233 / 255, blue: 245 / 255)

    private enum IdleExpression {
        case happy
        case blink
        case glanceLeft
        case glanceRight
        case wink

        static func at(_ t: Double) -> IdleExpression {
            let phase = (t.truncatingRemainder(dividingBy: 8.0) + 8.0).truncatingRemainder(dividingBy: 8.0)
            switch phase {
            case 0.00..<1.30: return .happy
            case 1.30..<1.48: return .blink
            case 1.48..<2.50: return .happy
            case 2.50..<3.35: return .glanceLeft
            case 3.35..<4.20: return .glanceRight
            case 4.20..<5.60: return .happy
            case 5.60..<6.08: return .wink
            default: return .happy
            }
        }
    }

    var body: some View {
        MascotTimeline(interval: 0.12) { t in
            Canvas { context, canvasSize in
                if self.isPixel {
                    self.drawPixel(context: &context, canvasSize: canvasSize, t: t)
                } else {
                    self.drawModern(context: &context, canvasSize: canvasSize, t: t)
                }
            }
        }
        .frame(width: size, height: size)
    }

    // MARK: - Modern: porcelain pocket shell, Dynamic Island screen and standby cyan face

    private func drawModern(context: inout GraphicsContext, canvasSize: CGSize, t: Double) {
        let scale = min(canvasSize.width, canvasSize.height) / 64
        let bob = sin(t * 2.4) * 0.55 * scale
        let expression = IdleExpression.at(t)

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * scale, y: y * scale + bob)
        }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: x * scale, y: y * scale + bob, width: w * scale, height: h * scale)
        }

        // Tactile indigo side button nubs
        context.fill(
            Path(roundedRect: rect(5, 24, 5, 14), cornerRadius: 2.5 * scale, style: .continuous),
            with: .color(Self.modernNub)
        )
        context.fill(
            Path(roundedRect: rect(54, 24, 5, 14), cornerRadius: 2.5 * scale, style: .continuous),
            with: .color(Self.modernNub)
        )

        // Rounded porcelain silver-blue → indigo shell
        context.fill(
            Path(roundedRect: rect(9, 8, 46, 48), cornerRadius: 12 * scale, style: .continuous),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.shellTop, location: 0.0),
                    .init(color: Self.shellMid, location: 0.65),
                    .init(color: Self.shellBottom, location: 1.0),
                ]),
                startPoint: point(32, 8),
                endPoint: point(32, 56)
            )
        )

        // Top warm-gold LED with gentle standby breathing (1.0 at t = 0)
        let ledOpacity = 0.82 + 0.18 * cos(t * 2.4)
        context.fill(
            Path(ellipseIn: rect(32 - 2.2, 13 - 2.2, 4.4, 4.4)),
            with: .color(Self.modernLed.opacity(ledOpacity))
        )

        // Inset glossy dark Dynamic Island screen
        let screenPath = Path(roundedRect: rect(15, 18, 34, 25), cornerRadius: 7.5 * scale, style: .continuous)
        context.fill(
            screenPath,
            with: .linearGradient(
                Gradient(colors: [Self.modernScreenTop, Self.modernScreenBottom]),
                startPoint: point(32, 18),
                endPoint: point(32, 43)
            )
        )
        context.stroke(screenPath, with: .color(Self.modernScreenRim.opacity(0.45)), lineWidth: 0.9 * scale)

        // Standby cyan face
        let faceStyle = StrokeStyle(lineWidth: 2.4 * scale, lineCap: .round, lineJoin: .round)

        func strokeCurveEye(x1: CGFloat, x2: CGFloat, cx: CGFloat) {
            var eye = Path()
            eye.move(to: point(x1, 30.5))
            eye.addQuadCurve(to: point(x2, 30.5), control: point(cx, 25.5))
            context.stroke(eye, with: .color(Self.modernFace), style: faceStyle)
        }

        func strokeFlatEye(x1: CGFloat, x2: CGFloat) {
            var dash = Path()
            dash.move(to: point(x1, 29.5))
            dash.addLine(to: point(x2, 29.5))
            context.stroke(dash, with: .color(Self.modernFace), style: faceStyle)
        }

        func strokeSmile(shiftX: CGFloat = 0) {
            let halfSpan: CGFloat = shiftX == 0 ? 5.0 : 4.5
            let controlY: CGFloat = shiftX == 0 ? 40.0 : 39.2
            var smile = Path()
            smile.move(to: point(32 - halfSpan + shiftX, 36))
            smile.addQuadCurve(to: point(32 + halfSpan + shiftX, 36), control: point(32 + shiftX, controlY))
            context.stroke(smile, with: .color(Self.modernFace), style: faceStyle)
        }

        switch expression {
        case .happy:
            strokeCurveEye(x1: 21, x2: 28, cx: 24.5)
            strokeCurveEye(x1: 36, x2: 43, cx: 39.5)
            strokeSmile()
        case .blink:
            strokeFlatEye(x1: 21, x2: 28)
            strokeFlatEye(x1: 36, x2: 43)
            strokeSmile()
        case .glanceLeft, .glanceRight:
            let gx: CGFloat = expression == .glanceLeft ? -1.7 : 1.7
            for cx in [24.5 + gx, 39.5 + gx] {
                context.fill(
                    Path(ellipseIn: rect(cx - 2.2, 29.2 - 2.2, 4.4, 4.4)),
                    with: .color(Self.modernFace)
                )
            }
            strokeSmile(shiftX: gx * 0.6)
        case .wink:
            strokeCurveEye(x1: 21, x2: 28, cx: 24.5)
            strokeFlatEye(x1: 36, x2: 43)
            strokeSmile()
        }

        // Three symmetric chin dots
        for cx in [26.0, 32.0, 38.0] {
            context.fill(
                Path(ellipseIn: rect(cx - 1.5, 49.5 - 1.5, 3.0, 3.0)),
                with: .color(Self.modernNub.opacity(0.65))
            )
        }
    }

    // MARK: - Pixel: 16-bit stepped handheld shell, black CRT screen and standby pixel face

    private func drawPixel(context: inout GraphicsContext, canvasSize: CGSize, t: Double) {
        let unit = min(canvasSize.width, canvasSize.height) / 20
        let bob = sin(t * 2.4) * 0.16 * unit
        let expression = IdleExpression.at(t)

        func fill(_ gx: CGFloat, _ gy: CGFloat, _ gw: CGFloat, _ gh: CGFloat, _ color: Color) {
            let tile = CGRect(
                x: gx * unit,
                y: gy * unit + bob,
                width: gw * unit,
                height: gh * unit
            )
            context.fill(Path(tile), with: .color(color))
        }

        // Side button blocks
        fill(1, 8, 2, 4, Self.pixelIndigo)
        fill(17, 8, 2, 4, Self.pixelIndigo)

        // Stepped 16-bit handheld shell
        fill(4, 3, 12, 1, Self.pixelWhite)
        fill(3, 4, 14, 12, Self.pixelSilver)
        fill(4, 16, 12, 1, Self.pixelBevel)
        fill(3, 4, 1, 12, Self.pixelBevel)
        fill(16, 4, 1, 12, Self.pixelBevel)

        // Top warm-gold LED pixel (1.0 at t = 0)
        let ledOpacity = 0.82 + 0.18 * cos(t * 2.4)
        fill(9, 4, 2, 1, Self.pixelLed.opacity(ledOpacity))

        // Pitch-black square CRT screen
        fill(5, 6, 10, 7, Self.pixelScreen)

        func fillCaretEye(startX: CGFloat) {
            fill(startX, 9, 1, 1, Self.pixelCyan)
            fill(startX + 1, 8, 1, 1, Self.pixelCyan)
            fill(startX + 2, 9, 1, 1, Self.pixelCyan)
        }

        func fillSmile(shiftX: CGFloat = 0) {
            fill(8 + shiftX, 11, 1, 1, Self.pixelCyan)
            fill(9 + shiftX, 12, 2, 1, Self.pixelCyan)
            fill(11 + shiftX, 11, 1, 1, Self.pixelCyan)
        }

        switch expression {
        case .happy:
            fillCaretEye(startX: 6)
            fillCaretEye(startX: 11)
            fillSmile()
        case .blink:
            fill(6, 9, 3, 1, Self.pixelCyan)
            fill(11, 9, 3, 1, Self.pixelCyan)
            fillSmile()
        case .glanceLeft, .glanceRight:
            let gx: CGFloat = expression == .glanceLeft ? -1 : 1
            fill(7 + gx, 8, 2, 2, Self.pixelCyan)
            fill(11 + gx, 8, 2, 2, Self.pixelCyan)
            fillSmile(shiftX: gx)
        case .wink:
            fillCaretEye(startX: 6)
            fill(11, 9, 3, 1, Self.pixelCyan)
            fillSmile()
        }

        // 3 symmetric chin dot pixels
        for cx in [6, 9, 12] {
            fill(CGFloat(cx), 14, 2, 1, Self.pixelIndigo)
        }
    }
}

/// One place for the idle-mascot decision so the notch and its tests agree.
enum IdleMascotSource {
    static let morrow = "morrow"

    static func resolved(agentsEnabled: Bool, defaultSource: String) -> String {
        guard agentsEnabled else { return morrow }
        let preferred = defaultSource.trimmingCharacters(in: .whitespacesAndNewlines)
        return preferred.isEmpty ? SettingsDefaults.defaultSource : preferred
    }
}
