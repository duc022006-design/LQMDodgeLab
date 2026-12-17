import AVFoundation
import Foundation

/// Hệ thống âm thanh tổng hợp nhẹ trong RAM (không giải mã MP3/AAC mỗi lần phát),
/// tự động dừng AVAudioEngine khi tắt tiếng hoặc ẩn ứng dụng để không giữ CPU/DSP thức.
final class SoundEngine {
    static let shared = SoundEngine()

    enum Effect {
        case dash
        case flicker
        case purify
        case nearMiss
        case hit
        case warning
    }

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 22050.0 // Tần số thấp đủ sắc nét cho SFX, tiết kiệm DSP gấp đôi so với 48kHz
    private let format: AVAudioFormat
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private var isStarted = false

    private init() {
        self.format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.45

        prebakeBuffers()
    }

    func startIfNeeded(enabled: Bool) {
        guard enabled else {
            stop()
            return
        }
        guard !isStarted else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, options: [.mixWithOthers])
            try session.setActive(true, options: [])
            try engine.start()
            playerNode.play()
            isStarted = true
        } catch {
            isStarted = false
        }
    }

    func stop() {
        guard isStarted else { return }
        playerNode.stop()
        engine.pause()
        engine.stop()
        isStarted = false
    }

    func play(_ effect: Effect, enabled: Bool) {
        guard enabled else { return }
        if !isStarted {
            startIfNeeded(enabled: true)
        }
        guard isStarted, let buffer = buffers[effect] else { return }
        playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }

    // MARK: - Procedural Buffer Synthesis (Run Once)

    private func prebakeBuffers() {
        buffers[.dash] = makeSweep(startFreq: 340, endFreq: 680, duration: 0.09, gain: 0.35)
        buffers[.flicker] = makeSweep(startFreq: 980, endFreq: 420, duration: 0.11, gain: 0.45)
        buffers[.purify] = makeChord(freqs: [587.3, 880.0], duration: 0.16, gain: 0.32)
        buffers[.nearMiss] = makeSweep(startFreq: 740, endFreq: 1120, duration: 0.08, gain: 0.25)
        buffers[.hit] = makeSweep(startFreq: 190, endFreq: 68, duration: 0.18, gain: 0.55)
        buffers[.warning] = makeSweep(startFreq: 620, endFreq: 660, duration: 0.06, gain: 0.18)
    }

    private func makeSweep(startFreq: Double, endFreq: Double, duration: Double, gain: Float) -> AVAudioPCMBuffer? {
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = frameCount
        var phase = 0.0
        for i in 0..<Int(frameCount) {
            let t = Double(i) / Double(frameCount)
            let freq = startFreq + (endFreq - startFreq) * t
            phase += 2.0 * Double.pi * freq / sampleRate
            let envelope = Float(sin(Double.pi * t))
            channel[i] = Float(sin(phase)) * envelope * gain
        }
        return buffer
    }

    private func makeChord(freqs: [Double], duration: Double, gain: Float) -> AVAudioPCMBuffer? {
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = frameCount
        let invCount = 1.0 / Float(max(1, freqs.count))
        for i in 0..<Int(frameCount) {
            let t = Double(i) / Double(frameCount)
            let time = Double(i) / sampleRate
            var sample: Float = 0
            for f in freqs {
                sample += Float(sin(2.0 * Double.pi * f * time))
            }
            let envelope = Float(1.0 - t) * Float(min(1.0, t * 14.0))
            channel[i] = sample * invCount * envelope * gain
        }
        return buffer
    }
}
