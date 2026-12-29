import Foundation

/// Tick rate in, smoothing time out. Every tunable number of the feel is here.
public struct ResponseCurve: Sendable, Equatable {
    /// Smoothing time for a single tick, in seconds.
    public var tau0: Double
    /// Rate at which the smoothing time halves, in ticks per second.
    public var r0: Double
    /// The smoothing time never goes below this, in seconds.
    public var minTau: Double
    /// 1 is the plain curve. 2 falls off faster above `r0` and slower below it.
    public var power: Double
    /// How much the newest interval counts in the smoothed interval, 0 to 1.
    public var intervalWeight: Double

    public init(
        tau0: Double = 0.050,
        r0: Double = 15,
        minTau: Double = 1.0 / 120,
        power: Double = 1,
        intervalWeight: Double = 0.5
    ) {
        self.tau0 = tau0
        self.r0 = r0
        self.minTau = minTau
        self.power = power
        self.intervalWeight = intervalWeight
    }

    public func tau(rate: Double) -> Double {
        max(tau0 / (1 + pow(rate / r0, power)), minTau)
    }
}

/// Estimates ticks per second. It averages intervals, not rates, so events that arrive
/// in bunches, as over Bluetooth, don't read as a burst of speed.
public struct TickRate: Sendable, Equatable {
    /// Ticks closer than this, in seconds, reached us together, as when a late Bluetooth
    /// report arrives with the next one. The gap says nothing about the wheel.
    static let shortestInterval = 0.001

    private var lastTick: Double?
    private var smoothedInterval: Double?

    public init() {}

    /// 0 until there are two ticks to measure between.
    public var ticksPerSecond: Double { smoothedInterval.map { 1 / $0 } ?? 0 }

    public mutating func tick(at time: Double, weight: Double) {
        guard let last = lastTick else {
            lastTick = time
            return
        }
        // `lastTick` stays at the first of a bunch, so a real stream this fast still measures.
        let interval = time - last
        guard interval >= Self.shortestInterval else { return }
        lastTick = time
        smoothedInterval = smoothedInterval.map { $0 + weight * (interval - $0) } ?? interval
    }

    public mutating func reset() { self = TickRate() }
}
