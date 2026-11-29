import SwiftUI

/// The idle notch mascot for #44 / #485. Agents may be switched off for
/// non-agentic users; the app still needs a living mark in the notch, so this
/// draws **Tomo**, Morrow's dual-mode pocket notch buddy.
/// The existing `islandUITheme` key picks the smooth Modern finish or the
/// 16-bit Pixel finish; both keep a slow blink and bob on `MascotTimeline` and
/// draw no preview backdrop.
struct MorrowIdleMascotView: View {
    let status: MascotAgentStatus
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

    var body: some View {
        MascotTimeline(interval: 0.1) { t in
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

    // MARK: - Modern: porcelain pocket shell, Dynamic Island screen and glowing cyan face

    private func drawModern(context: inout GraphicsContext, canvasSize: CGSize, t: Double) {
        let scale = min(canvasSize.width, canvasSize.height) / 64
        let bob = sin(t * 2.4) * 0.5 * scale
        let blink = t.truncatingRemainder(dividingBy: 3.6) < 0.16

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

        // Top warm dawn status LED
        context.fill(
            Path(ellipseIn: rect(32 - 2.2, 13 - 2.2, 4.4, 4.4)),
            with: .color(Self.modernLed)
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
        context.stroke(
            screenPath,
            with: .color(Self.modernScreenRim.opacity(0.45)),
            lineWidth: 0.9 * scale
        )

        // Glowing cyan ^ ‿ ^ face
        let faceStyle = StrokeStyle(lineWidth: 2.4 * scale, lineCap: .round, lineJoin: .round)
        if blink {
            for (x1, x2) in [(21.0, 28.0), (36.0, 43.0)] {
                var dash = Path()
                dash.move(to: point(x1, 29.5))
                dash.addLine(to: point(x2, 29.5))
                context.stroke(dash, with: .color(Self.modernFace), style: faceStyle)
            }
        } else {
            var leftEye = Path()
            leftEye.move(to: point(21, 30.5))
            leftEye.addQuadCurve(to: point(28, 30.5), control: point(24.5, 25.5))
            context.stroke(leftEye, with: .color(Self.modernFace), style: faceStyle)

            var rightEye = Path()
            rightEye.move(to: point(36, 30.5))
            rightEye.addQuadCurve(to: point(43, 30.5), control: point(39.5, 25.5))
            context.stroke(rightEye, with: .color(Self.modernFace), style: faceStyle)
        }

        var smile = Path()
        smile.move(to: point(27, 36))
        smile.addQuadCurve(to: point(37, 36), control: point(32, 40))
        context.stroke(smile, with: .color(Self.modernFace), style: faceStyle)

        // Three small indigo chin dots
        for cx in [27.0, 32.0, 37.0] {
            context.fill(
                Path(ellipseIn: rect(cx - 1.4, 49.5 - 1.4, 2.8, 2.8)),
                with: .color(Self.modernNub.opacity(0.65))
            )
        }
    }

    // MARK: - Pixel: 16-bit stepped handheld shell, black CRT screen and pixel ^ ‿ ^ face

    private func drawPixel(context: inout GraphicsContext, canvasSize: CGSize, t: Double) {
        let unit = min(canvasSize.width, canvasSize.height) / 20
        let bob = sin(t * 2.4) * 0.16 * unit
        let blink = t.truncatingRemainder(dividingBy: 3.6) < 0.16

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

        // Warm gold LED block
        fill(9, 4, 2, 1, Self.pixelLed)

        // Pitch-black square CRT screen
        fill(5, 6, 10, 7, Self.pixelScreen)

        // Crisp pixel ^ ^ eyes (fold into 1-row dashes on blink)
        if blink {
            fill(6, 9, 3, 1, Self.pixelCyan)
            fill(11, 9, 3, 1, Self.pixelCyan)
        } else {
            fill(6, 9, 1, 1, Self.pixelCyan)
            fill(7, 8, 1, 1, Self.pixelCyan)
            fill(8, 9, 1, 1, Self.pixelCyan)

            fill(11, 9, 1, 1, Self.pixelCyan)
            fill(12, 8, 1, 1, Self.pixelCyan)
            fill(13, 9, 1, 1, Self.pixelCyan)
        }

        // Stepped pixel smile
        fill(8, 11, 1, 1, Self.pixelCyan)
        fill(9, 12, 2, 1, Self.pixelCyan)
        fill(11, 11, 1, 1, Self.pixelCyan)

        // 3 chin dot pixels
        fill(7, 15, 1, 1, Self.pixelIndigo)
        fill(10, 15, 1, 1, Self.pixelIndigo)
        fill(12, 15, 1, 1, Self.pixelIndigo)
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
