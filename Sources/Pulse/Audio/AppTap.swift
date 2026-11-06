import CoreAudio
import AudioToolbox

/// Captures one app's audio with a muting process tap and plays it back with a gain applied.
final class AppTap {
    let processes: [AudioObjectID]
    /// Written on the main thread and read on the audio thread. A single aligned Float store is atomic on Apple
    /// silicon and Intel, and a briefly stale value only delays the volume change by one buffer.
    var gain: Float = 1

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var appliedGain: Float = 1
    private var tapBufferCount = 1
    private let queue = DispatchQueue(label: "pulse.audio.tap", qos: .userInteractive)

    init(processes: [AudioObjectID], gain: Float, outputDevice: AudioObjectID) throws {
        self.processes = processes
        self.gain = gain
        appliedGain = gain
        do { try setUp(outputDevice: outputDevice) } catch { tearDown(); throw error }
    }

    deinit { tearDown() }

    private func setUp(outputDevice: AudioObjectID) throws {
        guard let outputUID = CA.string(outputDevice, kAudioDevicePropertyDeviceUID) else {
            throw AudioError(step: "Reading output device", status: -1)
        }

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.name = "Pulse"
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw AudioError(step: "Creating tap", status: status) }

        if let format = CA.get(tapID, kAudioTapPropertyFormat, AudioStreamBasicDescription()),
           format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 {
            tapBufferCount = Int(max(format.mChannelsPerFrame, 1))
        }

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Pulse Volume",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        status = AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregateID)
        guard status == noErr else { throw AudioError(step: "Creating aggregate device", status: status) }

        // `unowned` is safe: tearDown() stops the device before this object goes away, so no callback outlives it.
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [unowned self] _, input, _, output, _ in
            render(input: input, output: output)
        }
        guard status == noErr else { throw AudioError(step: "Creating IO proc", status: status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { throw AudioError(step: "Starting audio", status: status) }
    }

    /// Copies the tapped audio to the output with the gain applied. This runs on the real-time audio thread,
    /// so it must not allocate memory, take locks or call into Objective-C.
    private func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        // The tap's streams come after any input streams of the output device, so they are the last buffers.
        let firstTapBuffer = max(inputs.count - tapBufferCount, 0)
        let target = gain
        var channel = 0

        for buffer in outputs {
            guard let data = buffer.mData else { continue }
            let out = data.assumingMemoryBound(to: Float.self)
            let stride = Int(max(buffer.mNumberChannels, 1))
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * stride)
            for c in 0..<stride {
                defer { channel += 1 }
                // Only the first two output channels get audio; extra channels (surround, HDMI) stay silent.
                guard channel < 2, let source = tapChannel(channel, in: inputs, from: firstTapBuffer) else {
                    for f in 0..<frames { out[f * stride + c] = 0 }
                    continue
                }
                let count = min(source.frames, frames)
                var g = appliedGain
                let step = (target - g) / Float(max(count, 1)) // ramp to the new gain across the buffer to avoid clicks
                for f in 0..<count {
                    g += step
                    out[f * stride + c] = source.data[f * source.stride] * g
                }
                for f in count..<frames { out[f * stride + c] = 0 }
            }
        }
        appliedGain = target
    }

    /// Channel `index` of the tap's audio, wrapping so a mono tap feeds both speakers.
    private func tapChannel(_ index: Int, in buffers: UnsafeMutableAudioBufferListPointer, from first: Int)
        -> (data: UnsafeMutablePointer<Float>, stride: Int, frames: Int)? {
        var total = 0
        for i in first..<buffers.count { total += Int(max(buffers[i].mNumberChannels, 1)) }
        guard total > 0 else { return nil }
        var wanted = index % total
        for i in first..<buffers.count {
            let count = Int(max(buffers[i].mNumberChannels, 1))
            if wanted < count {
                guard let data = buffers[i].mData else { return nil }
                let frames = Int(buffers[i].mDataByteSize) / (MemoryLayout<Float>.size * count)
                return (data.assumingMemoryBound(to: Float.self) + wanted, count, frames)
            }
            wanted -= count
        }
        return nil
    }

    private func tearDown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        procID = nil
    }
}
