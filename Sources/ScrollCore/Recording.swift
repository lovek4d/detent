import Foundation

/// A recording is JSON Lines: one session line, then each device or app once, before its
/// first event, and each event as it arrived.
public struct RecordingLine: Codable, Sendable, Equatable {
    public var session: SessionRecord?
    public var device: DeviceRecord?
    public var app: AppRecord?
    public var event: EventRecord?

    public init(
        session: SessionRecord? = nil, device: DeviceRecord? = nil,
        app: AppRecord? = nil, event: EventRecord? = nil
    ) {
        self.session = session
        self.device = device
        self.app = app
        self.event = event
    }
}

public struct SessionRecord: Codable, Sendable, Equatable {
    public var label: String
    public var system: String
    public var naturalScrolling: Bool?
    /// Nanoseconds per mach tick, as a fraction. It tells which unit `eventTime` is in.
    public var timebaseNumerator: UInt32
    public var timebaseDenominator: UInt32

    public init(
        label: String, system: String, naturalScrolling: Bool?,
        timebaseNumerator: UInt32, timebaseDenominator: UInt32
    ) {
        self.label = label
        self.system = system
        self.naturalScrolling = naturalScrolling
        self.timebaseNumerator = timebaseNumerator
        self.timebaseDenominator = timebaseDenominator
    }
}

public struct DeviceRecord: Codable, Sendable, Equatable {
    public var senderID: UInt64
    public var product: String?
    public var vendorID: Int?
    public var productID: Int?
    public var transport: String?
    /// Whether there is a serial number. The number itself stays out of recordings,
    /// since they may be shared.
    public var hasSerial = false
    public var scrollAccelerationType: String?
    /// 16.16 fixed point, as IOKit gives it.
    public var scrollResolution: Int?
    public var serviceClass: String?
    public var parentClass: String?

    public init(senderID: UInt64) { self.senderID = senderID }
}

/// An app that made scroll events of its own.
public struct AppRecord: Codable, Sendable, Equatable {
    public var pid: Int64
    /// Its executable's name, without the path, which can hold a user name.
    public var name: String?

    public init(pid: Int64, name: String?) {
        self.pid = pid
        self.name = name
    }
}

/// Every axis pair is vertical (axis 1), then horizontal (axis 2).
public struct EventRecord: Codable, Sendable, Equatable {
    /// When the tap got the event, in nanoseconds of uptime.
    public var receivedNanos: UInt64
    /// The event's own timestamp, unconverted.
    public var eventTime: UInt64
    /// Nil when the event carries no HID event, as with one an app made.
    public var senderID: UInt64?
    /// The process that made the event, 0 for hardware.
    public var sourcePID: Int64
    public var isContinuous: Bool
    public var lineDelta: [Int64]
    public var fixedDelta: [Double]
    public var pointDelta: [Double]
    /// The HID event's own scroll values.
    public var hidDelta: [Double]?
    public var scrollPhase: Int64
    public var momentumPhase: Int64

    public init(
        receivedNanos: UInt64, eventTime: UInt64, senderID: UInt64?, sourcePID: Int64,
        isContinuous: Bool, lineDelta: [Int64], fixedDelta: [Double], pointDelta: [Double],
        hidDelta: [Double]?, scrollPhase: Int64, momentumPhase: Int64
    ) {
        self.receivedNanos = receivedNanos
        self.eventTime = eventTime
        self.senderID = senderID
        self.sourcePID = sourcePID
        self.isContinuous = isContinuous
        self.lineDelta = lineDelta
        self.fixedDelta = fixedDelta
        self.pointDelta = pointDelta
        self.hidDelta = hidDelta
        self.scrollPhase = scrollPhase
        self.momentumPhase = momentumPhase
    }
}

public enum Recording {
    public static func encode(_ line: RecordingLine) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(line) + Data("\n".utf8)
    }

    public static func decode(_ data: Data) throws -> [RecordingLine] {
        let decoder = JSONDecoder()
        return try data.split(separator: UInt8(ascii: "\n")).map {
            try decoder.decode(RecordingLine.self, from: $0)
        }
    }
}
