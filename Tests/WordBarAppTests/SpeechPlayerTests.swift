import AVFoundation
import XCTest
import WordBarCore
@testable import WordBar

/// 直接读取系统引擎合成的音频样本，验证口音选择和真实输出，同时保持扬声器静音。
final class SpeechPlayerTests: XCTestCase {
    @MainActor func testAmericanPronunciationProducesAudio() async throws {
        try await self.verifyAudio(.us)
    }

    @MainActor func testBritishPronunciationProducesAudio() async throws {
        try await self.verifyAudio(.uk)
    }

    /// 未安装相应语音时验证提示并跳过音频检查；已安装时校验语音地区和非静音样本。
    @MainActor private func verifyAudio(_ accent: SpeechAccent) async throws {
        let installed = AVSpeechSynthesisVoice.speechVoices().contains {
            $0.language.caseInsensitiveCompare(accent.rawValue) == .orderedSame && $0.identifier.hasPrefix("com.apple.")
        }
        if !installed {
            XCTAssertThrowsError(try accent.utterance(for: "practice")) { error in
                XCTAssertTrue(error.localizedDescription.contains(accent.rawValue))
                let english = AppLanguage.english.errorDescription(error)
                XCTAssertTrue(english.contains(accent.rawValue))
                XCTAssertTrue(english.contains("System Settings"))
            }
            throw XCTSkip("本机没有安装\(accent.title)语音。")
        }

        let utterance = try accent.utterance(for: "practice")
        XCTAssertEqual(utterance.voice?.language, accent.rawValue)
        let engine = AVSpeechSynthesizer()
        let audio = expectation(description: "\(accent.title)已生成非静音片段")
        audio.assertForOverFulfill = false
        engine.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return }
            let count = Int(pcm.frameLength)
            if let floats = pcm.floatChannelData, UnsafeBufferPointer(start: floats[0], count: count).contains(where: { abs($0) > 0.00001 }) {
                audio.fulfill()
            } else if let integers = pcm.int16ChannelData, UnsafeBufferPointer(start: integers[0], count: count).contains(where: { $0 != 0 }) {
                audio.fulfill()
            } else if let integers = pcm.int32ChannelData, UnsafeBufferPointer(start: integers[0], count: count).contains(where: { $0 != 0 }) {
                audio.fulfill()
            }
        }
        await fulfillment(of: [audio], timeout: 12)
        engine.stopSpeaking(at: .immediate)
    }
}
