import AppKit
import CoreAudio
import IOBluetooth
import AVFoundation
import CoreBluetooth

enum AccessoryAudio {
    enum Spatial: String { case off = "关闭", fixed = "固定", tracked = "头部追踪" }

    // Only classify an active stream. The per-app mode is a preference,
    // not proof that the current content is being spatialized.
    static func spatial(_ id: AudioObjectID) -> Spatial? {
        guard SystemSound.number(id,0x69616170) == 1, id == SystemSound.current else { return nil }
        let available = SystemSound.number(id,0x73706176) == 1 || SystemSound.number(id,0x73707376) == 1
        guard available else { return nil }
        var spatial: UInt32 = 0, stereo: UInt32 = 0
        let spatialKnown = AudioTargets.property(id,0x73706373,&spatial,4) && spatial <= 1
        let stereoKnown = AudioTargets.property(id,0x73707373,&stereo,4) && stereo <= 1
        guard spatialKnown && spatial == 1 || stereoKnown && stereo == 1 else {
            return spatialKnown && stereoKnown ? .off : nil
        }
        var tracked: UInt32 = 0
        guard AudioTargets.property(id,0x68747374,&tracked,4), tracked <= 1 else { return nil }
        return tracked == 1 ? .tracked : .fixed
    }

    // AVFoundation may decline access to system routes. In that case do not
    // use a local speaker, a different Bluetooth route or a UI fallback.
    static func uniqueRoute(_ devices: [NSObject], named name: String) -> NSObject? {
        let matches = devices.filter { $0.responds(to:NSSelectorFromString("deviceName")) &&
            $0.value(forKey:"deviceName") as? String == name }
        return matches.count == 1 ? matches.first : nil
    }

    static func endpoint(_ id: AudioObjectID) -> NSObject? {
        let shared = NSSelectorFromString("sharedSystemAudioContext")
        guard SystemSound.current == id,
              let cls = NSClassFromString("AVOutputContext") as? NSObject.Type, cls.responds(to:shared),
              let ctx = cls.perform(shared)?.takeUnretainedValue() as? NSObject,
              ctx.responds(to:NSSelectorFromString("associatedAudioDeviceID")),

              let uid = ctx.value(forKey:"associatedAudioDeviceID") as? String,
              uid == AudioTargets.output() else { return nil }
        var routes = ctx.responds(to:NSSelectorFromString("outputDevices")) ? ctx.value(forKey:"outputDevices") as? [NSObject] ?? [] : []
        if routes.isEmpty, ctx.responds(to:NSSelectorFromString("outputDevice")), let single = ctx.value(forKey:"outputDevice") as? NSObject {
            routes = [single]
        }
        let match = uniqueRoute(routes,named:SystemSound.outputName)
        return SystemSound.current == id && uid == AudioTargets.output() ? match : nil
    }

    static func bool(_ device: NSObject, _ key: String) -> Bool? {
        guard device.responds(to:NSSelectorFromString(key)) else { return nil }
        return (device.value(forKey:key) as? NSNumber)?.boolValue
    }

    static func setter(_ device: NSObject, _ name: String) -> Method? {
        guard let method = class_getInstanceMethod(type(of:device),NSSelectorFromString(name)),
              let encoding = method_getTypeEncoding(method), String(cString:encoding) == "B28@0:8B16^@20" else { return nil }
        return method
    }

    static func change(_ device: NSObject, _ name: String, _ value: Bool) -> Bool {
        let sel = NSSelectorFromString(name)
        guard let method = setter(device,name) else { return false }
        typealias SetFlag = @convention(c) (NSObject,Selector,Bool,AutoreleasingUnsafeMutablePointer<NSError?>) -> Bool
        var error: NSError?
        return unsafeBitCast(method_getImplementation(method),to:SetFlag.self)(device,sel,value,&error)
    }

    struct Snapshot: Equatable {
        let spatial: Spatial?
        let canTrack: Bool
        let conversation: Bool?
        let canConverse: Bool
        static func read(_ id: AudioObjectID) -> Snapshot {
            let mode = AccessoryAudio.spatial(id)
            let dev = endpoint(id)
            let canTrack = dev.map { bool($0,"supportsHeadTrackedSpatialAudio") == true &&
                setter($0,"setAllowsHeadTrackedSpatialAudio:error:") != nil } ?? false
            let ca = dev.flatMap { bool($0,"supportsConversationDetection") == true ? bool($0,"isConversationDetectionEnabled") : nil }
            let link = ConversationLink.shared.state(id)
            let writable = dev.map { setter($0,"setConversationDetectionEnabled:error:") != nil } ?? false
            return Snapshot(spatial:mode, canTrack:canTrack, conversation:ca ?? link, canConverse:ca != nil ? writable : link != nil)
        }
    }

    static func set(_ id: AudioObjectID, tracking: Bool?, conversation: Bool?) -> Bool {
        guard SystemSound.current == id else { return false }
        if let tracking, let dev = endpoint(id), let mode = spatial(id), mode != .off,
           bool(dev,"supportsHeadTrackedSpatialAudio") == true {
            return change(dev,"setAllowsHeadTrackedSpatialAudio:error:",tracking)
        }
        if let conversation {
            if let dev = endpoint(id), bool(dev,"supportsConversationDetection") == true, bool(dev,"isConversationDetectionEnabled") != nil {
                return change(dev,"setConversationDetectionEnabled:error:",conversation)
            }
            return ConversationLink.shared.send(id,conversation)
        }
        return false
    }
}

