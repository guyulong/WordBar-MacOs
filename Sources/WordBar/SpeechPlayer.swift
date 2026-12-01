import AVFoundation
import WordBarCore

/// 卡片提供的两种英语口音，原始值也是系统语音使用的地区代码。
enum SpeechAccent: String, CaseIterable {
    case us = "en-US"
    case uk = "en-GB"

    var title: String {
        switch self {
        case .us: return "美式英语"
        case .uk: return "英式英语"
        }
    }

    /// 为词语选择匹配地区的系统语音。使用系统默认音色，并在语音缺失时提示安装。
    func utterance(for word: String) throws -> AVSpeechUtterance {
        let available = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            voice.language.caseInsensitiveCompare(self.rawValue) == .orderedSame
                && voice.identifier.hasPrefix("com.apple.")
        }
        let preferred = AVSpeechSynthesisVoice(language: self.rawValue)
        let voice = available.first { $0.identifier == preferred?.identifier }
            ?? available.max { $0.quality.rawValue < $1.quality.rawValue }
        guard let voice else {
            let message = "本机缺少\(self.title)语音（\(self.rawValue)）。请在系统设置的「辅助功能」中添加对应的英语语音后重试。"
            let accent = self == .us ? "American English" : "British English"
            throw AppTextError(message, "The \(accent) voice (\(self.rawValue)) is missing. Add the voice in System Settings under Accessibility, then try again.")
        }
        let utterance = AVSpeechUtterance(string: word)
        utterance.voice = voice
        return utterance
    }
}

/// 使用系统离线语音朗读当前词，切词或切换口音时丢弃上一次的播放队列。
@MainActor
final class SpeechPlayer {
    private var synthesizer: AVSpeechSynthesizer?

    /// 首次点击时才初始化朗读引擎。新请求替换旧请求，不在后台累积朗读。
    func speak(_ word: String, accent: SpeechAccent) throws {
        self.stop()
        let utterance = try accent.utterance(for: word)
        let engine = AVSpeechSynthesizer()
        self.synthesizer = engine
        engine.speak(utterance)
    }

    /// 离开卡片时立即停止当前语音；尚未朗读时不需要创建系统引擎。
    func stop() {
        self.synthesizer?.stopSpeaking(at: .immediate)
        self.synthesizer = nil
    }
}
