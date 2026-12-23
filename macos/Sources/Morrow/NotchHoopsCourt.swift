import SwiftUI
import MorrowCore

enum HoopsPalette {
    static func hex(_ value: UInt32, _ opacity: Double = 1) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
        .opacity(opacity)
    }

    static let pixelOrange = hex(0xEE7A25)
    static let pixelTitle = hex(0xFF8A3D)
    static let pixelScrim = hex(0x05060C, 0.82)

    static let modernOrange = hex(0xFF7A2B)
    static let modernOrangeLight = hex(0xFF9A57)
    static let modernSelected = hex(0xF4F4F6)
    static let modernInk = hex(0x141416)
    static let secondary = hex(0xB4B4BD)
    static let modernScrim = hex(0x0A0A0C, 0.76)
}

/// Colours that change with the court scene and the island UI theme.
struct HoopsStyle: Equatable {
    let scene: HoopsCourtScene
    let isPixel: Bool

    private var isGym: Bool { scene == .gym }

    var accent: Color { HoopsPalette.hex(isGym ? 0xFFD34D : 0x6FE3EE) }
    var accentInk: Color { HoopsPalette.hex(isGym ? 0x1B1430 : 0x062024) }
    var selected: Color { isPixel ? accent : HoopsPalette.modernSelected }
    var label: Color {
        isPixel ? HoopsPalette.hex(isGym ? 0xA6A1D6 : 0xA4AAD8) : HoopsPalette.secondary
    }
    var panel: Color {
        isPixel ? HoopsPalette.hex(isGym ? 0x0D0B1D : 0x0A0C1C) : HoopsPalette.hex(0x101016, 0.78)
    }
    var edge: Color { HoopsPalette.hex(isGym ? 0x4A4580 : 0x40477A) }
}

// MARK: - Geometry

/// Maps engine court units to view points, so what the player sees is what the physics collides with.
private struct Stage {
    let size: CGSize
    let scale: CGFloat
    let origin: CGPoint

    init(size: CGSize) {
        self.size = size
        scale = min(size.width / NotchHoopsEngine.courtWidth, size.height / NotchHoopsEngine.courtHeight)
        origin = CGPoint(
            x: (size.width - NotchHoopsEngine.courtWidth * scale) / 2,
            y: (size.height - NotchHoopsEngine.courtHeight * scale) / 2
        )
    }

    func pt(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }

    func x(_ value: Double) -> CGFloat { pt(value, 0).x }
    func y(_ value: Double) -> CGFloat { pt(0, value).y }

    /// Height at which a resting ball touches the floor.
    var floor: CGFloat { y(NotchHoopsEngine.floorY) }
    /// Far edge of the floor; the ball stands a little in front of it.
    var horizon: CGFloat { floor - 18 }
    var rim: CGPoint { pt(NotchHoopsEngine.rimCenterX, NotchHoopsEngine.rimY) }
}

/// Visual rim and ball sizes, a touch larger than the collision shapes so they read well.
private let rimRX = NotchHoopsEngine.rimHalfWidth + 1.5
private let rimRY = 6.5
private let ballRadius = NotchHoopsEngine.ballRadius + 1.5

/// Same scenery on every draw: the crowd, stars and windows must not reshuffle.
private struct SeededRandom {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() * Double(range.count))
    }

    mutating func pick<T>(_ values: [T]) -> T { values[int(0...(values.count - 1))] }
}

// MARK: - Drawing helpers

/// Rectangles snapped to a square grid, batched by colour in draw order.
private struct Cells {
    static let size: CGFloat = 1.5
    private(set) var runs: [(color: Color, path: Path)] = []

    /// Fills a block given in cell units.
    mutating func put(_ x: Int, _ y: Int, _ color: Color, width: Int = 1, height: Int = 1) {
        let rect = CGRect(
            x: CGFloat(x) * Self.size,
            y: CGFloat(y) * Self.size,
            width: CGFloat(width) * Self.size,
            height: CGFloat(height) * Self.size
        )
        if runs.last?.color == color {
            runs[runs.count - 1].path.addRect(rect)
        } else {
            runs.append((color, Path(rect)))
        }
    }

    static func cell(_ value: CGFloat) -> Int { Int((value / size).rounded()) }

    /// Fills a rectangle given in view points.
    mutating func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
        put(Self.cell(x), Self.cell(y), color, width: max(1, Self.cell(width)), height: max(1, Self.cell(height)))
    }

    mutating func polygon(_ points: [CGPoint], _ color: Color) {
        let p = points.map { CGPoint(x: $0.x / Self.size, y: $0.y / Self.size) }
        guard let minY = p.map(\.y).min(), let maxY = p.map(\.y).max() else { return }
        for y in Int(minY)...Int(maxY) {
            let mid = CGFloat(y) + 0.5
            var xs: [CGFloat] = []
            for i in p.indices {
                let a = p[i], b = p[(i + 1) % p.count]
                if (a.y <= mid && mid < b.y) || (b.y <= mid && mid < a.y) {
                    xs.append(a.x + (mid - a.y) * (b.x - a.x) / (b.y - a.y))
                }
            }
            xs.sort()
            for i in stride(from: 0, to: xs.count - 1, by: 2) {
                let from = Int(xs[i].rounded()), to = Int(xs[i + 1].rounded())
                if to > from { put(from, y, color, width: to - from) }
            }
        }
    }

    mutating func line(_ start: CGPoint, _ end: CGPoint, _ color: Color, width: Int = 1) {
        let a = CGPoint(x: start.x / Self.size, y: start.y / Self.size)
        let b = CGPoint(x: end.x / Self.size, y: end.y / Self.size)
        let steps = Int(max(abs(b.x - a.x), abs(b.y - a.y))) * 2 + 1
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            put(Int(a.x + (b.x - a.x) * t), Int(a.y + (b.y - a.y) * t), color, width: width, height: width)
        }
    }

    mutating func disc(_ center: CGPoint, rx: CGFloat, ry: CGFloat, _ color: Color) {
        let cx = center.x / Self.size, cy = center.y / Self.size
        let a = rx / Self.size, b = ry / Self.size
        for y in Int(cy - b)...Int(cy + b) {
            for x in Int(cx - a)...Int(cx + a) where pow((CGFloat(x) - cx) / a, 2) + pow((CGFloat(y) - cy) / b, 2) <= 1 {
                put(x, y, color)
            }
        }
    }

    /// Half of an ellipse: the back arc sits behind the ball, the front arc over it.
    mutating func arc(_ center: CGPoint, rx: CGFloat, ry: CGFloat, front: Bool, _ color: Color, width: Int, dy: CGFloat = 0) {
        for k in 0...180 {
            let t = (Double(k) + (front ? 0 : 180)) * .pi / 180
            put(
                Int((center.x + rx * cos(t)) / Self.size),
                Int((center.y + ry * sin(t)) / Self.size + dy),
                color,
                width: width,
                height: width
            )
        }
    }

    /// Centred 5×7 dot-matrix text using the glyphs behind `PixelText`.
    mutating func text(_ string: String, center: CGPoint, _ color: Color, scale: Int = 1, shadow: Color? = nil) {
        let columns = string.count * (PixelText.W + 1) - 1
        let left = Self.cell(center.x) - columns * scale / 2
        let top = Self.cell(center.y) - PixelText.H * scale / 2
        for (offset, ink) in [(scale, shadow), (0, Optional(color))] {
            guard let ink else { continue }
            var x = left
            for character in string {
                if let glyph = PixelText.glyphs[character] {
                    for (index, bit) in glyph.enumerated() where bit == 1 {
                        put(
                            x + index % PixelText.W * scale + offset,
                            top + index / PixelText.W * scale + offset,
                            ink,
                            width: scale,
                            height: scale
                        )
                    }
                }
                x += (PixelText.W + 1) * scale
            }
        }
    }

    func draw(in context: GraphicsContext) {
        for run in runs {
            context.fill(run.path, with: .color(run.color))
        }
    }
}

