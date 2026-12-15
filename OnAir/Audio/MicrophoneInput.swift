import AVFoundation

struct AudioPacket: Sendable {
    let offset: Int
    let data: Data
}

/// Boundaries around hardware and its asynchronous permission prompt.
@MainActor
protocol MicrophoneMeasuring: AnyObject {
    func start(
        onLevel: @escaping @Sendable (Double) -> Void,
        onInputChanged: @escaping @Sendable () -> Void,
        onAudio: @escaping @Sendable (AudioPacket) -> Void
    ) throws
    @discardableResult func stop() -> Data
}

@MainActor
protocol MicrophoneAuthorizing {
    var status: AVAuthorizationStatus { get }
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void)
}

struct SystemMicrophoneAuthorization: MicrophoneAuthorizing {
    var status: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    func requestAccess(_ completion: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio, completionHandler: completion)
    }
}

/// The capture queue can get ahead of the main actor. Deliver contiguous bytes
/// once and drain the unprocessed tail from the meter's authoritative recording.
struct AudioStreamBuffer {
    private var offset = 0
    private var pending: [Int: Data] = [:]

    mutating func receive(_ packet: AudioPacket, send: (Data) -> Void) {
        guard !packet.data.isEmpty, packet.offset >= offset else { return }
        pending[packet.offset] = packet.data
        while let data = pending.removeValue(forKey: offset) {
            offset += data.count
            send(data)
        }
    }

    mutating func finish(_ recording: Data, send: (Data) -> Void) {
        if offset < recording.count { send(recording.subdata(in: offset..<recording.count)) }
        self = AudioStreamBuffer()
    }
}
