import CoreAudio
import Foundation

// Undocumented Bluetooth HAL properties, runtime gated. Mode values and
// support bits cross-checked against github.com/raulgg/pods-control.
enum HeadphoneControls {
    enum Mode: UInt32, CaseIterable {
        case transparency = 3, adaptive = 4, cancellation = 2
        var title: String {
            switch self {
            case .transparency: return "通透模式"
            case .adaptive: return "自适应"
            case .cancellation: return "降噪"
            }
        }
        var bit: UInt32 { 1 << (rawValue - 2) }
    }
    struct State: Equatable {
        let value: UInt32
        let mask: UInt32
        let writable: Bool
        var modes: [Mode] { Mode.allCases.filter { mask & $0.bit != 0 } }
    }
    static var address: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: 0x6c73746d, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0) // lstm
    }
    static func read(_ id: AudioObjectID) -> State? {
        var a = address
        var flag = DarwinBoolean(false)
        let mask = SystemSound.number(id, 0x6c736d73) // lsms
        let mode = SystemSound.number(id, a.mSelector)
        guard mask & 7 != 0, (1...4).contains(mode) else { return nil }
        let writable = AudioObjectIsPropertySettable(id,&a,&flag) == noErr && flag.boolValue
        return State(value: mode, mask: mask, writable: writable)
    }
    static func set(_ mode: Mode, on id: AudioObjectID) -> Bool {
        guard let state = read(id), state.writable, state.modes.contains(mode),
              SystemSound.current == id else { return false }
        if state.value == mode.rawValue { return true }
        var a = address, value = mode.rawValue
        return AudioObjectSetPropertyData(id,&a,0,nil,4,&value) == noErr
    }
    final class Monitor {
        let id: AudioObjectID
        private let selectors: [UInt32] = [HeadphoneControls.address.mSelector,0x73706176,0x73707376,0x73706373,0x73707373,0x68747374]
        private let listener: AudioObjectPropertyListenerBlock
        init(id: AudioObjectID, changed: @escaping () -> Void) {
            self.id = id
            listener = { _,_ in changed() }
            var a = HeadphoneControls.address
            for selector in selectors {
                a.mSelector = selector
                if AudioObjectHasProperty(id,&a) { AudioObjectAddPropertyListenerBlock(id,&a,.main,listener) }
            }
        }
        deinit {
            var a = HeadphoneControls.address
            for selector in selectors {
                a.mSelector = selector
                if AudioObjectHasProperty(id,&a) { AudioObjectRemovePropertyListenerBlock(id,&a,.main,listener) }
            }
        }
    }
}