// Process-local peer setup and accessory handshake informed by
// https://github.com/Sowyu/Tone/blob/main/Tone/Services/AirPodsLink.swift
// Never disconnect or reconnect a Bluetooth device. Discard all other data.
// Protocol references: librepods-org/librepods docs/control_commands.md,
// BorgoGustavo/airpods-ctl docs/aap-protocol-notes.md.
final class ConversationLink: NSObject, IOBluetoothL2CAPChannelDelegate {
    static let shared = ConversationLink()
    private var channel: IOBluetoothL2CAPChannel?
    private var device: IOBluetoothDevice?
    private var current: Bool?
    private var retryAfter = Date.distantPast
    private var generation = 0

    private func matches(_ d: IOBluetoothDevice) -> Bool {
        guard d.isConnected(), d.isPaired(),
              let address = d.addressString?.lowercased().filter({ $0.isHexDigit }), address.count == 12,
              let uid = AudioTargets.output()?.lowercased().filter({ $0.isHexDigit }) else { return false }
        return uid.hasPrefix(address)
    }

    func start() {
        if let device {
            if matches(device) { return }
            reset()
            retryAfter = .distantPast
        }
        guard Date() >= retryAfter, CBManager.authorization == .allowedAlways,
              SystemSound.number(SystemSound.current,0x69616170) == 1,
              let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice],
              let d = devices.first(where:matches), let address = d.addressString else { return }
        retryAfter = Date().addingTimeInterval(45)
        device = d
        let token = generation
        let shared = NSSelectorFromString("sharedInstance")
        let lookup = NSSelectorFromString("peerForAddressString:")
        let attach = NSSelectorFromString("connectPeer:options:")
        if let cls = NSClassFromString("IOBluetoothCoreBluetoothCoordinator") as? NSObject.Type,
           cls.responds(to:shared), let hub = cls.perform(shared)?.takeUnretainedValue() as? NSObject,
           hub.responds(to:lookup), hub.responds(to:NSSelectorFromString("classicManager")),
           let manager = hub.value(forKey:"classicManager") as? NSObject, manager.responds(to:attach),
           let peer = hub.perform(lookup,with:address.uppercased().replacingOccurrences(of:"-",with:":"))?.takeUnretainedValue(),
           matches(d) {
            _ = manager.perform(attach,with:peer,with:NSDictionary())
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.65) { [weak self] in
            guard let self, self.generation == token else { return }
            guard self.matches(d) else { self.reset(); return }
            self.subscribe(d)
        }
    }
    func stop() { reset() }
    private func reset() {
        generation += 1
        let old = channel
        channel = nil
        current = nil
        device = nil
        old?.close()
    }
    private func subscribe(_ d: IOBluetoothDevice) {
        var candidate: IOBluetoothL2CAPChannel?
        guard d.openL2CAPChannelAsync(&candidate,withPSM:0x1001,delegate:self) == 0, let candidate else { reset(); return }
        channel = candidate
        guard candidate.setDelegate(self) == 0 else { reset(); return }
        DispatchQueue.main.asyncAfter(deadline:.now()+8) { [weak self,weak candidate] in
            guard let self, let candidate, self.channel === candidate, self.current == nil else { return }
            self.reset()
        }
    }
    private func write(_ bytes: [UInt8]) -> Bool {
        guard let channel, device?.isConnected() == true else { return false }
        var data = bytes
        return data.withUnsafeMutableBytes { channel.writeSync($0.baseAddress!,length:UInt16($0.count)) == 0 }
    }
    func l2capChannelOpenComplete(_ c: IOBluetoothL2CAPChannel!, status error: IOReturn) {
        guard channel === c else { return }
        guard error == 0, let device, matches(device),
              write([0,0,4,0,1,0,2,0,0,0,0,0,0,0,0,0]),
              write([4,0,4,0,0x4d,0,0xd7,0,0,0,0,0,0,0]),
              write([4,0,4,0,15,0,255,255,255,255]) else { reset(); return }
    }
    func l2capChannelClosed(_ c: IOBluetoothL2CAPChannel!) {
        if channel === c { channel = nil; device = nil; current = nil }
    }
    static func parse(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool? {
        if bytes.count == 8, bytes.prefix(7).elementsEqual([4,0,4,0,9,0,40]) {
            return bytes[7] == 1 ? true : bytes[7] == 2 ? false : nil
        }
        guard bytes.count >= 11 else { return nil }
        for i in stride(from:bytes.count-11,through:0,by:-1) where bytes[i] == 4 {
            if bytes[i...i+6].elementsEqual([4,0,4,0,9,0,40]), bytes[i+8...i+10].elementsEqual([0,0,0]),
               bytes[i+7] == 1 || bytes[i+7] == 2 { return bytes[i+7] == 1 }
        }
        return nil
    }
    func l2capChannelData(_ c: IOBluetoothL2CAPChannel!, data pointer: UnsafeMutableRawPointer!, length count: Int) {
        guard c === channel, let pointer, count > 0 else { return }
        if let value = Self.parse(UnsafeBufferPointer(start:pointer.assumingMemoryBound(to:UInt8.self),count:count)) { current = value }
    }
    func state(_ id: AudioObjectID) -> Bool? {
        guard let current, let device, device.isConnected(), id == SystemSound.current,
              let address = device.addressString?.lowercased().filter({ $0.isHexDigit }), address.count == 12,
              let uid = AudioTargets.output()?.lowercased().filter({ $0.isHexDigit }), uid.hasPrefix(address) else { return nil }
        return current
    }
    func send(_ id: AudioObjectID, _ enabled: Bool) -> Bool {
        guard state(id) != nil else { return false }
        guard write([4,0,4,0,9,0,40,enabled ? 1:2,0,0,0]) else {
            reset()
            retryAfter = .distantPast
            return false
        }
        return true
    }
}
