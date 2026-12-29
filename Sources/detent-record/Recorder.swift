#if os(macOS)
import AppKit
import ScrollCore

/// A listen-only tap that writes what it sees and changes nothing.
final class Recorder {
    struct TapRefused: Error {}

    let file: URL
    private let handle: FileHandle
    private var tap: CFMachPort?
    private var devices: [UInt64: DeviceRecord] = [:]
    private var apps: [Int64: AppRecord] = [:]
    private var eventCount = 0
    private var appEventCount = 0
    private var timesDisabled = 0
    private var failure: Error?

    init(label: String, folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        file = folder.appendingPathComponent("\(label)-\(format.string(from: Date())).jsonl")
        try Data().write(to: file, options: .withoutOverwriting)
        handle = try FileHandle(forWritingTo: file)

        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool
        write(RecordingLine(session: SessionRecord(
            label: label,
            system: ProcessInfo.processInfo.operatingSystemVersionString,
            naturalScrolling: natural,
            timebaseNumerator: timebase.numer,
            timebaseDenominator: timebase.denom
        )))
    }

    func start() throws {
        let callback: CGEventTapCallBack = { _, type, event, context in
            Unmanaged<Recorder>.fromOpaque(context!).takeUnretainedValue().receive(type, event)
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: 1 << CGEventMask(CGEventType.scrollWheel.rawValue),
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { throw TapRefused() }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    func finish() throws {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let failure { throw failure }
        try handle.close()
        print("\n\(eventCount) events from \(devices.count) devices in \(file.path)")
        for device in devices.values {
            print("  \(device.product ?? "unnamed"), \(device.scrollAccelerationType ?? "no scroll acceleration type")")
        }
        if appEventCount > 0 {
            print("\(appEventCount) of the events came from an app, not from the mouse itself")
        }
        if timesDisabled > 0 {
            print("macOS switched the tap off \(timesDisabled) times, so some events may be missing")
        }
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            timesDisabled += 1
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard type == .scrollWheel else { return }

        let received = DispatchTime.now().uptimeNanoseconds
        let hid = HIDEvents.read(event)
        if let sender = hid?.senderID, devices[sender] == nil {
            let device = DeviceRecord.lookUp(senderID: sender)
            devices[sender] = device
            write(RecordingLine(device: device))
        }

        let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
        if sourcePID != 0 {
            appEventCount += 1
            if apps[sourcePID] == nil {
                let app = AppRecord(pid: sourcePID, name: executableName(sourcePID))
                apps[sourcePID] = app
                write(RecordingLine(app: app))
                print("""
                    Warning: \(app.name ?? "process \(sourcePID)") is making scroll events, so this is not \
                    raw mouse input. Quit it and record again.
                    """)
            }
        }

        write(RecordingLine(event: EventRecord(
            receivedNanos: received,
            eventTime: event.timestamp,
            senderID: hid?.senderID,
            sourcePID: sourcePID,
            isContinuous: event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
            lineDelta: [
                event.getIntegerValueField(.scrollWheelEventDeltaAxis1),
                event.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            ],
            // The double form of a fixed-point field is already converted from 16.16.
            fixedDelta: [
                event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
                event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            ],
            pointDelta: [
                event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1),
                event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2),
            ],
            hidDelta: hid?.scroll,
            scrollPhase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
            momentumPhase: event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        )))
        eventCount += 1
    }

    private func executableName(_ pid: Int64) -> String? {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid_t(pid), &path, UInt32(path.count)) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: path)).lastPathComponent
    }

    private func write(_ line: RecordingLine) {
        guard failure == nil else { return }
        do {
            try handle.write(contentsOf: Recording.encode(line))
        } catch {
            failure = error
        }
    }
}
#endif
