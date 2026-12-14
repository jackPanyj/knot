import AVFoundation

/// 朗读：按语言挑系统自带的声音
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    func speak(_ text: String, language: Locale.Language?) {
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        if let language {
            let id: String
            switch (language.languageCode, language.script) {
            case (.chinese?, .hanTraditional?): id = "zh-TW"
            case (.chinese?, _): id = "zh-CN"
            case (.english?, _): id = "en-US"
            default: id = language.minimalIdentifier
            }
            utterance.voice = AVSpeechSynthesisVoice(language: id)
        }
        synth.speak(utterance)
    }

    /// 指定口音朗读（词典卡的英音 / 美音）
    func speak(_ text: String, localeID: String) {
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: localeID)
        synth.speak(utterance)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}
