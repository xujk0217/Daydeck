import Combine
import AudioToolbox
import CoreAudio
import Foundation
import IOKit.pwr_mgt

@MainActor
final class QuickControls: ObservableObject {
    @Published private(set) var volume: Double?
    @Published private(set) var canAdjustVolume = false
    @Published private(set) var muted: Bool?
    @Published private(set) var canMute = false
    @Published private(set) var awake = false
    @Published private(set) var error: String?

    private var assertion = IOPMAssertionID(kIOPMNullAssertionID)

    deinit {
        if assertion != kIOPMNullAssertionID { IOPMAssertionRelease(assertion) }
    }

    private func address(_ selector: AudioObjectPropertySelector, system: Bool = false) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: system ? kAudioObjectPropertyScopeGlobal : kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func currentOutput() -> AudioObjectID? {
        var property = address(kAudioHardwarePropertyDefaultOutputDevice, system: true)
        var result = AudioObjectID(kAudioObjectUnknown)
        var length = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil,
                                         &length, &result) == noErr,
              result != kAudioObjectUnknown else { return nil }
        return result
    }

    func refresh() {
        guard let output = currentOutput() else {
            volume = nil
            muted = nil
            canAdjustVolume = false
            canMute = false
            return
        }

        var volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volumeValue: Float32 = 0
        var volumeSize = UInt32(MemoryLayout<Float32>.size)
        volume = AudioObjectGetPropertyData(output, &volumeAddress, 0, nil, &volumeSize, &volumeValue) == noErr
            ? Double(min(1, max(0, volumeValue))) : nil
        canAdjustVolume = volume != nil && isSettable(output, &volumeAddress)

        var muteAddress = address(kAudioDevicePropertyMute)
        var muteValue: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        muted = AudioObjectGetPropertyData(output, &muteAddress, 0, nil, &muteSize, &muteValue) == noErr ? muteValue != 0 : nil
        canMute = muted != nil && isSettable(output, &muteAddress)
    }

    private func isSettable(_ output: AudioObjectID, _ property: inout AudioObjectPropertyAddress) -> Bool {
        var allowed = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(output, &property, &allowed) == noErr && allowed.boolValue
    }

    func setVolume(_ value: Double) {
        guard let output = currentOutput() else { return }
        var property = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        guard isSettable(output, &property) else { return }
        var level = Float32(min(1, max(0, value)))
        if AudioObjectSetPropertyData(output, &property, 0, nil, UInt32(MemoryLayout.size(ofValue: level)), &level) == noErr {
            volume = Double(level)
        } else {
            refresh()
        }
    }

    func toggleMute() {
        guard let output = currentOutput(), let muted else { return }
        var property = address(kAudioDevicePropertyMute)
        guard isSettable(output, &property) else { return }
        var state: UInt32 = muted ? 0 : 1
        _ = AudioObjectSetPropertyData(output, &property, 0, nil, UInt32(MemoryLayout.size(ofValue: state)), &state)
        refresh()
    }

    func toggleAwake() {
        if awake {
            endAwake()
        } else {
            let status = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                      IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                      L("Daydeck 螢幕常亮") as CFString, &assertion)
            awake = status == kIOReturnSuccess
            error = awake ? nil : L("macOS 無法保持螢幕常亮。")
        }
    }

    func endAwake() {
        guard assertion != kIOPMNullAssertionID else { return }
        IOPMAssertionRelease(assertion)
        assertion = IOPMAssertionID(kIOPMNullAssertionID)
        awake = false
    }
}

