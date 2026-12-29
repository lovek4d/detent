import XCTest
@testable import ScrollCore

/// Repeatable random numbers, so a failure can be run again.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func evenTicks(rate: Double, count: Int, delta: Double = 10, from start: Double = 0) -> [Tick] {
    (0..<count).map { Tick(time: start + Double($0) / rate, delta: delta) }
}

func randomTicks(seed: UInt64, count: Int = 200) -> [Tick] {
    var random = SeededGenerator(state: seed)
    var time = 0.0
    return (0..<count).map { _ in
        // From 1 ms, a fast free spin, to 1 s, on a log scale.
        time += pow(10, Double.random(in: -3...0, using: &random))
        return Tick(time: time, delta: Double.random(in: 0.05...80, using: &random))
    }
}

final class ResponseCurveTests: XCTestCase {
    let curve = ResponseCurve()

    func testStartingConstants() {
        XCTAssertEqual(curve.tau(rate: 0), 0.050, accuracy: 1e-12)
        XCTAssertEqual(curve.tau(rate: 15), 0.025, accuracy: 1e-12)
        XCTAssertEqual(curve.tau(rate: 1000), 1.0 / 120, accuracy: 1e-12)
    }

    func testTauNeverRisesWithRate() {
        for power in [1.0, 2.0] {
            let curve = ResponseCurve(power: power)
            let taus = stride(from: 0.0, through: 500, by: 0.5).map { curve.tau(rate: $0) }
            XCTAssertEqual(taus, taus.sorted(by: >))
        }
    }

    func testSquaredCurveIsShorterAboveTheHalfwayRate() {
        let squared = ResponseCurve(power: 2)
        XCTAssertEqual(squared.tau(rate: 15), curve.tau(rate: 15), accuracy: 1e-12)
        XCTAssertLessThan(squared.tau(rate: 30), curve.tau(rate: 30))
        XCTAssertGreaterThan(squared.tau(rate: 7), curve.tau(rate: 7))
    }
}

final class TickRateTests: XCTestCase {
    func testFirstTickHasNoRate() {
        var rate = TickRate()
        rate.tick(at: 5, weight: 0.5)
        XCTAssertEqual(rate.ticksPerSecond, 0)
    }

    func testEvenTicksGiveTheirRate() {
        var rate = TickRate()
        for tick in evenTicks(rate: 40, count: 10) { rate.tick(at: tick.time, weight: 0.5) }
        XCTAssertEqual(rate.ticksPerSecond, 40, accuracy: 1e-6)
    }

    /// From Love's recording of a Logitech wheel through Options+: 0.1 ms apart, in a slow scroll.
    func testTicksThatArriveTogetherAreNotABurst() {
        var rate = TickRate()
        var time = 0.0
        for interval in [0, 0.0205, 0.0302, 0.0001, 0.0297, 0.0225] {
            time += interval
            rate.tick(at: time, weight: 0.5)
            XCTAssertLessThan(rate.ticksPerSecond, 50)
        }
    }

    func testAStreamFasterThanTheShortestIntervalStillReadsAsFast() {
        var rate = TickRate()
        for tick in evenTicks(rate: 4000, count: 100) { rate.tick(at: tick.time, weight: 0.5) }
        XCTAssertGreaterThan(rate.ticksPerSecond, 700)
    }

    func testTicksAtOneTimeKeepTheRateFinite() {
        var rate = TickRate()
        for time in [1.0, 1.0, 1.1, 1.1, 1.05] { rate.tick(at: time, weight: 0.5) }
        XCTAssertEqual(rate.ticksPerSecond, 10, accuracy: 1e-6)
    }
}

final class SpringTests: XCTestCase {
    func testOneLongStepEqualsManyShortOnes() {
        let start = Spring(position: 3, velocity: -200, target: 100)
        let once = start.advanced(by: 0.1, tau: 0.03)
        let many = (0..<1000).reduce(start) { spring, _ in spring.advanced(by: 0.0001, tau: 0.03) }
        XCTAssertEqual(once.position, many.position, accuracy: 1e-9)
        XCTAssertEqual(once.velocity, many.velocity, accuracy: 1e-7)
    }

    func testVelocityIsTheSlopeOfPosition() {
        let start = Spring(position: 0, velocity: 50, target: 100)
        let h = 1e-6
        let slope = (start.advanced(by: 0.02 + h, tau: 0.03).position
            - start.advanced(by: 0.02 - h, tau: 0.03).position) / (2 * h)
        XCTAssertEqual(start.advanced(by: 0.02, tau: 0.03).velocity, slope, accuracy: 1e-3)
    }

    /// The brief's figure to tune first: 95% of a single tick takes about 4.74 tau.
    func testTimeToCoverASingleTick() {
        let start = Spring(target: 1)
        XCTAssertLessThan(start.advanced(by: 0.236, tau: 0.05).position, 0.95)
        XCTAssertGreaterThan(start.advanced(by: 0.238, tau: 0.05).position, 0.95)
    }
}

final class GlideTests: XCTestCase {
    func testTicksTravelTheSumOfTheirDeltas() {
        for seed in 0..<50 as Range<UInt64> {
            let ticks = randomTicks(seed: seed)
            let sum = ticks.reduce(0) { $0 + $1.delta }
            for hz in [60.0, 120.0] {
                let replay = Replay(ticks: ticks, curve: ResponseCurve(), framesPerSecond: hz)
                XCTAssertEqual(replay.frames.last!.position, sum, accuracy: 1e-6)
                let pixels = replay.frames.reduce(0) { $0 + $1.pixels }
                XCTAssertEqual(Double(pixels), sum, accuracy: 0.5 + 1e-6)
            }
        }
    }

