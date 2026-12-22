import Foundation

/// Cord simulation of the basketball net: a grid of knots hung from the rim, in court units.
/// The ball pushes the knots, the net never pushes back, so shooting physics is unaffected.
public struct HoopNet: Sendable {
    public struct Knot: Equatable, Sendable {
        public var x: Double
        public var y: Double
    }

    public static let columns = 7
    public static let rows = 5

    private static let topHalfWidth = 22.0
    private static let bottomHalfWidth = 14.0
    private static let drop = 34.0
    /// Farthest a knot may travel from where it hangs, so the net can never tear away or vanish.
    static let maxStretch = 15.0

    private var positions: [Knot]
    private var previous: [Knot]
    public private(set) var isSettled = true

    public init() {
        var knots: [Knot] = []
        knots.reserveCapacity(Self.columns * Self.rows)
        for row in 0..<Self.rows {
            for column in 0..<Self.columns {
                knots.append(Self.rest(column, row))
            }
        }
        positions = knots
        previous = knots
    }

    public func knot(column: Int, row: Int) -> Knot {
        positions[row * Self.columns + column]
    }

    /// Where a knot hangs when nothing touches it. The top row follows the front of the rim.
    public static func rest(_ column: Int, _ row: Int) -> Knot {
        let across = Double(column) / Double(columns - 1) * 2 - 1
        let down = Double(row) / Double(rows - 1)
        let halfWidth = topHalfWidth + (bottomHalfWidth - topHalfWidth) * down
        let rimCurve = 5.0 * (1 - across * across).squareRoot() * (1 - down * 0.4)
        return Knot(
            x: NotchHoopsEngine.rimCenterX + across * halfWidth,
            y: NotchHoopsEngine.rimY + 1 + rimCurve + drop * down
        )
    }

    /// A jolt through the cords, for a ball that rattles the rim or drops through.
    mutating func jolt(x: Double, y: Double) {
        for row in 1..<Self.rows {
            let weight = Double(row) / Double(Self.rows - 1)
            for column in 0..<Self.columns {
                let i = row * Self.columns + column
                previous[i].x -= x * weight
                previous[i].y -= y * weight
            }
        }
        isSettled = false
    }

    /// Advances the cords by `dt` seconds. `ball` is the ball's centre and velocity while in flight.
    mutating func step(dt: Double, ball: (x: Double, y: Double, vy: Double)?) {
        let ball = ball.flatMap { Self.canTouch(x: $0.x, y: $0.y) ? $0 : nil }
        guard !isSettled || ball != nil else { return }
        isSettled = false

        // Fixed sub-steps keep the cords equally springy at any frame rate.
        let steps = max(1, Int((dt * 120).rounded()))
        for _ in 0..<steps {
            relax(ball: ball)
        }
        if ball == nil { settleIfStill() }
    }

    private static func canTouch(x: Double, y: Double) -> Bool {
        let reach = NotchHoopsEngine.ballRadius + topHalfWidth
        return abs(x - NotchHoopsEngine.rimCenterX) < reach
            && y > NotchHoopsEngine.rimY - NotchHoopsEngine.ballRadius
            && y < NotchHoopsEngine.rimY + drop + NotchHoopsEngine.ballRadius + maxStretch
    }

    private mutating func relax(ball: (x: Double, y: Double, vy: Double)?) {
        let columns = Self.columns

        // Momentum, damping and weight for everything below the rim.
        for i in columns..<positions.count {
            let now = positions[i]
            positions[i].x += (now.x - previous[i].x) * 0.93
            positions[i].y += (now.y - previous[i].y) * 0.93 + 0.02
            previous[i] = now
        }

        if let ball {
            let reach = NotchHoopsEngine.ballRadius + 1.5
            for i in columns..<positions.count {
                let dx = positions[i].x - ball.x
                let dy = positions[i].y - ball.y
                let distance = (dx * dx + dy * dy).squareRoot()
                guard distance < reach else { continue }
                let push = (reach - distance) * 0.5 / max(distance, 0.001)
                positions[i].x += dx * push
                positions[i].y += dy * push
                // Friction: a ball dropping through drags the cords down with it.
                positions[i].y += max(0, ball.vy) * 0.0032
            }
        }

        for _ in 0..<3 {
            for row in 0..<(Self.rows - 1) {
                for column in 0..<columns {
                    let here = row * columns + column
                    let below = here + columns
                    link(here, below, column, row, column, row + 1, stiffness: 0.18)
                    if column > 0 { link(here, below - 1, column, row, column - 1, row + 1, stiffness: 0.35) }
                    if column < columns - 1 { link(here, below + 1, column, row, column + 1, row + 1, stiffness: 0.35) }
                }
            }
            for column in 0..<(columns - 1) {
                let last = Self.rows - 1
                link(last * columns + column, last * columns + column + 1, column, last, column + 1, last, stiffness: 0.3)
            }
        }

        // The net keeps its woven shape: every knot is drawn back to where it hangs.
        for row in 1..<Self.rows {
            for column in 0..<columns {
                let i = row * columns + column
                let home = Self.rest(column, row)
                positions[i].x += (home.x - positions[i].x) * 0.055
                positions[i].y += (home.y - positions[i].y) * 0.055
                let dx = positions[i].x - home.x
                let dy = positions[i].y - home.y
                let stretch = (dx * dx + dy * dy).squareRoot()
                if stretch > Self.maxStretch {
                    positions[i].x = home.x + dx / stretch * Self.maxStretch
                    positions[i].y = home.y + dy / stretch * Self.maxStretch
                }
            }
        }
    }

    /// Pulls two knots toward their resting distance. The rim row is pinned.
    private mutating func link(
        _ a: Int, _ b: Int,
        _ aColumn: Int, _ aRow: Int,
        _ bColumn: Int, _ bRow: Int,
        stiffness: Double
    ) {
        let restA = Self.rest(aColumn, aRow)
        let restB = Self.rest(bColumn, bRow)
        let length = hypot(restB.x - restA.x, restB.y - restA.y)
        let dx = positions[b].x - positions[a].x
        let dy = positions[b].y - positions[a].y
        let distance = max(0.001, (dx * dx + dy * dy).squareRoot())
        let correction = (distance - length) / distance * stiffness * 0.5
        let aFree = aRow > 0
        if aFree {
            positions[a].x += dx * correction
            positions[a].y += dy * correction
        }
        let share = aFree ? 1.0 : 2.0
        positions[b].x -= dx * correction * share
        positions[b].y -= dy * correction * share
    }

    /// Stops ticking once the cords barely move. Weight keeps them a hair below rest.
    private mutating func settleIfStill() {
        for i in positions.indices {
            guard abs(positions[i].x - previous[i].x) < 0.02, abs(positions[i].y - previous[i].y) < 0.02 else { return }
        }
        self = HoopNet()
    }
}
