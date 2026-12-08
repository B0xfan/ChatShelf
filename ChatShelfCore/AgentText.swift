import Foundation
import NaturalLanguage

/// Checks on text going to and coming from agents.
enum AgentText {
    static let hiddenLink = "[sign-in link hidden]"
    private static let signIn = try! NSRegularExpression(
        pattern: #"(?:https?://)?(?:www\.)?playapages\.com/me/in\?(?:[^\s#]*&)?t=[0-9a-z_-]{16,}"#, options: .caseInsensitive)

    /// Playa Pages' one-time sign-in links, hidden everywhere in an agent's answer, so a helper steered by a stranger's
    /// message can't pass one on. The app's own screens and John's sending keep them.
    static func hidingSignInLinks(_ value: Any) -> Any {
        switch value {
        case let text as String:
            return signIn.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: hiddenLink)
        case let list as [Any]:
            return list.map(hidingSignInLinks)
        case let object as [String: Any]:
            return object.mapValues(hidingSignInLinks)
        default:
            return value
        }
    }

    /// True only when the text is clearly in another language. Short text ("ok", "Está bien"), emoji, links, numbers,
    /// a placeholder such as "[photo]" and a message with English in it (John's bilingual ones) never count.
    static func clearlyNotEnglish(_ text: String) -> Bool {
        let plain = text.replacingOccurrences(of: #"^\[[^\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\S*(https?://|www\.)\S*"#, with: " ", options: .regularExpression)
        let words = plain.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count > 1 }
        guard words.count >= 3 else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(words.joined(separator: " "))
        let guesses = recognizer.languageHypotheses(withMaximum: 3)
        guard let top = guesses.max(by: { $0.value < $1.value }), top.key != .english else { return false }
        return top.value >= 0.6 && (guesses[.english] ?? 0) < 0.2
    }
}