    func testSamePathAt60And120Hz() {
        for seed in 0..<50 as Range<UInt64> {
            let ticks = randomTicks(seed: seed)
            let slow = Replay(ticks: ticks, curve: ResponseCurve(), framesPerSecond: 60).frames
            let fast = Replay(ticks: ticks, curve: ResponseCurve(), framesPerSecond: 120).frames
            for (index, frame) in slow.enumerated() where index * 2 < fast.count {
                XCTAssertEqual(frame.time, fast[index * 2].time, accuracy: 1e-9)
                XCTAssertEqual(frame.position, fast[index * 2].position, accuracy: 1e-9)
            }
        }
    }

    func testNeverMovesBackwardsWithoutAReversal() {
        for power in [1.0, 2.0] {
            for seed in 0..<50 as Range<UInt64> {
                let replay = Replay(
                    ticks: randomTicks(seed: seed), curve: ResponseCurve(power: power), framesPerSecond: 500)
                XCTAssertFalse(replay.frames.contains { $0.pixels < 0 }, "power \(power), seed \(seed)")
            }
        }
    }

    /// A fast spin, then a slow tick before it settles: tau alone would rise and overshoot.
    func testSlowTickAfterAFastSpinDoesNotOvershoot() {
        var glide = Glide(curve: ResponseCurve(intervalWeight: 1))
        for tick in evenTicks(rate: 200, count: 100, delta: 40) { glide.tick(tick.delta, at: tick.time) }
        let last = 99.0 / 200
        let before = glide.tau
        glide.tick(0.1, at: last + 0.04)
        XCTAssertGreaterThanOrEqual(glide.tau, before)
        for step in 0..<1000 {
            XCTAssertLessThanOrEqual(glide.position(at: last + 0.04 + Double(step) / 1000), glide.target)
        }
    }

    func testReversalStartsFromTheNewTick() {
        var glide = Glide()
        for tick in evenTicks(rate: 50, count: 20) { glide.tick(tick.delta, at: tick.time) }
        let time = 19.0 / 50 + 0.005
        let turn = glide.position(at: time)
        XCTAssertLessThan(turn, glide.target)

        glide.tick(-10, at: time)
        XCTAssertEqual(glide.target, turn - 10, accuracy: 1e-9)
        XCTAssertEqual(glide.tau, 0.050, accuracy: 1e-12)
        XCTAssertLessThan(glide.position(at: time + 0.01), turn)
    }

    func testCancelStopsWhereItIs() {
        var glide = Glide()
        glide.tick(100, at: 0)
        let stopped = glide.position(at: 0.03)
        glide.cancel(at: 0.03)
        XCTAssertTrue(glide.isSettled(at: 0.03))
        XCTAssertEqual(glide.position(at: 1), stopped, accuracy: 1e-9)
    }

    func testTauHoldsWhenTicksStopAndResetsOnceSettled() {
        var glide = Glide()
        let ticks = evenTicks(rate: 100, count: 50)
        for tick in ticks { glide.tick(tick.delta, at: tick.time) }
        XCTAssertEqual(glide.tau, 1.0 / 120, accuracy: 1e-12)
        let last = ticks.last!.time
        XCTAssertLessThan(glide.target - glide.position(at: last + 0.05), 1)

        XCTAssertTrue(glide.isSettled(at: last + 1))
        glide.tick(10, at: last + 1)
        XCTAssertEqual(glide.tau, 0.050, accuracy: 1e-12)
    }

    /// The lag of a steady scroll is 2 * velocity * tau.
    func testSteadyLag() {
        var glide = Glide()
        let ticks = evenTicks(rate: 500, count: 1000, delta: 2)
        for tick in ticks { glide.tick(tick.delta, at: tick.time) }
        let lag = glide.target - glide.position(at: ticks.last!.time)
        XCTAssertEqual(lag, 2 * 1000 * glide.tau, accuracy: 2)
    }

    /// A high-resolution wheel sends deltas under a pixel, and still has to speed up.
    func testSmallDeltasAreSeenToSpeedUp() {
        var glide = Glide()
        for tick in evenTicks(rate: 100, count: 50, delta: 0.25) { glide.tick(tick.delta, at: tick.time) }
        XCTAssertEqual(glide.ticksPerSecond, 100, accuracy: 1e-6)
    }

    /// A tick can reach us after a frame that was drawn for a later time.
    func testLateTickKeepsItsDistance() {
        var glide = Glide()
        glide.tick(10, at: 1.000)
        glide.tick(10, at: 0.999)
        XCTAssertEqual(glide.position(at: 3), 20, accuracy: 1e-9)
    }
}

final class RecordingTests: XCTestCase {
    func testLinesSurviveARoundTrip() throws {
        var device = DeviceRecord(senderID: .max)
        device.product = "Wheel / Mouse"
        let event = EventRecord(
            receivedNanos: 123_456_789_012_345, eventTime: 42, senderID: .max, sourcePID: 0,
            isContinuous: false, lineDelta: [1, 0], fixedDelta: [0.1, 0], pointDelta: [1, 0],
            hidDelta: nil, scrollPhase: 0, momentumPhase: 0)
        let lines = [
            RecordingLine(device: device),
            RecordingLine(app: AppRecord(pid: 9, name: "Scroller")),
            RecordingLine(event: event),
        ]
        let data = try lines.reduce(Data()) { try $0 + Recording.encode($1) }
        XCTAssertEqual(try Recording.decode(data), lines)
    }
}
