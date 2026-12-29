import Foundation

/// A critically damped spring in closed form, so one long step equals many short ones.
public struct Spring: Sendable, Equatable {
    public var position: Double
    public var velocity: Double
    public var target: Double

    public init(position: Double = 0, velocity: Double = 0, target: Double = 0) {
        self.position = position
        self.velocity = velocity
        self.target = target
    }

    public var remaining: Double { target - position }

    public func advanced(by dt: Double, tau: Double) -> Spring {
        let w = 1 / tau
        let e = position - target
        let c = velocity + w * e
        let decay = exp(-w * dt)
        return Spring(
            position: target + (e + c * dt) * decay,
            velocity: (velocity - w * c * dt) * decay,
            target: target
        )
    }

    /// The longest tau that can't carry the spring past its target. Raising tau while
    /// moving fast would otherwise overshoot, which scrolls the page backwards.
    public var longestTauWithoutOvershoot: Double {
        velocity * remaining > 0 ? remaining / velocity : .infinity
    }
}