private extension GraphicsContext {
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color, radius: CGFloat = 0) {
        fill(
            Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius),
            with: .color(color)
        )
    }

    func oval(_ center: CGPoint, rx: CGFloat, ry: CGFloat, _ color: Color) {
        fill(
            Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)),
            with: .color(color)
        )
    }

    func shape(_ points: [CGPoint], _ shading: GraphicsContext.Shading) {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        fill(path, with: shading)
    }

    func segment(_ points: [CGPoint], _ color: Color, width: CGFloat, dash: [CGFloat] = []) {
        var path = Path()
        path.addLines(points)
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    func vertical(_ rect: CGRect, _ colors: [Color]) {
        fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: colors),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        )
    }

    /// Cylinder shading for poles and pads.
    func cylinder(_ rect: CGRect, edge: Color, shine: Color, radius: CGFloat) {
        fill(
            Path(roundedRect: rect, cornerRadius: radius),
            with: .linearGradient(
                Gradient(stops: [.init(color: edge, location: 0), .init(color: shine, location: 0.3), .init(color: edge, location: 1)]),
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
            )
        )
    }
}

// MARK: - Backdrop

/// Everything that never moves: scenery, floor, zone lines, pole, backboard and the back of the rim.
/// Drawn by `NotchHoopsCourt` into the same `Canvas` as the moving pieces: as a separate
/// layer, the ball, net and front rim went missing on screen while this one stayed.
private struct HoopsBackdrop {
    let scene: HoopsCourtScene
    let isPixel: Bool

    func draw(_ context: GraphicsContext, _ stage: Stage) {
        switch (isPixel, scene) {
        case (true, .gym): drawPixelGym(context, stage)
        case (true, .street): drawPixelStreet(context, stage)
        case (false, .gym): drawModernGym(context, stage)
        case (false, .street): drawModernStreet(context, stage)
        }
    }

    private static let zoneLines = [NotchHoopsEngine.threePointLineX, NotchHoopsEngine.onePointLineX]
    private static let zoneLabels: [(x: Double, points: Int)] = [(72, 3), (158, 2), (232, 1)]
    /// Left edge of the painted key under the hoop, in court units.
    private static let keyX = 320.0

    private func keyShape(_ stage: Stage) -> [CGPoint] {
        let left = stage.x(Self.keyX)
        return [
            CGPoint(x: left, y: stage.horizon + 3),
            CGPoint(x: stage.size.width, y: stage.horizon + 3),
            CGPoint(x: stage.size.width, y: stage.size.height),
            CGPoint(x: left - 24, y: stage.size.height),
        ]
    }

    // MARK: Pixel

    private func pixelFloorMarks(_ cells: inout Cells, _ stage: Stage, key: Color, line: Color, label: Color) {
        let shape = keyShape(stage)
        cells.polygon(shape, key)
        cells.line(shape[0], shape[3], line)
        cells.line(shape[0], shape[1], line)
        for court in Self.zoneLines {
            let x = stage.x(court)
            cells.line(CGPoint(x: x + 7, y: stage.horizon + 2), CGPoint(x: x - 12, y: stage.size.height - 1), line)
        }
        for zone in Self.zoneLabels {
            cells.text("\(zone.points) PT", center: CGPoint(x: stage.x(zone.x) - 4, y: stage.size.height - 8), label)
        }
    }

