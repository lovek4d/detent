import Foundation
import ScrollCore

let usage = """
    usage: detent-replay <recording.jsonl> [options]

    Runs each device's or app's vertical ticks through the curve and spring, and prints how the page
    would move. Without --power it compares the plain and the squared curve.

      --tau0 <ms>      smoothing time for a single tick (50)
      --r0 <ticks/s>   rate at which the smoothing time halves (15)
      --min-tau <ms>   shortest smoothing time (8.33)
      --power <n>      power of the rate in the curve
      --hz <n>         frames per second (120)
      --csv <file>     also write every frame to a CSV file

    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var path: String?
var csvPath: String?
var hz = 120.0
var powers = [1.0, 2.0]
var curve = ResponseCurve()

var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    func value() -> String {
        guard let value = arguments.popFirst() else { fail("\(argument) needs a value") }
        return value
    }
    func number() -> Double {
        let text = value()
        guard let number = Double(text), number.isFinite, number > 0 else {
            fail("\(argument) needs a number above 0, not \(text)")
        }
        return number
    }
    switch argument {
    case "--tau0": curve.tau0 = number() / 1000
    case "--r0": curve.r0 = number()
    case "--min-tau": curve.minTau = number() / 1000
    case "--power": powers = [number()]
    case "--hz": hz = number()
    case "--csv": csvPath = value()
    case "--help", "-h":
        print(usage, terminator: "")
        exit(0)
    default:
        guard path == nil, !argument.hasPrefix("-") else { fail("unknown option \(argument)\n\n\(usage)") }
        path = argument
    }
}
guard let path else { fail(usage) }

let lines: [RecordingLine]
do {
    lines = try Recording.decode(Data(contentsOf: URL(fileURLWithPath: path)))
} catch {
    fail("can't read \(path): \(error)")
}

let devices = Dictionary(lines.compactMap(\.device).map { ($0.senderID, $0) }, uniquingKeysWith: { $1 })
let apps = Dictionary(lines.compactMap(\.app).map { ($0.pid, $0) }, uniquingKeysWith: { $1 })
let events = lines.compactMap(\.event).filter { $0.pointDelta[0] != 0 }
var csv = "device,power,time,position,target,pixels,tau,ticks_per_second\n"

func column(_ value: Double, _ digits: Int = 1) -> String {
    let text = String(format: "%.\(digits)f", value)
    return String(repeating: " ", count: max(0, 11 - text.count)) + text
}

func source(of event: EventRecord) -> String {
    if let sender = event.senderID { return devices[sender]?.product ?? "device \(sender)" }
    return apps[event.sourcePID]?.name ?? "process \(event.sourcePID)"
}

for (name, events) in Dictionary(grouping: events, by: source).sorted(by: { $0.value.count > $1.value.count }) {
    // Arrival time, until recordings show which unit the event's own timestamp is in.
    let ticks = events.map { Tick(time: Double($0.receivedNanos) / 1e9, delta: $0.pointDelta[0]) }
    let continuous = events.filter(\.isContinuous).count
    print("\(name): \(ticks.count) ticks, \(continuous) continuous, "
        + "\(Int(ticks.reduce(0) { $0 + $1.delta })) px")
    print("  power  max rate/s min tau ms max lag px  stop px    stop ms")
    for power in powers {
        curve.power = power
        let replay = Replay(ticks: ticks, curve: curve, framesPerSecond: hz)
        print("  " + String(format: "%-4.1f", power) + column(replay.fastestRate)
            + column(replay.shortestTau * 1000) + column(replay.largestLag)
            + column(replay.distanceAfterLastTick) + column(replay.timeToStop * 1000, 0))
        if csvPath != nil {
            let label = name.replacingOccurrences(of: "\"", with: "\"\"")
            for frame in replay.frames {
                csv += "\"\(label)\",\(power),\(frame.time),\(frame.position),\(frame.target),"
                    + "\(frame.pixels),\(frame.tau),\(frame.ticksPerSecond)\n"
            }
        }
    }
}

if let csvPath {
    do {
        try csv.write(toFile: csvPath, atomically: true, encoding: .utf8)
    } catch {
        fail("can't write \(csvPath): \(error)")
    }
}
