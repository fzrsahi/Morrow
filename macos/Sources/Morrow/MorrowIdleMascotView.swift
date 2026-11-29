import SwiftUI

/// The idle & official notch mascot for #44 / #485.
/// Draws **Tomo**, Morrow's dual-mode pocket notch buddy, in both smooth Modern
/// and 16-bit Pixel finishes selected by `islandUITheme`.
/// Both finishes respond to `status` (`.idle`, `.processing`/`.running`,
/// `.waitingApproval`/`.waitingQuestion`) on `MascotTimeline` and draw no
/// preview backdrop.
struct MorrowIdleMascotView: View {
    let status: MascotAgentStatus
    var size: CGFloat = 27
    @AppStorage(SettingsKey.islandUITheme) private var islandUITheme = SettingsDefaults.islandUITheme

    private var isPixel: Bool { islandUITheme == IslandUITheme.pixel.rawValue }
    private var isWorking: Bool { status == .processing || status == .running }
    private var isWaiting: Bool { status == .waitingApproval || status == .waitingQuestion }

    // Modern palette: porcelain silver-blue → indigo shell, dark Dynamic Island screen, glowing cyan face.
    private static let shellTop = Color(red: 241 / 255, green: 245 / 255, blue: 249 / 255)
    private static let shellMid = Color(red: 203 / 255, green: 213 / 255, blue: 225 / 255)
    private static let shellBottom = Color(red: 148 / 255, green: 163 / 255, blue: 248 / 255)
    private static let modernNub = Color(red: 108 / 255, green: 123 / 255, blue: 1)
    private static let modernLed = Color(red: 1, green: 226 / 255, blue: 154 / 255)
    private static let alertAmber = Color(red: 1, green: 184 / 255, blue: 77 / 255)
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

    // MARK: - Modern: porcelain pocket shell, Dynamic Island screen and status-aware cyan face

