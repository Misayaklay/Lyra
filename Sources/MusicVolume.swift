import AppKit
import Carbon

// Send Music's pVol property directly, without launching a helper or compiling AppleScript.
enum MusicVolume {
    static let queue = DispatchQueue(label: "local.fuci.music.volume", qos: .userInitiated)
    static func request(_ value: Int? = nil) -> Int? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first?.processIdentifier,
              pid > 0 else { return nil }
        let property = NSAppleEventDescriptor.record()
        property.setDescriptor(NSAppleEventDescriptor(typeCode: typeProperty), forKeyword: AEKeyword(keyAEDesiredClass))
        property.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        property.setDescriptor(NSAppleEventDescriptor(typeCode: 0x70566f6c), forKeyword: AEKeyword(keyAEKeyData))
        property.setDescriptor(.null(), forKeyword: AEKeyword(keyAEContainer))
        guard let object = property.coerce(toDescriptorType: typeObjectSpecifier) else { return nil }
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(value == nil ? kAEGetData : kAESetData),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid), returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(object, forKeyword: AEKeyword(keyDirectObject))
        if let value {
            guard (0...100).contains(value) else { return nil }
            event.setParam(NSAppleEventDescriptor(int32: Int32(value)), forKeyword: AEKeyword(keyAEData))
        }
        guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1),
              (reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0) == 0 else { return nil }
        if let value { return value }
        guard let result = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.coerce(toDescriptorType: typeSInt32),
              (0...100).contains(result.int32Value) else { return nil }
        return Int(result.int32Value)
    }
}