    private func pixelBoard(_ cells: inout Cells, _ stage: Stage, frame: Color, glass: Color, shine: Color, target: Color) {
        let hex = HoopsPalette.hex
        let ink = hex(0x140C14, 1)
        let a = stage.pt(424, 70), b = stage.pt(442, 83), c = stage.pt(442, 147), d = stage.pt(424, 134)
        func moved(_ p: CGPoint, _ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        cells.polygon([moved(a, -3, -4.5), moved(b, 3, -1.5), moved(c, 3, 3), moved(d, -3, 1.5)], ink)
        cells.polygon([moved(a, -1.5, -1.5), moved(b, 1.5, 0), moved(c, 1.5, 1.5), moved(d, -1.5, 0)], frame)
        cells.polygon([moved(a, 1.5, 3), moved(b, -1.5, 1.5), moved(c, -1.5, -3), moved(d, 1.5, -3)], glass)
        cells.line(moved(a, 3, 7.5), moved(d, 3, -9), shine, width: 2)
        let square = [stage.pt(428, 94), stage.pt(437, 101), stage.pt(437, 132), stage.pt(428, 125)]
        for i in square.indices {
            cells.line(square[i], square[(i + 1) % square.count], target, width: 2)
        }
    }

    private func pixelRimBack(_ cells: inout Cells, _ stage: Stage, color: Color) {
        let ink = HoopsPalette.hex(0x140C14)
        let rim = stage.rim
        let rx = rimRX * stage.scale, ry = rimRY * stage.scale
        cells.arc(rim, rx: rx, ry: ry, front: false, ink, width: 4, dy: -1)
        cells.arc(rim, rx: rx, ry: ry, front: false, color, width: 2)
        cells.polygon([
            CGPoint(x: rim.x + rx - 1.5, y: rim.y - 3),
            CGPoint(x: stage.x(425), y: rim.y - 3),
            CGPoint(x: stage.x(425), y: rim.y + 10),
            CGPoint(x: rim.x + rx, y: rim.y + 3),
        ], color)
    }

    private func drawPixelGym(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let width = stage.size.width, height = stage.size.height
        let horizon = stage.horizon, floor = stage.floor
        let ink = hex(0x140C14)
        var random = SeededRandom(7)
        var cells = Cells()

        cells.rect(0, 0, width, 40, hex(0x141229))
        cells.rect(0, 40, width, 39, hex(0x191733))
        cells.rect(0, 79, width, height - 79, hex(0x1F1C3C))
        for x in stride(from: CGFloat(0), to: width, by: 87) {
            cells.rect(x, 0, 3, horizon, hex(0x12102A))
        }
        for court in [144.0, 285.0] {
            let x = stage.x(court)
            cells.polygon([CGPoint(x: x - 6, y: 7), CGPoint(x: x + 8, y: 7), CGPoint(x: x + 45, y: horizon), CGPoint(x: x - 43, y: horizon)], hex(0x232145))
            cells.rect(x - 11, 0, 23, 5, hex(0x3A3760))
            cells.rect(x - 8, 5, 17, 3, hex(0xFFE9B0))
        }

        // Bleachers with a quiet crowd, kept dim so the ball stays the brightest thing.
        let skins: [UInt32] = [0x5C4152, 0x6C4A58, 0x4C3848]
        let shirts: [UInt32] = [0x3A3466, 0x4C2E52, 0x284258, 0x423D70, 0x54403E]
        for (row, shelf) in [(horizon - 114, UInt32(0x2A2650)), (horizon - 87, 0x302B5A), (horizon - 60, 0x373264)].enumerated() {
            let y = shelf.0
            cells.rect(0, y + 18, width, 9, hex(shelf.1))
            cells.rect(0, y + 18, width, 1.5, hex(0x48427C))
            var x = CGFloat(4 + row * 8)
            while x < width - 8 {
                if random.next() < 0.78 {
                    let shirt = hex(random.pick(shirts)), skin = hex(random.pick(skins))
                    let lift: CGFloat = random.pick([0, 0, 1.5, 3])
                    cells.rect(x + 1.5, y + 3 - lift, 6, 6, skin)
                    cells.rect(x + 1.5, y + 1.5 - lift, 6, 3, hex(0x181430))
                    cells.rect(x, y + 9 - lift, 9, 9 + lift, shirt)
                    if lift == 3 {
                        cells.rect(x - 1.5, y + 3, 1.5, 7.5, skin)
                        cells.rect(x + 9, y + 3, 1.5, 7.5, skin)
                    }
                }
                x += 15
            }
        }

        cells.rect(0, horizon - 30, width, 30, hex(0x1D4A8C))
        cells.rect(0, horizon - 30, width, 3, hex(0x3F7FD0))
        cells.rect(0, horizon - 3, width, 3, hex(0x112D58))
        for x in stride(from: CGFloat(45), to: width, by: 69) {
            cells.rect(x, horizon - 27, 1.5, 24, hex(0x163A70))
        }
        let banner = stage.x(287)
        cells.rect(banner - 57, horizon - 24, 114, 18, hex(0x112D58))
        cells.text("NOTCH HOOPS", center: CGPoint(x: banner, y: horizon - 15), hex(0xFFD34D))

        // Parquet.
        cells.rect(0, horizon, width, height - horizon, hex(0xC4813F))
        let rows: [CGFloat] = [horizon, horizon + 6, horizon + 13.5, horizon + 22.5, horizon + 33, height]
        for (top, bottom) in zip(rows, rows.dropFirst()) where top < height {
            var x = -CGFloat(random.int(0...45))
            while x < width {
                let plank = CGFloat(random.int(39...78))
                cells.rect(x, top, plank, bottom - top, hex(random.pick([0xC4813F, 0xBB7737, 0xCD8C49, 0xB46F33])))
                cells.rect(x, top, 1.5, bottom - top, hex(0x8D5326))
                x += plank
            }
            cells.rect(0, top, width, 1.5, hex(0x9A5C2A))
        }
        cells.rect(0, horizon, width, 1.5, hex(0xF2C27D))
        pixelFloorMarks(&cells, stage, key: hex(0xA63D32), line: hex(0xF4EAD8), label: hex(0x4A2710))

        // Padded pole standing on the floor.
        let pole = stage.x(462), top = stage.y(100), board = stage.x(442)
        cells.disc(CGPoint(x: pole + 4.5, y: floor + 4.5), rx: 30, ry: 4.5, hex(0x7A4A26))
        cells.rect(board, top + 3, pole - board + 6, 10.5, ink)
        cells.rect(board, top + 4.5, pole - board + 4.5, 7.5, hex(0x8D93AD))
        cells.rect(board, top + 4.5, pole - board + 4.5, 1.5, hex(0xC9CEE2))
        cells.rect(pole - 9, top, 18, floor - top + 3, ink)
        cells.rect(pole - 7.5, top + 1.5, 15, floor - top, hex(0x6D7390))
        cells.rect(pole - 6, top + 1.5, 3, floor - top, hex(0xAAB0C8))
        cells.rect(pole - 12, floor - 66, 24, 69, ink)
        cells.rect(pole - 10.5, floor - 64.5, 21, 66, hex(0xC23B3B))
        cells.rect(pole - 9, floor - 64.5, 3, 66, hex(0xE86A5A))
        for y in [floor - 45, floor - 24] {
            cells.rect(pole - 10.5, y, 21, 1.5, hex(0x8C2730))
        }
        cells.rect(pole - 19.5, floor - 3, 39, 9, ink)
        cells.rect(pole - 18, floor - 1.5, 36, 6, hex(0x3B3F58))

        pixelBoard(&cells, stage, frame: hex(0xE9ECF7), glass: hex(0x7FB6D9), shine: hex(0xD7F2FF), target: hex(0xE5483B))
        pixelRimBack(&cells, stage, color: hex(0xB0391A))
        cells.draw(in: context)
    }

    private func drawPixelStreet(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let width = stage.size.width, height = stage.size.height
        let horizon = stage.horizon, floor = stage.floor
        let ink = hex(0x140C14)
        var random = SeededRandom(11)
        var cells = Cells()

        // Dithered night sky.
        let bands: [(CGFloat, UInt32)] = [(0, 0x0B0F2B), (45, 0x131640), (84, 0x22205A), (120, 0x3C2A6A), (150, 0x5F346F), (174, 0x8A426A)]
        for (index, band) in bands.enumerated() {
            cells.rect(0, band.0, width, height - band.0, hex(band.1))
            if index > 0 {
                for x in stride(from: CGFloat(0), to: width, by: 3) {
                    cells.rect(x, band.0 - 1.5, 1.5, 1.5, hex(band.1))
                    cells.rect(x + 1.5, band.0 - 3, 1.5, 1.5, hex(band.1))
                }
            }
        }
        for _ in 0..<90 {
            let x = CGFloat(random.next()) * width, y = CGFloat(random.next()) * 105
            cells.rect(x, y, 1.5, 1.5, hex(random.pick([0xFFFFFF, 0x8F97D8, 0x8F97D8])))
        }
        let moon = stage.pt(191, 43)
        cells.disc(moon, rx: 16.5, ry: 16.5, hex(0xFDF0C4))
        cells.disc(CGPoint(x: moon.x + 6, y: moon.y - 4.5), rx: 13.5, ry: 13.5, hex(0x131640))

        let skylines: [(base: CGFloat, wall: UInt32, window: UInt32, low: Int, high: Int)] = [
            (horizon - 9, 0x2B1F52, 0x6E5A9A, 51, 99),
            (horizon, 0x141033, 0xFFCF6B, 30, 78),
        ]
        for skyline in skylines {
            var x: CGFloat = -9
            while x < width {
                let w = CGFloat(random.int(27...60)), h = CGFloat(random.int(skyline.low...skyline.high))
                cells.rect(x, skyline.base - h, w, h + 12, hex(skyline.wall))
                if random.next() < 0.4 { cells.rect(x + w / 2, skyline.base - h - 10.5, 1.5, 10.5, hex(skyline.wall)) }
                for wy in stride(from: skyline.base - h + 6, to: skyline.base - 6, by: 10.5) {
                    for wx in stride(from: x + 4.5, to: x + w - 4.5, by: 9) where random.next() < 0.22 {
                        cells.rect(wx, wy, 3, 4.5, hex(skyline.window))
                    }
                }
                x += w + CGFloat(random.int(0...6))
            }
        }

        // Chain-link fence.
        for y in Cells.cell(horizon - 63)..<Cells.cell(horizon - 3) {
            for x in 0..<Cells.cell(width) where (x + y) % 8 == 0 || (x - y) % 8 == 0 {
                cells.put(x, y, hex(0x4A4A72))
            }
        }
        cells.rect(0, horizon - 66, width, 4.5, hex(0x8B8FB4))
        cells.rect(0, horizon - 64.5, width, 1.5, hex(0xC3C7E6))
        for x in stride(from: CGFloat(33), to: width, by: 111) {
            cells.rect(x, horizon - 66, 4.5, 66, hex(0x8B8FB4))
            cells.rect(x, horizon - 66, 1.5, 66, hex(0xC3C7E6))
        }
        let lamp = stage.x(282)
        cells.rect(lamp, 87, 4.5, horizon - 87, hex(0x20203A))
        cells.rect(lamp, 84, 21, 4.5, hex(0x20203A))
        cells.rect(lamp + 12, 88.5, 13.5, 4.5, hex(0xFFE6A0))
        cells.rect(0, horizon - 4.5, width, 4.5, hex(0x1A1730))

        // Asphalt.
        cells.rect(0, horizon, width, height - horizon, hex(0x3A3F55))
        cells.rect(0, horizon, width, 1.5, hex(0x7A82A6))
        cells.rect(0, horizon + 1.5, width, 3, hex(0x4B516C))
        for _ in 0..<900 {
            let x = CGFloat(random.next()) * width
            let y = horizon + 4.5 + CGFloat(random.next()) * (height - horizon - 4.5)
            cells.rect(x, y, 1.5, 1.5, hex(random.pick([0x444A63, 0x323649, 0x323649, 0x525976])))
        }
        pixelFloorMarks(&cells, stage, key: hex(0x2E6F78), line: hex(0xE8ECFF), label: hex(0xCDD3F2))

        // Steel pole with hazard stripes.
        let pole = stage.x(463), top = stage.y(96), board = stage.x(442)
        cells.disc(CGPoint(x: pole, y: floor + 4.5), rx: 27, ry: 4.5, hex(0x20222E))
        for (offset, color, thick) in [(CGFloat(0), ink, true), (1.5, hex(0x9AA0BC), false)] {
            cells.line(CGPoint(x: pole - 3, y: top + 21), CGPoint(x: board, y: top + 3 + offset), color, width: thick ? 5 : 3)
            cells.line(CGPoint(x: pole - 3, y: top + 45), CGPoint(x: board, y: stage.y(126) + offset), color, width: thick ? 4 : 2)
        }
        cells.rect(pole - 6, top, 13.5, floor - top + 3, ink)
        cells.rect(pole - 4.5, top + 1.5, 10.5, floor - top, hex(0x7B819E))
        cells.rect(pole - 3, top + 1.5, 3, floor - top, hex(0xC3C7E6))
        for y in Cells.cell(floor - 51)..<Cells.cell(floor - 3) {
            for x in Cells.cell(pole - 4.5)..<Cells.cell(pole + 6) {
                cells.put(x, y, hex((x + y) / 4 % 2 == 0 ? 0x1C1A28 : 0xFFD34D))
            }
        }
        cells.rect(pole - 13.5, floor - 3, 28.5, 9, ink)
        cells.rect(pole - 12, floor - 1.5, 25.5, 6, hex(0x565B74))

        pixelBoard(&cells, stage, frame: hex(0xD8DCEF), glass: hex(0x57638F), shine: hex(0x9FB0E8), target: hex(0xFF5D4A))
        pixelRimBack(&cells, stage, color: hex(0xA8341C))
        cells.draw(in: context)
    }

    // MARK: Modern

    private func modernFloorMarks(_ context: GraphicsContext, _ stage: Stage, key: Color, line: Color, label: Color) {
        let shape = keyShape(stage)
        context.shape(shape, .color(key))
        context.segment([shape[3], shape[0], shape[1]], line.opacity(0.6), width: 1.4)
        for court in Self.zoneLines {
            let x = stage.x(court)
            context.segment([CGPoint(x: x + 7, y: stage.horizon + 1), CGPoint(x: x - 11, y: stage.size.height)], line.opacity(0.55), width: 1.4)
        }
        for zone in Self.zoneLabels {
            context.draw(
                Text("\(zone.points) pt").font(.system(size: 9, weight: .semibold)).foregroundColor(label),
                at: CGPoint(x: stage.x(zone.x) - 4, y: stage.size.height - 8)
            )
        }
    }

    private func modernBoard(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let a = stage.pt(424, 70), b = stage.pt(441, 83), c = stage.pt(441, 147), d = stage.pt(424, 134)
        context.shape(
            [b, CGPoint(x: b.x + 4, y: b.y + 2), CGPoint(x: c.x + 4, y: c.y - 1), c],
            .color(hex(0x9A9CA8))
        )
        var face = Path()
        face.addLines([a, b, c, d])
        face.closeSubpath()
        context.fill(face, with: .linearGradient(Gradient(colors: [.white.opacity(0.34), .white.opacity(0.1)]), startPoint: a, endPoint: c))
        context.stroke(face, with: .color(hex(0xEEF0F6)), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        var square = Path()
        square.addLines([stage.pt(428, 92), stage.pt(437, 99), stage.pt(437, 132), stage.pt(428, 126)])
        square.closeSubpath()
        context.stroke(square, with: .color(hex(0xFF5D4A)), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
    }

    private func modernRimBack(_ context: GraphicsContext, _ stage: Stage) {
        let rim = stage.rim
        let rx = rimRX * stage.scale
        context.segment(rimPoints(stage, front: false), HoopsPalette.hex(0xB64A12), width: 3.4)
        context.shape(
            [CGPoint(x: rim.x + rx - 2, y: rim.y - 3), stage.pt(425, 121.5), stage.pt(426, 134), CGPoint(x: rim.x + rx, y: rim.y + 1)],
            .color(HoopsPalette.hex(0xC9561A))
        )
    }

    private func drawModernGym(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let width = stage.size.width, height = stage.size.height
        let horizon = stage.horizon, floor = stage.floor
        var random = SeededRandom(7)

        context.vertical(CGRect(x: 0, y: 0, width: width, height: height), [hex(0x131320), hex(0x24233A)])
        for court in [144.0, 285.0] {
            let x = stage.x(court)
            context.shape(
                [CGPoint(x: x - 10, y: 6), CGPoint(x: x + 10, y: 6), CGPoint(x: x + 52, y: horizon), CGPoint(x: x - 52, y: horizon)],
                .linearGradient(
                    Gradient(colors: [HoopsPalette.hex(0xFFE9B8, 0.14), HoopsPalette.hex(0xFFE9B8, 0)]),
                    startPoint: CGPoint(x: x, y: 0),
                    endPoint: CGPoint(x: x, y: horizon)
                )
            )
            context.box(x - 12, 0, 24, 4, hex(0x3B3A55), radius: 1)
            context.box(x - 8, 4, 16, 3, hex(0xFFE9B8), radius: 1.5)
        }

        let skins: [UInt32] = [0x6A4C55, 0x5B4250, 0x7A5A58]
        let shirts: [UInt32] = [0x3D376A, 0x4D3157, 0x2A4660, 0x46406F, 0x52413F]
        for (row, y) in [horizon - 105, horizon - 77, horizon - 49].enumerated() {
            context.box(0, y + 14, width, 8, hex(0x302E50))
            context.box(0, y + 14, width, 1, hex(0x4A477A))
            var x = CGFloat(8 + row * 9)
            while x < width - 6 {
                if random.next() < 0.78 {
                    let lift: CGFloat = random.pick([0, 0, 1, 3])
                    context.box(x - 6, y + 3 - lift, 12, 11 + lift, hex(random.pick(shirts)), radius: 5)
                    context.oval(CGPoint(x: x, y: y - 2 - lift), rx: 4.2, ry: 4.2, hex(random.pick(skins)))
                }
                x += 17
            }
        }
        context.box(0, 0, width, horizon, HoopsPalette.hex(0x131320, 0.18))

        context.vertical(CGRect(x: 0, y: horizon - 28, width: width, height: 28), [hex(0x285CA8), hex(0x1B427D)])
        context.box(0, horizon - 28, width, 2, hex(0x4F8FE0))
        for x in stride(from: CGFloat(46), to: width, by: 70) {
            context.box(x, horizon - 26, 1, 26, hex(0x17396C))
        }
        let banner = stage.x(287)
        context.box(banner - 50, horizon - 22, 100, 15, hex(0x122F5C), radius: 4)
        context.draw(
            Text("Notch Hoops").font(.system(size: 10, weight: .bold)).foregroundColor(hex(0xFFD34D)),
            at: CGPoint(x: banner, y: horizon - 14.5)
        )

        context.vertical(CGRect(x: 0, y: horizon, width: width, height: height - horizon), [hex(0xB9763A), hex(0xD29150)])
        let rows: [CGFloat] = [horizon, horizon + 6, horizon + 13, horizon + 22, horizon + 33, height]
        let seam = HoopsPalette.hex(0x8A5326, 0.55)
        for (top, bottom) in zip(rows, rows.dropFirst()) where top < height {
            context.box(0, top, width, 0.8, seam)
            var x = -CGFloat(random.int(0...50))
            while x < width {
                x += CGFloat(random.int(50...110))
                context.box(x, top, 0.8, bottom - top, seam)
            }
        }
        context.box(0, horizon, width, 1.2, hex(0xF3C890))
        for court in [144.0, 285.0] {
            context.oval(CGPoint(x: stage.x(court), y: horizon + 14), rx: 56, ry: 7, .white.opacity(0.1))
        }
        modernFloorMarks(context, stage, key: hex(0xA23A31), line: .white, label: hex(0x4A2710))

        let pole = stage.x(462), top = stage.y(100), board = stage.x(441)
        context.oval(CGPoint(x: pole + 3, y: floor + 4), rx: 28, ry: 4, .black.opacity(0.28))
        context.box(board, top + 3, pole - board + 2, 7, hex(0x8D93AD), radius: 2)
        context.cylinder(CGRect(x: pole - 7, y: top, width: 14, height: floor - top), edge: hex(0x62677C), shine: hex(0xB9BFD4), radius: 4)
        context.cylinder(CGRect(x: pole - 10, y: floor - 62, width: 20, height: 62), edge: hex(0x98282E), shine: hex(0xE0574C), radius: 6)
        for y in [floor - 42, floor - 22] {
            context.box(pole - 10, y, 20, 1, hex(0x7C1F26))
        }
        context.box(pole - 17, floor - 3, 34, 8, hex(0x353A52), radius: 3)

        modernBoard(context, stage)
        modernRimBack(context, stage)
    }

    private func drawModernStreet(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let width = stage.size.width, height = stage.size.height
        let horizon = stage.horizon, floor = stage.floor
        var random = SeededRandom(11)

        context.fill(
            Path(CGRect(x: 0, y: 0, width: width, height: horizon)),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: hex(0x0A0F2C), location: 0),
                    .init(color: hex(0x27225C), location: 0.55),
                    .init(color: hex(0x8A426C), location: 1),
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: horizon)
            )
        )
        for _ in 0..<70 {
            let radius: CGFloat = random.pick([0.5, 0.7, 1])
            context.oval(
                CGPoint(x: CGFloat(random.next()) * width, y: CGFloat(random.next()) * 100),
                rx: radius,
                ry: radius,
                .white.opacity(random.pick([0.3, 0.55, 0.9]))
            )
        }
        let moon = stage.pt(191, 43)
        context.drawLayer { layer in
            layer.oval(moon, rx: 16, ry: 16, hex(0xFDF0C4))
            layer.blendMode = .destinationOut
            layer.oval(CGPoint(x: moon.x + 7, y: moon.y - 6), rx: 14, ry: 14, .black)
        }

        let skylines: [(base: CGFloat, wall: UInt32, window: UInt32, low: Int, high: Int, glow: Double)] = [
            (horizon - 8, 0x2C2054, 0x8A74B4, 52, 100, 0.6),
            (horizon, 0x141033, 0xFFCF6B, 30, 76, 0.9),
        ]
        for skyline in skylines {
            var x: CGFloat = -8
            while x < width {
                let w = CGFloat(random.int(28...60)), h = CGFloat(random.int(skyline.low...skyline.high))
                context.box(x, skyline.base - h, w, h + 8, hex(skyline.wall), radius: 2)
                for wy in stride(from: skyline.base - h + 6, to: skyline.base - 6, by: 11) {
                    for wx in stride(from: x + 5, to: x + w - 6, by: 9) where random.next() < 0.2 {
                        context.box(wx, wy, 3, 4.5, HoopsPalette.hex(skyline.window, skyline.glow), radius: 0.6)
                    }
                }
                x += w + CGFloat(random.int(0...5))
            }
        }

        var links = Path()
        let fenceTop = horizon - 60
        for x in stride(from: -60.0, to: width, by: 11) {
            links.move(to: CGPoint(x: x, y: fenceTop))
            links.addLine(to: CGPoint(x: x + 58, y: fenceTop + 58))
            links.move(to: CGPoint(x: x + 58, y: fenceTop))
            links.addLine(to: CGPoint(x: x, y: fenceTop + 58))
        }
        context.stroke(links, with: .color(HoopsPalette.hex(0x8F91C4, 0.38)), lineWidth: 0.7)
        context.box(0, horizon - 63, width, 3, hex(0xA7ABCF), radius: 1.5)
        for x in stride(from: CGFloat(34), to: width, by: 112) {
            context.box(x, horizon - 63, 4, 63, hex(0x8B8FB4), radius: 2)
        }

        let lamp = stage.x(282)
        context.shape(
            [CGPoint(x: lamp + 10, y: 88), CGPoint(x: lamp + 26, y: 88), CGPoint(x: lamp + 68, y: horizon), CGPoint(x: lamp - 22, y: horizon)],
            .linearGradient(
                Gradient(colors: [HoopsPalette.hex(0xFFE6A0, 0.22), HoopsPalette.hex(0xFFE6A0, 0)]),
                startPoint: CGPoint(x: lamp, y: 88),
                endPoint: CGPoint(x: lamp, y: horizon)
            )
        )
        var lampPost = Path()
        lampPost.move(to: CGPoint(x: lamp, y: horizon))
        lampPost.addLine(to: CGPoint(x: lamp, y: 88))
        lampPost.addQuadCurve(to: CGPoint(x: lamp + 8, y: 82), control: CGPoint(x: lamp, y: 82))
        lampPost.addLine(to: CGPoint(x: lamp + 20, y: 82))
        context.stroke(lampPost, with: .color(hex(0x1D1D36)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        context.box(lamp + 12, 83, 14, 6, hex(0xFFE6A0), radius: 3)

        context.box(0, horizon - 4, width, 4, hex(0x1A1730))
        context.vertical(CGRect(x: 0, y: horizon, width: width, height: height - horizon), [hex(0x484E68), hex(0x343A50)])
        context.box(0, horizon, width, 1.2, hex(0x8A92B8))
        for _ in 0..<260 {
            context.oval(
                CGPoint(x: CGFloat(random.next()) * width, y: horizon + 4 + CGFloat(random.next()) * (height - horizon - 4)),
                rx: 0.7,
                ry: 0.7,
                HoopsPalette.hex(random.pick([0x262A3C, 0x6A7194]), 0.7)
            )
        }
        modernFloorMarks(context, stage, key: hex(0x2B6C76), line: hex(0xE8ECFF), label: hex(0xD5DAF6))

        let pole = stage.x(463), top = stage.y(96), board = stage.x(441)
        context.oval(CGPoint(x: pole + 3, y: floor + 4), rx: 25, ry: 4, .black.opacity(0.35))
        context.segment([CGPoint(x: pole, y: top + 16), CGPoint(x: board, y: top + 4)], hex(0xA4A9C4), width: 6)
        context.segment([CGPoint(x: pole, y: top + 40), CGPoint(x: board, y: stage.y(128))], hex(0xA4A9C4), width: 4)
        context.cylinder(CGRect(x: pole - 5, y: top, width: 10, height: floor - top), edge: hex(0x666C86), shine: hex(0xC8CCE6), radius: 4)
        let hazard = CGRect(x: pole - 5, y: floor - 48, width: 10, height: 46)
        context.drawLayer { layer in
            layer.clip(to: Path(roundedRect: hazard, cornerRadius: 2))
            layer.fill(Path(hazard), with: .color(hex(0x1C1A28)))
            for y in stride(from: hazard.minY - 10, to: hazard.maxY, by: 10) {
                layer.shape(
                    [CGPoint(x: hazard.minX, y: y), CGPoint(x: hazard.maxX, y: y + 10), CGPoint(x: hazard.maxX, y: y + 15), CGPoint(x: hazard.minX, y: y + 5)],
                    .color(hex(0xFFD34D))
                )
            }
        }
        context.box(pole - 13, floor - 3, 26, 8, hex(0x575C78), radius: 3)

        modernBoard(context, stage)
        modernRimBack(context, stage)
    }
}

private func rimPoints(_ stage: Stage, front: Bool) -> [CGPoint] {
    let rim = stage.rim
    let rx = rimRX * stage.scale, ry = rimRY * stage.scale
    return (0...48).map { k in
        let t = (Double(k) / 48 + (front ? 0 : 1)) * .pi
        return CGPoint(x: rim.x + rx * cos(t), y: rim.y + ry * sin(t))
    }
}

// MARK: - Moving layer

/// One animation frame: the court, then aim, ball, net, front of the rim, hint and score call.
struct NotchHoopsCourt: View {
    let engine: NotchHoopsEngine
    let drag: CGSize?
    let style: HoopsStyle
    var allowsHint = true

    var body: some View {
        Canvas { context, size in
            let stage = Stage(size: size)
            HoopsBackdrop(scene: style.scene, isPixel: style.isPixel).draw(context, stage)
            if style.isPixel {
                drawPixel(context, stage)
            } else {
                drawModern(context, stage)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Basketball court. Drag up to shoot.")
    }

    private var isGym: Bool { style.scene == .gym }

    private var showsHint: Bool {
        allowsHint && !engine.hasTakenShot && drag == nil && engine.phase == .ready
    }

    private var aimPoints: [(x: Double, y: Double)] {
        guard let drag, engine.phase == .ready else { return [] }
        let predicted = NotchHoopsEngine.predictedTrajectory(
            fromX: engine.currentLaunchX,
            dragDeltaX: Double(drag.width),
            dragDeltaY: Double(drag.height)
        )
        guard !predicted.isEmpty else { return [] }
        return [(engine.currentLaunchX, NotchHoopsEngine.launchY)] + predicted
    }

    private struct ScoreCall {
        let title: String
        let detail: String?
        let scored: Bool
        let opacity: Double
        /// 1 when the call appears, 0 once it has settled.
        let entering: Double
    }

    private var scoreCall: ScoreCall? {
        guard engine.phase != .gameOver, engine.feedbackText != nil, engine.feedbackTimer > 0 else { return nil }
        let points = engine.feedbackPoints
        let scored = points > 0
        let remaining = engine.feedbackTimer
        return ScoreCall(
            title: scored ? (engine.lastShotWasSwish ? "Swish" : "Bucket") : "Miss",
            detail: scored ? "+\(points) \(points == 1 ? "point" : "points")" : nil,
            scored: scored,
            opacity: min(1, remaining * 3),
            entering: max(0, min(1, (remaining - 0.9) * 5))
        )
    }

    private func callAnchor(_ stage: Stage) -> CGPoint {
        CGPoint(x: stage.rim.x - 44, y: stage.rim.y - 70)
    }

    private func hintAnchor(_ stage: Stage) -> CGPoint {
        let ball = stage.pt(engine.currentLaunchX, NotchHoopsEngine.launchY)
        return CGPoint(x: max(64, ball.x - 66), y: ball.y - 32)
    }

    /// Cords of the net as point pairs: the diamond weave plus the bottom edge.
    /// `stride` skips knot columns for a looser weave that still reads in pixel art.
    private func netCords(_ stage: Stage, stride step: Int = 1) -> [(CGPoint, CGPoint)] {
        func point(_ column: Int, _ row: Int) -> CGPoint {
            let knot = engine.net.knot(column: column, row: row)
            return stage.pt(knot.x, knot.y)
        }
        var cords: [(CGPoint, CGPoint)] = []
        for row in 0..<(HoopNet.rows - 1) {
            for column in Swift.stride(from: 0, to: HoopNet.columns - 1, by: step) {
                cords.append((point(column, row), point(column + step, row + 1)))
                cords.append((point(column + step, row), point(column, row + 1)))
            }
        }
        for column in Swift.stride(from: 0, to: HoopNet.columns - 1, by: step) {
            cords.append((point(column, HoopNet.rows - 1), point(column + step, HoopNet.rows - 1)))
        }
        return cords
    }

    /// The far half of the net, seen through the near one: dimmer and behind the ball.
    private func farCords(_ stage: Stage, lift: CGFloat) -> [(CGPoint, CGPoint)] {
        func point(_ column: Int, _ row: Int) -> CGPoint {
            let a = engine.net.knot(column: column, row: row)
            let b = engine.net.knot(column: column + 1, row: row)
            let p = stage.pt((a.x + b.x) / 2, (a.y + b.y) / 2)
            return CGPoint(x: p.x, y: p.y - lift * (1 - CGFloat(row) / CGFloat(HoopNet.rows - 1) * 0.5))
        }
        var cords: [(CGPoint, CGPoint)] = []
        for row in 0..<(HoopNet.rows - 1) {
            for column in 0..<(HoopNet.columns - 2) {
                cords.append((point(column, row), point(column + 1, row + 1)))
                cords.append((point(column + 1, row), point(column, row + 1)))
            }
        }
        return cords
    }

    // MARK: Pixel

    private func drawPixel(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let ink = hex(0x140C14)
        let size = Cells.size
        var cells = Cells()

        let aim = aimPoints
        if aim.count > 1 {
            var travelled: CGFloat = 0
            var previous = stage.pt(aim[0].x, aim[0].y)
            for i in 1..<aim.count {
                let a = stage.pt(aim[i - 1].x, aim[i - 1].y), b = stage.pt(aim[i].x, aim[i].y)
                for step in 1...24 {
                    let t = CGFloat(step) / 24
                    let point = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                    travelled += hypot(point.x - previous.x, point.y - previous.y)
                    previous = point
                    if travelled >= 14 {
                        travelled = 0
                        cells.rect(point.x - 3, point.y - 3, 6, 6, ink)
                        cells.rect(point.x - 1.5, point.y - 1.5, 3, 3, .white)
                    }
                }
            }
        }

        let ball = stage.pt(engine.ballX, engine.ballY)
        let radius = ballRadius * stage.scale
        let lift = max(0, stage.floor - (ball.y + radius))
        let closeness = max(0.35, 1 - lift / 220)
        cells.disc(CGPoint(x: ball.x, y: stage.floor + 1.5), rx: radius * closeness, ry: 3, .black.opacity(0.38))
        pixelBall(&cells, center: ball, radius: radius)

        for cord in netCords(stage, stride: 2) {
            let low = max(cord.0.y, cord.1.y) > stage.rim.y + 20
            cells.line(cord.0, cord.1, low ? hex(isGym ? 0xCFD4EE : 0xAAB3DE) : hex(isGym ? 0xFFFFFF : 0xF2F4FF))
        }

        let rim = stage.rim
        let rx = rimRX * stage.scale, ry = rimRY * stage.scale
        cells.arc(rim, rx: rx, ry: ry, front: true, ink, width: 4, dy: 1)
        cells.arc(rim, rx: rx, ry: ry, front: true, hex(isGym ? 0xF2702A : 0xFF6A2B), width: 3)
        cells.arc(rim, rx: rx, ry: ry, front: true, hex(isGym ? 0xFFC06A : 0xFFB066), width: 1)

        if showsHint {
            let anchor = hintAnchor(stage)
            cells.rect(anchor.x - 51, anchor.y - 18, 102, 37.5, hex(0x0D0B1D))
            cells.text("DRAG UP", center: CGPoint(x: anchor.x, y: anchor.y - 7.5), .white)
            cells.text("TO SHOOT ↗", center: CGPoint(x: anchor.x, y: anchor.y + 7.5), .white)
        }

        if let call = scoreCall {
            let anchor = callAnchor(stage)
            // Step the rise so it moves like a sprite.
            let y = anchor.y + (call.entering * 4).rounded() * 2.5
            let shadow = hex(0x140C14).opacity(call.opacity)
            let title = call.scored ? (isGym ? hex(0xFFD34D) : hex(0xA5F56F)) : HoopsPalette.pixelTitle
            cells.text(
                call.scored ? "\(call.title.uppercased())!" : call.title.uppercased(),
                center: CGPoint(x: anchor.x, y: y),
                title.opacity(call.opacity),
                scale: 2,
                shadow: shadow
            )
            if let detail = call.detail {
                cells.text(
                    detail.uppercased(),
                    center: CGPoint(x: anchor.x, y: y + 24),
                    (isGym ? Color.white : hex(0x6FE3EE)).opacity(call.opacity),
                    shadow: shadow
                )
            }
        }

        cells.draw(in: context)
    }

    private func pixelBall(_ cells: inout Cells, center: CGPoint, radius: CGFloat) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let r = Int((radius / Cells.size).rounded())
        let cx = Cells.cell(center.x), cy = Cells.cell(center.y)
        let angle = engine.ballRotation - 0.31
        let ca = cos(angle), sa = sin(angle)
        let rd = Double(r)

        for y in -r...r {
            for x in -r...r {
                let dx = Double(x), dy = Double(y)
                let distance = hypot(dx, dy)
                guard distance <= rd + 0.35 else { continue }
                let u = dx * ca + dy * sa, v = -dx * sa + dy * ca
                let light = (-dx * 0.55 - dy * 0.75) / rd
                var color = hex(light > 0.45 ? 0xFFA844 : light > -0.05 ? 0xF07C26 : light > -0.45 ? 0xCC561B : 0x963813)
                let seam = abs(u - v * v / (rd * 4.5)) < 0.6
                    || abs(v + u * u / (rd * 4.5) - 1) < 0.6
                    || abs(hypot(u + rd * 1.25, v) - rd * 0.93) < 0.55
                    || abs(hypot(u - rd * 1.3, v) - rd * 0.93) < 0.55
                if seam { color = hex(0x3A170B) }
                if hypot(dx + rd * 0.42, dy + rd * 0.5) < rd * 0.14 { color = hex(0xFFE0A8) }
                if distance > rd - 0.85 { color = hex(0x140C14) }
                cells.put(cx + x, cy + y, color)
            }
        }
    }

    // MARK: Modern

    private func drawModern(_ context: GraphicsContext, _ stage: Stage) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }

        let aim = aimPoints
        if aim.count > 1 {
            context.segment(aim.map { stage.pt($0.x, $0.y) }, .white.opacity(0.75), width: 3.4, dash: [0, 10])
        }

        let ball = stage.pt(engine.ballX, engine.ballY)
        let radius = ballRadius * stage.scale
        let lift = max(0, stage.floor - (ball.y + radius))
        let closeness = max(0.35, 1 - lift / 220)
        context.oval(CGPoint(x: ball.x, y: stage.floor + 1), rx: radius * closeness, ry: 3, .black.opacity(0.4))
        func strokeCords(_ cords: [(CGPoint, CGPoint)], _ color: Color, width: CGFloat) {
            var path = Path()
            for cord in cords {
                path.move(to: cord.0)
                path.addLine(to: cord.1)
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        strokeCords(farCords(stage, lift: 6), .white.opacity(0.28), width: 0.8)
        modernBall(context, center: ball, radius: radius)

        strokeCords(netCords(stage), hex(0xF4F4F6).opacity(0.9), width: 1)
        context.segment(rimPoints(stage, front: true), hex(isGym ? 0xF07A28 : 0xFF6A2B), width: 3.4)

        if showsHint {
            let anchor = hintAnchor(stage)
            context.box(anchor.x - 58, anchor.y - 11, 116, 22, HoopsPalette.hex(isGym ? 0x2A1C04 : 0x10122A, 0.82), radius: 11)
            context.draw(
                Text("\(Image(systemName: "arrow.up"))  Drag up to shoot")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(hex(0xF4F4F6)),
                at: anchor
            )
        }

        if let call = scoreCall {
            let anchor = callAnchor(stage)
            let y = anchor.y + call.entering * 8
            let title = call.scored ? hex(isGym ? 0xFFD34D : 0x8FF0A0) : HoopsPalette.modernOrange
            context.draw(
                Text(call.title).font(.system(size: 19, weight: .heavy)).foregroundColor(title.opacity(call.opacity)),
                at: CGPoint(x: anchor.x, y: y)
            )
            if let detail = call.detail {
                context.draw(
                    Text(detail).font(.system(size: 11, weight: .semibold)).foregroundColor(HoopsPalette.modernOrangeLight.opacity(call.opacity)),
                    at: CGPoint(x: anchor.x, y: y + 17)
                )
            }
        }
    }

    private func modernBall(_ context: GraphicsContext, center: CGPoint, radius: CGFloat) {
        let hex: (UInt32) -> Color = { HoopsPalette.hex($0) }
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let circle = Path(ellipseIn: rect)
        let light = CGPoint(x: center.x - radius * 0.32, y: center.y - radius * 0.44)

        context.fill(circle, with: .radialGradient(
            Gradient(stops: [
                .init(color: hex(0xFFB46A), location: 0),
                .init(color: hex(0xF07A28), location: 0.45),
                .init(color: hex(0xA94310), location: 1),
            ]),
            center: light,
            startRadius: 0,
            endRadius: radius * 1.7
        ))

        context.drawLayer { layer in
            layer.clip(to: circle)
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .radians(engine.ballRotation - 0.31))
            let r = radius
            var seams = Path()
            seams.move(to: CGPoint(x: -r, y: 0))
            seams.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: 0, y: r * 0.25))
            seams.move(to: CGPoint(x: 0, y: -r))
            seams.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: -r * 0.25, y: 0))
            seams.move(to: CGPoint(x: -r * 0.68, y: -r * 0.73))
            seams.addQuadCurve(to: CGPoint(x: -r * 0.68, y: r * 0.73), control: CGPoint(x: -r * 0.1, y: 0))
            seams.move(to: CGPoint(x: r * 0.7, y: -r * 0.71))
            seams.addQuadCurve(to: CGPoint(x: r * 0.7, y: r * 0.71), control: CGPoint(x: r * 0.15, y: 0))
            layer.stroke(seams, with: .color(hex(0x4A1D08)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }

        context.fill(circle, with: .radialGradient(
            Gradient(stops: [.init(color: .clear, location: 0.55), .init(color: .black.opacity(0.35), location: 1)]),
            center: light,
            startRadius: 0,
            endRadius: radius * 1.6
        ))
    }
}

/// The court as it will look in the notch, for Settings: same drawing, nothing to play.
struct NotchHoopsCourtPreview: View {
    let scene: HoopsCourtScene

    @AppStorage(SettingsKey.islandUITheme) private var islandUITheme = SettingsDefaults.islandUITheme

    /// Size of the court inside the notch panel; the preview is that drawing scaled to fit.
    private static let courtSize = CGSize(width: 652, height: 250)
    private static let engine = NotchHoopsEngine(initialLaunchX: 140)

    var body: some View {
        let isPixel = islandUITheme != IslandUITheme.modern.rawValue

        GeometryReader { proxy in
            NotchHoopsCourt(engine: Self.engine, drag: nil, style: HoopsStyle(scene: scene, isPixel: isPixel), allowsHint: false)
                .frame(width: Self.courtSize.width, height: Self.courtSize.height)
                .scaleEffect(proxy.size.width / Self.courtSize.width, anchor: .topLeading)
        }
        .aspectRatio(Self.courtSize.width / Self.courtSize.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Court preview")
    }
}