    private func drawModern(context: inout GraphicsContext, canvasSize: CGSize, t: Double) {
        let scale = min(canvasSize.width, canvasSize.height) / 64
        let bob: CGFloat = if isWaiting {
            -abs(sin(t * 6.0)) * 2.0 * scale
        } else if isWorking {
            sin(t * 5.2) * 0.9 * scale
        } else {
            sin(t * 2.4) * 0.5 * scale
        }
        let blink = !isWaiting && t.truncatingRemainder(dividingBy: 3.6) < 0.16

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

        // Top status LED (amber when waiting, pulsing bright cyan/gold when working)
        let ledColor: Color = isWaiting
            ? Self.alertAmber
            : (isWorking ? Self.modernFace : Self.modernLed)
        let ledOpacity = isWorking ? (0.65 + 0.35 * sin(t * 6.0)) : 1.0
        context.fill(
            Path(ellipseIn: rect(32 - 2.2, 13 - 2.2, 4.4, 4.4)),
            with: .color(ledColor.opacity(ledOpacity))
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
        let rimColor = isWaiting ? Self.alertAmber.opacity(0.85) : Self.modernScreenRim.opacity(0.45)
        context.stroke(screenPath, with: .color(rimColor), lineWidth: (isWaiting ? 1.4 : 0.9) * scale)

        // Status-aware cyan face
        let faceStyle = StrokeStyle(lineWidth: 2.4 * scale, lineCap: .round, lineJoin: .round)
        if isWaiting {
            // Wide alert o o eyes + curious o mouth
            for cx in [24.5, 39.5] {
                context.fill(
                    Path(ellipseIn: rect(cx - 2.6, 28 - 3.2, 5.2, 6.4)),
                    with: .color(Self.modernFace)
                )
            }
            context.stroke(
                Path(ellipseIn: rect(32 - 2.6, 36.8 - 2.2, 5.2, 4.4)),
                with: .color(Self.modernFace),
                lineWidth: 2.0 * scale
            )
        } else if blink {
            for (x1, x2) in [(21.0, 28.0), (36.0, 43.0)] {
                var dash = Path()
                dash.move(to: point(x1, 29.5))
                dash.addLine(to: point(x2, 29.5))
                context.stroke(dash, with: .color(Self.modernFace), style: faceStyle)
            }
            var smile = Path()
            smile.move(to: point(27, 36))
            smile.addQuadCurve(to: point(37, 36), control: point(32, 40))
            context.stroke(smile, with: .color(Self.modernFace), style: faceStyle)
        } else {
            var leftEye = Path()
            leftEye.move(to: point(21, 30.5))
            leftEye.addQuadCurve(to: point(28, 30.5), control: point(24.5, 25.5))
            context.stroke(leftEye, with: .color(Self.modernFace), style: faceStyle)

            var rightEye = Path()
            rightEye.move(to: point(36, 30.5))
            rightEye.addQuadCurve(to: point(43, 30.5), control: point(39.5, 25.5))
            context.stroke(rightEye, with: .color(Self.modernFace), style: faceStyle)

            var smile = Path()
            smile.move(to: point(27, 36))
            smile.addQuadCurve(to: point(37, 36), control: point(32, 40))
            context.stroke(smile, with: .color(Self.modernFace), style: faceStyle)
        }

        // Subtle floating cyan z accent when idle
        if status == .idle {
            let zDrift = sin(t * 2.0) * 0.8 * scale
            var zPath = Path()
            zPath.move(to: CGPoint(x: 41 * scale, y: 20.5 * scale + bob + zDrift))
            zPath.addLine(to: CGPoint(x: 45 * scale, y: 20.5 * scale + bob + zDrift))
            zPath.addLine(to: CGPoint(x: 41 * scale, y: 24.0 * scale + bob + zDrift))
            zPath.addLine(to: CGPoint(x: 45 * scale, y: 24.0 * scale + bob + zDrift))
            context.stroke(
                zPath,
                with: .color(Self.modernFace.opacity(0.65)),
                style: StrokeStyle(lineWidth: 1.3 * scale, lineCap: .round, lineJoin: .round)
            )
        }

        // Three symmetric chin dots (chasing cyan highlight while working)
        let activeDot = isWorking ? Int(t * 4.0) % 3 : -1
        for (idx, cx) in [26.0, 32.0, 38.0].enumerated() {
            let color = (idx == activeDot) ? Self.modernFace : Self.modernNub.opacity(0.65)
            context.fill(
                Path(ellipseIn: rect(cx - 1.5, 49.5 - 1.5, 3.0, 3.0)),
                with: .color(color)
            )
        }
    }

    // MARK: - Pixel: 16-bit stepped handheld shell, black CRT screen and status-aware pixel face

    private func drawPixel(context: inout GraphicsContext, canvasSize: CGSize, t: Double) {
        let unit = min(canvasSize.width, canvasSize.height) / 20
        let bob: CGFloat = if isWaiting {
            -abs(sin(t * 6.0)) * 0.65 * unit
        } else if isWorking {
            sin(t * 5.2) * 0.30 * unit
        } else {
            sin(t * 2.4) * 0.16 * unit
        }
        let blink = !isWaiting && t.truncatingRemainder(dividingBy: 3.6) < 0.16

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

        // Status LED pixel (amber when waiting, pulsing cyan when working, gold when idle)
        let ledColor: Color = isWaiting
            ? Self.alertAmber
            : (isWorking ? Self.pixelCyan.opacity(0.65 + 0.35 * sin(t * 6.0)) : Self.pixelLed)
        fill(9, 4, 2, 1, ledColor)

        // Pitch-black square CRT screen (amber top rim when waiting)
        if isWaiting {
            fill(5, 5, 10, 1, Self.alertAmber)
        }
        fill(5, 6, 10, 7, Self.pixelScreen)

        if isWaiting {
            // Wide 2×2 alert eyes + curious 2×1 mouth
            fill(6, 8, 2, 2, Self.pixelCyan)
            fill(12, 8, 2, 2, Self.pixelCyan)
            fill(9, 11, 2, 1, Self.alertAmber)
        } else if blink {
            fill(6, 9, 3, 1, Self.pixelCyan)
            fill(11, 9, 3, 1, Self.pixelCyan)
            fill(8, 11, 1, 1, Self.pixelCyan)
            fill(9, 12, 2, 1, Self.pixelCyan)
            fill(11, 11, 1, 1, Self.pixelCyan)
        } else {
            fill(6, 9, 1, 1, Self.pixelCyan)
            fill(7, 8, 1, 1, Self.pixelCyan)
            fill(8, 9, 1, 1, Self.pixelCyan)

            fill(11, 9, 1, 1, Self.pixelCyan)
            fill(12, 8, 1, 1, Self.pixelCyan)
            fill(13, 9, 1, 1, Self.pixelCyan)

            fill(8, 11, 1, 1, Self.pixelCyan)
            fill(9, 12, 2, 1, Self.pixelCyan)
            fill(11, 11, 1, 1, Self.pixelCyan)
        }

        // Subtle pixel z when idle
        if status == .idle {
            fill(13, 6, 2, 1, Self.pixelCyan.opacity(0.65))
            fill(13, 7, 1, 1, Self.pixelCyan.opacity(0.65))
        }

        // 3 symmetric chin dot pixels (chasing cyan highlight while working)
        let activeDot = isWorking ? Int(t * 4.0) % 3 : -1
        for (idx, cx) in [6, 9, 12].enumerated() {
            fill(CGFloat(cx), 14, 2, 1, idx == activeDot ? Self.pixelCyan : Self.pixelIndigo)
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
