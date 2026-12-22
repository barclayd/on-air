import AVFAudio
import Foundation
import Testing
@testable import OnAirCore
import OnAirVisuals

struct AudioMailboxTests {
    private func buffers() throws -> (AVAudioPCMBuffer, AVAudioConverter, AVAudioFormat) {
        let input = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false))
        let output = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false))
        let converter = try #require(AVAudioConverter(from: input, to: output))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        for i in 0..<4_800 { buffer.floatChannelData![0][i] = Float(sin(Double(i) / 48_000 * 440 * 2 * .pi) * 0.2) }
        return (buffer, converter, output)
    }
    private struct TapInvocation: @unchecked Sendable {
        let tap: AVAudioNodeTapBlock
        let buffer: AVAudioPCMBuffer
    }
    @Test @MainActor func audioTapRunsOnAVFoundationsBackgroundQueue() async throws {
        let (buffer, converter, output) = try buffers()
        let mailbox = AudioMailbox(); mailbox.gate(true)
        let callback = TapInvocation(tap: mailbox.makeTap(converter: converter, output: output), buffer: buffer)
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                #expect(!Thread.isMainThread)
                callback.tap(callback.buffer, AVAudioTime(sampleTime: 0, atRate: 48_000))
                continuation.resume()
            }
        }
        let batch = mailbox.take()
        #expect(batch.audioAt != nil)
        #expect(!batch.pcm.isEmpty)
        #expect(!batch.overflow)
    }
    @Test func readyAudioNeverEntersTheMailbox() throws {
        let (buffer, converter, output) = try buffers(); let mailbox = AudioMailbox()
        mailbox.receive(buffer, converter: converter, output: output)
        let idle = mailbox.take()
        #expect(idle.pcm.isEmpty); #expect(idle.audioAt != nil); #expect(!idle.overflow)
        mailbox.gate(true)
        mailbox.receive(buffer, converter: converter, output: output)
        #expect(!mailbox.take().pcm.isEmpty)
        mailbox.gate(false)
        mailbox.receive(buffer, converter: converter, output: output)
        #expect(mailbox.take().pcm.isEmpty)
    }
    @Test func shortSpeechPeaksSurviveUntilTheNextMeterRead() throws {
        let (buffer, converter, output) = try buffers()
        let mailbox = AudioMailbox()
        mailbox.gate(true)
        mailbox.receive(buffer, converter: converter, output: output)
        for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = 0 }
        mailbox.receive(buffer, converter: converter, output: output)
        #expect(mailbox.take().level > 0.8)
        mailbox.receive(buffer, converter: converter, output: output)
        #expect(mailbox.take().level < 0.01)
    }

    @Test func speechAcceleratesTheWaveContinuouslyAndSilenceSettlesIt() {
        var envelope = LevelEnvelope()
        let quiet = envelope.motionTime(at: 1) - envelope.motionTime(at: 0)
        envelope.update(1, at: 1)
        #expect(envelope.value(at: 1.1) > 0.7)
        let loud = envelope.motionTime(at: 2) - envelope.motionTime(at: 1)
        #expect(loud > quiet * 4)
        let position = envelope.motionTime(at: 2)
        envelope.update(0, at: 2)
        #expect(abs(envelope.motionTime(at: 2) - position) < 0.00001)
        #expect(envelope.motionTime(at: 2.01) > position)
        #expect(envelope.value(at: 2.1) > 0.5)
        #expect(envelope.value(at: 3) < 0.01)
        #expect(abs(envelope.motionTime(at: 4) - envelope.motionTime(at: 3) - quiet) < 0.01)
    }

    @Test func conversionProduces24kPCMAndVoiceLevels() throws {
        let (buffer, converter, output) = try buffers(); let mailbox = AudioMailbox()
        mailbox.gate(true)
        mailbox.receive(buffer, converter: converter, output: output)
        let batch = mailbox.take()
        #expect(batch.pcm.count >= 4_000 && batch.pcm.count <= 4_832)
        #expect(batch.pcm.count.isMultiple(of: 2))
        #expect(batch.level > 0.5 && batch.level <= 1)
        #expect(mailbox.take().pcm.isEmpty)
    }
    @Test func boundedMailboxFailsInsteadOfLosingWords() throws {
        let (buffer, converter, output) = try buffers(); let mailbox = AudioMailbox()
        mailbox.gate(true)
        for _ in 0..<30 { mailbox.receive(buffer, converter: converter, output: output) }
        let batch = mailbox.take()
        #expect(batch.overflow); #expect(batch.pcm.count <= 96_000)
        mailbox.gate(false)
        #expect(mailbox.take().pcm.isEmpty)
    }
    @Test func aNewTurnDoesNotInheritResamplerAudio() throws {
        let (buffer, converter, output) = try buffers(); let mailbox = AudioMailbox()
        mailbox.gate(true); mailbox.receive(buffer, converter: converter, output: output)
        let first = mailbox.take().pcm
        mailbox.gate(false); mailbox.gate(true)
        mailbox.receive(buffer, converter: converter, output: output)
        #expect(mailbox.take().pcm == first)
    }
}
