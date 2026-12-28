import Foundation
import CoreAudio

/// Coupe le micro du Mac, quelle que soit l'app de visio : un seul bouton au
/// lieu de chercher celui de Meet, Teams ou Zoom.
///
/// C'est le micro d'ENTRÉE par défaut du système qui est coupé (CoreAudio),
/// pas celui d'une app : tout ce qui écoute reçoit du silence. Certains micros
/// USB n'exposent pas de sourdine ; on met alors leur gain à zéro et on le
/// rétablit ensuite.
@MainActor
final class MicrophoneMute: ObservableObject {
    @Published private(set) var isMuted = false
    /// Faux s'il n'y a pas de micro, ou s'il n'offre ni sourdine ni gain.
    @Published private(set) var isAvailable = false

    /// Gain d'avant la coupure, pour les micros sans sourdine.
    private var savedVolume: Float32?

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    /// Relit l'état : le micro par défaut change (casque branché), et une app
    /// de visio peut l'avoir coupé de son côté.
    func refresh() {
        let device = Self.defaultInputDevice()
        guard device != kAudioObjectUnknown else {
            isAvailable = false
            isMuted = false
            return
        }
        var mute = Self.address(kAudioDevicePropertyMute)
        var volume = Self.address(kAudioDevicePropertyVolumeScalar)
        if Self.isSettable(device, &mute) {
            isAvailable = true
            var value = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            isMuted = AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &value) == noErr && value != 0
        } else if Self.isSettable(device, &volume) {
            isAvailable = true
            var value = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            isMuted = AudioObjectGetPropertyData(device, &volume, 0, nil, &size, &value) == noErr && value == 0
        } else {
            isAvailable = false
            isMuted = false
        }
    }

    func toggle() {
        refresh()
        guard isAvailable else { return }
        setMuted(!isMuted)
        refresh()
    }

    private func setMuted(_ muted: Bool) {
        let device = Self.defaultInputDevice()
        guard device != kAudioObjectUnknown else { return }
        var mute = Self.address(kAudioDevicePropertyMute)
        var volume = Self.address(kAudioDevicePropertyVolumeScalar)
        if Self.isSettable(device, &mute) {
            var value = UInt32(muted ? 1 : 0)
            AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        } else if Self.isSettable(device, &volume) {
            let size = UInt32(MemoryLayout<Float32>.size)
            if muted {
                var current = Float32(0)
                var readSize = size
                if AudioObjectGetPropertyData(device, &volume, 0, nil, &readSize, &current) == noErr, current > 0 {
                    savedVolume = current
                }
                var zero = Float32(0)
                AudioObjectSetPropertyData(device, &volume, 0, nil, size, &zero)
            } else {
                var restored = savedVolume ?? 0.7
                AudioObjectSetPropertyData(device, &volume, 0, nil, size, &restored)
                savedVolume = nil
            }
        }
    }

    private static func isSettable(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func defaultInputDevice() -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }
}
