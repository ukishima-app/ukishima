// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import CoreAudio
import CoreAudioTapCompat
import Foundation

/// macOS has no call that asks for system audio capture. It asks the first
/// time an app starts reading a process tap, so this reads one for a moment
/// (a global tap that mutes nothing) and lets macOS show its prompt.
enum AudioCapturePrompt {
    static func ask() {
        DispatchQueue.global(qos: .userInitiated).async {
            var tap = AudioObjectID(0)
            guard let uuid = createPrivateAudioTap(.stereoGlobalExcluding, processes: [], deviceUID: nil,
                                                   name: "Ukishima", muteBehavior: .unmuted, id: &tap) else {
                DispatchQueue.main.async { Permissions.shared.openAudioCaptureSettings() }
                return
            }
            defer { AudioHardwareDestroyProcessTap(tap) }

            let description: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Ukishima",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: uuid.uuidString]],
            ]
            var device = AudioObjectID(0)
            guard AudioHardwareCreateAggregateDevice(description as CFDictionary, &device) == noErr else { return }
            defer { AudioHardwareDestroyAggregateDevice(device) }

            var procID: AudioDeviceIOProcID?
            guard AudioDeviceCreateIOProcIDWithBlock(&procID, device, nil, { _, _, _, _, _ in }) == noErr,
                  let procID else { return }
            defer { AudioDeviceDestroyIOProcID(device, procID) }

            if AudioDeviceStart(device, procID) == noErr {
                Thread.sleep(forTimeInterval: 0.5)
                AudioDeviceStop(device, procID)
            }
        }
    }
}
