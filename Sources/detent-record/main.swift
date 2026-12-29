#if os(macOS)
import AppKit
import ScrollCore

let usage = """
    usage: detent-record <label> [--out <folder>]
           detent-record --check

    Logs every scroll event, unchanged, to <folder>/<label>-<time>.jsonl until Ctrl-C.
    The folder is ./recordings unless you give one.
    --check only says whether recording can work on this Mac.

    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var label: String?
var folder = "recordings"
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    switch argument {
    case "--check":
        let missing = HIDEvents.missingSymbols
        print("private HID functions: \(missing.isEmpty ? "found" : "missing " + missing.joined(separator: ", "))")
        print("input monitoring: \(CGPreflightListenEventAccess() ? "allowed" : "not allowed yet")")
        exit(missing.isEmpty ? 0 : 1)
    case "--out":
        guard let value = arguments.popFirst() else { fail("--out needs a folder") }
        folder = value
    case "--help", "-h":
        print(usage, terminator: "")
        exit(0)
    default:
        guard label == nil, !argument.hasPrefix("-"), !argument.contains("/") else { fail(usage) }
        label = argument
    }
}
guard let label else { fail(usage) }

guard CGPreflightListenEventAccess() || CGRequestListenEventAccess() else {
    fail("""
        Recording needs Input Monitoring. Allow the app you ran this from, such as Terminal, in
        System Settings > Privacy & Security > Input Monitoring, then quit it, open it and run this again.
        """)
}

do {
    let recorder = try Recorder(label: label, folder: URL(fileURLWithPath: folder))
    try recorder.start()
    print("Recording to \(recorder.file.path)\nScroll now. Press Ctrl-C to stop.")

    signal(SIGINT, SIG_IGN)
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    interrupt.setEventHandler {
        do {
            try recorder.finish()
        } catch {
            fail("the recording is incomplete: \(error)")
        }
        exit(0)
    }
    interrupt.resume()
    withExtendedLifetime(interrupt) { CFRunLoopRun() }
} catch {
    fail("can't record: \(error)")
}
#else
print("detent-record needs macOS")
#endif
