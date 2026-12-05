import XCTest

/// The phone's text-to-speech must never be used (owner rule): Grace's recordings, or a tone and a tap.
/// Fails if AVSpeechSynthesizer or AVSpeechUtterance appears anywhere in the app's sources.
final class NoPhoneVoiceTests: XCTestCase {
    func testNoSpeechSynthesizerInSources() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let banned = ["AVSpeechSynthesizer", "AVSpeechUtterance", "AVSpeechSynthesisVoice"]
        var hits: [String] = []
        for dir in ["Sources", "Watch", "Widget"] {
            guard let e = FileManager.default.enumerator(at: root.appendingPathComponent(dir), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.pathExtension == "swift" {
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                for b in banned where text.contains(b) { hits.append("\(url.lastPathComponent): \(b)") }
            }
        }
        XCTAssertEqual(hits, [], "The phone's voice must never be used")
    }
}
