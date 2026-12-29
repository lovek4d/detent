import Foundation

public struct Tick: Sendable, Equatable {
    public var time: Double
    public var delta: Double

    public init(time: Double, delta: Double) {
        self.time = time
        self.delta = delta
    }
}

/// Runs ticks through a glide as a display would, and measures the result.
public struct Replay: Sendable {
    public struct Frame: Sendable {
        public var time: Double
        public var position: Double
        public var target: Double
        public var pixels: Int
        public var tau: Double
        public var ticksPerSecond: Double
    }

    public private(set) var frames: [Frame] = []
    public private(set) var fastestRate = 0.0
    public private(set) var shortestTau = Double.infinity
    /// The furthest the page trails the wheel, in pixels.
    public private(set) var largestLag = 0.0
    /// From the last tick until the page is within a pixel of its target, in seconds.
    public private(set) var timeToStop = 0.0
    /// How far the page moves after the last tick, in pixels.
    public private(set) var distanceAfterLastTick = 0.0

    public init(ticks: [Tick], curve: ResponseCurve, framesPerSecond: Double) {
        guard let first = ticks.first, let last = ticks.last else { return }
        var glide = Glide(curve: curve)
        var output = PixelOutput()
        var next = 0
        var frame = 0

        while true {
            let time = first.time + Double(frame) / framesPerSecond
            while next < ticks.count, ticks[next].time <= time {
                glide.tick(ticks[next].delta, at: ticks[next].time)
                next += 1
                fastestRate = max(fastestRate, glide.ticksPerSecond)
                shortestTau = min(shortestTau, glide.tau)
                if next == ticks.count {
                    distanceAfterLastTick = abs(glide.target - glide.position(at: last.time))
                }
            }
            let position = glide.position(at: time)
            largestLag = max(largestLag, abs(glide.target - position))
            if next == ticks.count, abs(glide.target - position) >= 1 {
                timeToStop = time + 1 / framesPerSecond - last.time
            }
            frames.append(Frame(
                time: time - first.time, position: position, target: glide.target,
                pixels: output.delta(to: position), tau: glide.tau,
                ticksPerSecond: glide.ticksPerSecond
            ))
            if next == ticks.count, glide.isSettled(at: time) { break }
            frame += 1
        }
    }
}
