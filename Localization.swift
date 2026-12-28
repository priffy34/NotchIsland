import Foundation

/// Localize product-owned UI only. Never pass track metadata, lyrics, file names,
/// clipboard content, or externally supplied notification text to this helper.
enum L10n {
    private static let resources: Bundle? = {
        guard Bundle.main.url(forResource: "en", withExtension: "lproj") != nil else { return nil }
        let preferred = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
        let language = preferred.lowercased().hasPrefix("ru") ? "ru" : "en"
        return Bundle.main.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:))
    }()
    static func t(_ key: String) -> String {
        resources?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
    static func format(_ key: String, _ values: CVarArg...) -> String {
        String(format: t(key), arguments: values)
    }
}

extension Badge {
    var displayTitle: String {
        isLive || id.hasPrefix("order.") ? title : L10n.t(title)
    }
    var displayDetail: String {
        if isLive && detail.isEmpty {return L10n.t("Нет данных")}
        guard !isLive, !id.hasPrefix("order.") else { return detail }
        if id=="code",detail.hasPrefix("В работе · ") {
            return L10n.t("В работе · ")+detail.dropFirst("В работе · ".count)
        }
        return L10n.t(detail)
    }
    var displaySource: String {
        isLive ? L10n.t("Эфир активности macOS") : L10n.t(source)
    }
    var displayCompactText: String {
        if (isLive && detail.isEmpty) || (id=="code" && detail.hasPrefix("В работе · ")) {return displayDetail}
        return isLive || id.hasPrefix("order.") ? compactText : L10n.t(compactText)
    }
}
