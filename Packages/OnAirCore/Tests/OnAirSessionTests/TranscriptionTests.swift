import Foundation
import Testing
@testable import OnAirCore

struct TranscriptionTests {
    @Test func modelChoicesSurviveSwitchesAndRespectTheDeviceDefault() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(DictationMode.load(defaults) == .low)
        defaults.register(defaults: [DictationMode.preference: DictationMode.astraThinking.rawValue])
        #expect(DictationMode.load(defaults) == .astraThinking)
        DictationMode.xhigh.save(in: defaults)
        #expect(DictationMode.preferred(.astra, in: defaults) == .astraThinking)
        DictationMode.astra.save(in: defaults)
        DictationMode.file.save(in: defaults)
        #expect(DictationMode.load(defaults) == .file)
        #expect(DictationMode.preferred(.live, in: defaults) == .xhigh)
        #expect(DictationMode.preferred(.astra, in: defaults) == .astra)
    }

    @Test(arguments: DictationMode.allCases)
    func modelConfigurationMatchesSelection(_ mode: DictationMode) {
        switch mode.configuration {
        case .live(let delay):
            #expect(mode.model == .live)
            #expect(mode.rawValue == delay.rawValue)
        case .transcribe: #expect(mode == .file)
        case .astra(let extraThinking): #expect(mode == (extraThinking ? .astraThinking : .astra))
        }
    }

    @Test(arguments: [false, true])
    func astraPreservesRecordingAndContext(extraThinking: Bool) throws {
        let pcm = Data(0..<64)
        let request = try AstraTranscription.request(pcm: pcm, key: "fixture", prompt: "Sample spelling",
                                                     extraThinking: extraThinking)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        let body = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["store"] as? Bool == false)
        #expect(json["model"] as? String == "gpt-6.3-astra")
        #expect((json["reasoning"] as? [String: String])?["effort"] == (extraThinking ? "high" : "low"))
        #expect(json["tools"] == nil)
        let input = try #require(json["input"] as? [[String: Any]])
        #expect(input.count == 1)
        let content = try #require(input.first?["content"] as? [[String: String]])
        #expect(content.count == 2)
        #expect(content.first?["type"] == "input_audio")
        #expect(content.first?["audio_url"] == "data:audio/wav;base64," + FileTranscription.wav(pcm).base64EncodedString())
        #expect(content.last?["text"]?.hasSuffix("Sample spelling") == true)
    }

    @Test func rejectsIncompleteAndNonTranscriptResponses() {
        for response in [
            "invalid",
            #"{"status":"completed","output":[]}"#,
            #"{"status":"completed","output":[{"type":"reasoning","text":"ignored"}]}"#,
            #"{"status":"incomplete","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"partial"}]}]}"#,
            #"{"status":"completed","output":[{"type":"message","role":"assistant","status":"incomplete","content":[{"type":"output_text","text":"partial"}]}]}"#,
            #"{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"refusal"}]}]}"#
        ] {
            #expect(throws: TranscriptionError.self) { try AstraTranscription.parse(Data(response.utf8)) }
        }
    }

    @MainActor @Test func checkAccessAndRouteRecordings() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureAPI.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        for (mode, expected) in [(DictationMode.astra, "Astra"), (.astraThinking, "Astra"), (.file, "Transcribe")] {
            let client = OpenAITranscriber(key: { "fixture" }, session: session, model: mode.configuration)
            defer { client.shutdown() }
            try await client.verifyConnection()
            let transcript = try await client.retry(Data(0..<32))
            #expect(transcript == expected)
        }
        let live = OpenAITranscriber(key: { "fixture" }, session: session, model: .live(.xhigh))
        let retry = try await live.retry(Data(0..<32))
        #expect(retry == "Transcribe")
        let rejected = OpenAITranscriber(key: { "reject" }, session: session, model: .astra(extraThinking: true))
        do {
            _ = try await rejected.retry(Data(0..<32))
            Issue.record("Expected a failed recording request")
        } catch TranscriptionError.rejected(let code) {
            #expect(code == "403")
        }
    }
}

private final class FixtureAPI: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url else { return }
        let text: String
        let status: Int
        if request.value(forHTTPHeaderField: "Authorization") != "Bearer fixture" {
            status = 403
            text = "Do not display response data"
        } else {
            status = 200
            switch (request.httpMethod, url.path) {
            case ("GET", "/v1/models/gpt-6.3-astra"), ("GET", "/v1/models/gpt-transcribe"):
                text = #"{"id":"\#(url.lastPathComponent)"}"#
            case ("POST", "/v1/responses"):
                text = #"{"status":"completed","output":[{"type":"reasoning"},{"type":"message","role":"assistant","content":[{"type":"output_text","text":" Astra "}]}]}"#
            case ("POST", "/v1/audio/transcriptions"):
                text = #"{"text":"Transcribe"}"#
            default:
                client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
                return
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
