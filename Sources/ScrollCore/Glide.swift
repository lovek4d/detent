import Foundation

/// One axis of smooth scrolling: ticks in, position over time out.
///
/// Only a tick or a cancel changes a glide. A frame just asks where the glide is at its
/// own time, so the refresh rate can't change the path.
///
/// Times are seconds on one clock. Positions are pixels, counted from the first tick ever,
/// so whatever a rounding leaves over carries into the next glide.
public struct Glide: Sendable {
    /// Closer than this to the target, in pixels, the glide has arrived. It is far below
    /// a pixel because arriving also resets the tick rate: at half a pixel, a wheel that
    /// sends small deltas would arrive between ticks and never be seen to speed up.
    static let settledDistance = 0.01

    public var curve: ResponseCurve
    public private(set) var tau: Double
    private var spring = Spring()
    private var since = 0.0
    private var rate = TickRate()

    public init(curve: ResponseCurve = ResponseCurve()) {
        self.curve = curve
        tau = curve.tau0
    }

    public var target: Double { spring.target }
    public var ticksPerSecond: Double { rate.ticksPerSecond }

    public mutating func tick(_ delta: Double, at time: Double) {
        guard delta != 0 else { return }
        move(to: time)

        if spring.remaining == 0 {
            rate.reset()
        } else if spring.remaining * delta < 0 {
            // A reversal drops what is left of the old direction.
            stop()
        }

        spring.target += delta
        rate.tick(at: time, weight: curve.intervalWeight)
        tau = min(curve.tau(rate: rate.ticksPerSecond), spring.longestTauWithoutOvershoot)
    }

    /// Stops where it is, such as on a click.
    public mutating func cancel(at time: Double) {
        move(to: time)
        stop()
    }

    public func position(at time: Double) -> Double { state(at: time).position }

    public func isSettled(at time: Double) -> Bool { state(at: time).remaining == 0 }

    private func state(at time: Double) -> Spring {
        let now = spring.advanced(by: max(time - since, 0), tau: tau)
        guard abs(now.remaining) < Self.settledDistance else { return now }
        return Spring(position: now.target, velocity: 0, target: now.target)
    }

    private mutating func move(to time: Double) {
        spring = state(at: time)
        since = max(since, time)
    }

    private mutating func stop() {
        spring = Spring(position: spring.position, velocity: 0, target: spring.position)
        rate.reset()
    }
}

/// Turns positions into whole-pixel deltas without losing the fractions between frames.
public struct PixelOutput: Sendable {
    private var sent = 0.0

    public init() {}

    public mutating func delta(to position: Double) -> Int {
        let whole = position.rounded()
        defer { sent = whole }
        return Int(whole - sent)
    }
}
