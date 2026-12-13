import AVFAudio
import Combine
import Foundation
import HanGraphCore

@MainActor
final class MandarinSpeech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private static let language = "zh-CN"
    private let synthesizer = AVSpeechSynthesizer()
    private let session = AVAudioSession.sharedInstance()
    private lazy var voice: AVSpeechSynthesisVoice? = {
        let preferred = AVSpeechSynthesisVoice(language: Self.language)
        let candidates = [preferred].compactMap { $0 } + AVSpeechSynthesisVoice.speechVoices()
        return candidates.filter {
            $0.language == Self.language && $0.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice])
        }.max { $0.quality.rawValue < $1.quality.rawValue }
    }()
    private var activeUtterance: ObjectIdentifier?
    @Published private(set) var sentenceID: String?

    override init() {
        super.init()
        synthesizer.usesApplicationAudioSession = true
        synthesizer.delegate = self
    }

    var isAvailable: Bool {
        voice?.language == Self.language
    }

    func speak(_ text: String, syllables: [String], sentenceID: String? = nil) throws {
        guard let voice, voice.language == Self.language else { return }
        if let sentenceID, sentenceID == self.sentenceID {
            stop()
            return
        }
        if activeUtterance == nil {
            try session.setCategory(.playback, options: [.duckOthers])
            try session.setActive(true)
        } else {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let phrase = NSMutableAttributedString(string: text)
        for hint in MandarinSpeechHint.hints(text: text, syllables: syllables) {
            phrase.addAttribute(NSAttributedString.Key(rawValue: AVSpeechSynthesisIPANotationAttribute),
                                value: hint.ipa, range: hint.range)
        }
        let utterance = AVSpeechUtterance(attributedString: phrase)
        utterance.voice = voice
        utterance.prefersAssistiveTechnologySettings = false
        utterance.rate = sentenceID == nil ? AVSpeechUtteranceDefaultSpeechRate * 0.80 : AVSpeechUtteranceDefaultSpeechRate
        utterance.volume = 1
        utterance.preUtteranceDelay = 0.10
        activeUtterance = ObjectIdentifier(utterance)
        self.sentenceID = sentenceID
        synthesizer.speak(utterance)
    }

    func stop() {
        guard activeUtterance != nil else { return }
        activeUtterance = nil
        sentenceID = nil
        synthesizer.stopSpeaking(at: .immediate)
        releaseSession()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance))
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance))
    }

    private nonisolated func finish(_ utterance: ObjectIdentifier) {
        Task { @MainActor in
            guard activeUtterance == utterance else { return }
            activeUtterance = nil
            sentenceID = nil
            releaseSession()
        }
    }

    private func releaseSession() {
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
    }
}
