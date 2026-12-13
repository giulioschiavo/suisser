import Foundation

let sgItalian = (ProcessInfo.processInfo.environment["SUISSER_LANGUAGE"] ?? Locale.preferredLanguages.first ?? "en").hasPrefix("it")
func SG(_ italian: String, _ english: String) -> String { sgItalian ? italian : english }
private let sgTranslations: [String: String] = {
    guard let url = Bundle.main.url(forResource: "translations", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let values = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
    return values
}()

// Used only at display boundaries. Persisted state identifiers and filenames stay intact.
func SGText(_ text: String) -> String {
    if sgItalian {
        return sgTranslations.first(where: { $0.value == text })?.key ?? text
    }
    if let translated = sgTranslations[text] { return translated }
    for (source, target) in sgTranslations where source.contains("%s") || source.contains("%d") {
        let pieces = source.components(separatedBy: "%s").flatMap { $0.components(separatedBy: "%d") }
        let pattern = "^" + pieces.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "(.*?)") + "$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
        var result = target
        for index in 1..<match.numberOfRanges {
            guard let range = Range(match.range(at: index), in: text),
                  let slot = result.range(of: "%s") ?? result.range(of: "%d") else { continue }
            result.replaceSubrange(slot, with: text[range])
        }
        return result
    }
    return text
}
