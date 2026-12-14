import Foundation
import Observation
import SwiftUI

@MainActor @Observable final class AppLanguage {
    static let shared = AppLanguage()
    var value = LanguageSelection.system.resolve(Locale.preferredLanguages)
}

/// Display-only translation. Callers must use Text(verbatim:) for user-authored
/// names, notes, captions, addresses and summaries. Stored choices stay canonical.
@MainActor enum AppCopy {
    static let translations: [String: String] = {
        guard let url = Bundle.main.url(forResource: "AppCopy", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return value.merging([
            "房源点数": "Property credits",
            "房源会员": "Property membership",
            "会员购买记录无效，请恢复购买": "Invalid membership record. Restore purchases.",
            "会员方案暂不可用，请稍后重试": "Membership plans are unavailable. Try again later.",
            "价格已更新，请确认后重新购买": "The price has changed. Review it before purchasing again.",
            "请重新加载会员方案": "Please reload the membership plans.",
            "房源点数不足，请先开通会员": "You’re out of credits. Choose a membership to continue.",
            "请使用购买时的 App Store 账号恢复购买": "Restore purchases with the App Store account used to make the purchase.",
            "房源点数记录读取失败，请保留本机数据": "Unable to read property credits. Please keep the local data.",
            "请使用购买时的 App Store 账号恢复点数": "Restore purchases with the App Store account used to purchase credits."
        ]) { _, updated in updated }
    }()
    private struct Template {
        let pattern: NSRegularExpression
        let target: String
        let tokens: [String]
    }
    private static let templates: [Template] = translations.keys.filter { $0.contains("{v") }.sorted { $0.count > $1.count }.compactMap { source in
        guard let matcher = try? NSRegularExpression(pattern: #"\{v\d+\}"#) else { return nil }
        let range = NSRange(source.startIndex..., in: source)
        let matches = matcher.matches(in: source, range: range)
        var pattern = "^", cursor = source.startIndex, tokens: [String] = []
        for match in matches {
            guard let r = Range(match.range, in: source) else { continue }
            pattern += NSRegularExpression.escapedPattern(for: String(source[cursor..<r.lowerBound])) + "(.*?)"
            tokens.append(String(source[r])); cursor = r.upperBound
        }
        pattern += NSRegularExpression.escapedPattern(for: String(source[cursor...])) + "$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators), let target = translations[source] else { return nil }
        return Template(pattern: regex, target: target, tokens: tokens)
    }
    private static let fragments = translations.keys.filter { !$0.contains("{v") && $0.count > 1 }.sorted { $0.count > $1.count }

    static func text(_ source: String, language: SupportedLanguage? = nil, translatingArguments: Bool = false) -> String {
        guard (language ?? AppLanguage.shared.value) == .english else { return source }
        if source == "1 个问题" { return "1 Issue" }
        return translate(source, depth: 0, translatingArguments: translatingArguments)
    }
    private static func translate(_ source: String, depth: Int, translatingArguments: Bool = false) -> String {
        if let exact = translations[source] { return exact }
        guard source.range(of: #"[\u3400-\u9fff]"#, options: .regularExpression) != nil else { return source }
        for template in templates {
            if let match = template.pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) {
                var result = template.target
                for (i, token) in template.tokens.enumerated() {
                    if let range = Range(match.range(at: i + 1), in: source) {
                        result = result.replacingOccurrences(of: token, with: translatingArguments ? translate(String(source[range]), depth: depth + 1) : String(source[range]))
                    }
                }
                return result
            }
        }
        // Some canonical labels are assembled from a translated label and a
        // translated suffix (counts, multiple choice, units). Never write back.
        guard depth < 8 else { return source }
        for fragment in fragments {
            if source.hasPrefix(fragment) { return translations[fragment]! + translate(String(source.dropFirst(fragment.count)), depth: depth + 1) }
            if source.hasSuffix(fragment) { return translate(String(source.dropLast(fragment.count)), depth: depth + 1) + translations[fragment]! }
        }
        return source
    }
    static var shareCoverURL: URL? {
        let english = AppLanguage.shared.value == .english
        return Bundle.main.url(forResource: english ? "InspectionShareCover-en" : "InspectionShareCover", withExtension: english ? "png" : "jpg")
    }
    static func fieldLabel(_ source: String, id: String) -> String {
        id.hasPrefix("cost_") ? source : text(source)
    }
    static func comparisonValue(_ row: JSONValue, index: Int) -> String {
        if AppLanguage.shared.value == .chinese {
            guard row["values"].array.indices.contains(index) else { return "" }
            let value = row["values"].array[index].string
            return row["currency"].bool && value.hasPrefix("CNY ") ? String(value.dropFirst(4)) + " 元" : value
        }
        let choices = row["choices"].array
        if choices.indices.contains(index), !choices[index].array.isEmpty {
            return choices[index].array.map { choice in
                let label = choice["localized"].bool ? text(choice["label"].string) : choice["label"].string
                return label + (choice["detail"].string.isEmpty ? "" : ": " + choice["detail"].string)
            }.joined(separator: AppLanguage.shared.value == .english ? ", " : "、")
        }
        let values = row["values"].array, flags = row["localized"].array
        guard values.indices.contains(index) else { return "" }
        return flags.indices.contains(index) && flags[index].bool ? text(values[index].string) : values[index].string
    }
    static func monthlyRent(_ amount: String, currency: String) -> String {
        guard !amount.isEmpty else { return text("租金待填写") }
        if AppLanguage.shared.value == .chinese && currency == "CNY" { return "\(amount) 元/月" }
        return text("\(currency) \(amount) / 月")
    }
    static func moneyLabel(_ source: String, currency: String, verbatim: Bool = false) -> String {
        let code = CurrencyCatalog.codes.contains(currency) ? currency : "CNY"
        let unit = AppLanguage.shared.value == .chinese && code == "CNY" ? "元" : code
        if verbatim { return source + "（\(unit)）" }
        let value = text(source)
        if AppLanguage.shared.value == .english, value.contains("CNY") {
            return value.replacingOccurrences(of: "CNY", with: code)
        }
        if value.contains("（元") { return value.replacingOccurrences(of: "（元", with: "（" + unit) }
        return value + "（\(unit)）"
    }
    static func searchTerms(_ query: String) -> [String] {
        guard AppLanguage.shared.value == .english, !query.isEmpty else { return [] }
        return translations.filter { !$0.key.contains("{v") && $0.value.localizedCaseInsensitiveContains(query) }.map(\.key)
    }
}

@MainActor func AppText(_ value: String) -> Text { Text(verbatim: AppCopy.text(value)) }
