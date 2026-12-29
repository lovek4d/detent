#if os(macOS)
import AppKit
import IOKit
import ScrollCore

/// The private calls that tie a scroll event to its device. They are looked up as the
/// program runs, so a macOS without them gives recordings with no device, not a crash.
enum HIDEvents {
    private typealias CopyHIDEvent = @convention(c) (UnsafeRawPointer) -> UnsafeMutableRawPointer?
    private typealias GetSenderID = @convention(c) (UnsafeRawPointer) -> UInt64
    private typealias GetFloatValue = @convention(c) (UnsafeRawPointer, UInt32) -> Double

    private static let copyHIDEvent = symbol("CGEventCopyIOHIDEvent", as: CopyHIDEvent.self)
    private static let getSenderID = symbol("IOHIDEventGetSenderID", as: GetSenderID.self)
    private static let getFloatValue = symbol("IOHIDEventGetFloatValue", as: GetFloatValue.self)

    /// A field is its event type, 6 for scroll, in the high half and its index in the low.
    private static let scrollX: UInt32 = 6 << 16
    private static let scrollY: UInt32 = 6 << 16 | 1

    static var missingSymbols: [String] {
        [
            copyHIDEvent == nil ? "CGEventCopyIOHIDEvent" : nil,
            getSenderID == nil ? "IOHIDEventGetSenderID" : nil,
            getFloatValue == nil ? "IOHIDEventGetFloatValue" : nil,
        ].compactMap { $0 }
    }

    /// The sender and its vertical and horizontal scroll, or nil for an event no device sent.
    static func read(_ event: CGEvent) -> (senderID: UInt64, scroll: [Double]?)? {
        guard let copyHIDEvent, let getSenderID,
              let hid = copyHIDEvent(Unmanaged.passUnretained(event).toOpaque())
        else { return nil }
        defer { Unmanaged<AnyObject>.fromOpaque(hid).release() }
        return (getSenderID(hid), getFloatValue.map { [$0(hid, scrollY), $0(hid, scrollX)] })
    }

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        // RTLD_DEFAULT, which Swift doesn't import: every library already loaded.
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }
}

extension DeviceRecord {
    static func lookUp(senderID: UInt64) -> DeviceRecord {
        var device = DeviceRecord(senderID: senderID)
        // The matching call takes ownership of the dictionary.
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(senderID))
        guard service != 0 else { return device }
        defer { IOObjectRelease(service) }

        func property(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(
                service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        device.product = property("Product") as? String
        device.vendorID = property("VendorID") as? Int
        device.productID = property("ProductID") as? Int
        device.transport = property("Transport") as? String
        device.hasSerial = (property("SerialNumber") as? String)?.isEmpty == false
        device.scrollAccelerationType = property("HIDScrollAccelerationType") as? String
        device.scrollResolution = property("HIDScrollResolution") as? Int
        device.serviceClass = className(service)

        var parent: io_registry_entry_t = 0
        if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
            device.parentClass = className(parent)
            IOObjectRelease(parent)
        }
        return device
    }

    private static func className(_ entry: io_registry_entry_t) -> String? {
        IOObjectCopyClass(entry)?.takeRetainedValue() as String?
    }
}
#endif
