import Foundation

enum Language: String, CaseIterable {
    case system
    case chinese = "zh-Hans"
    case english = "en"

    func resolved(_ preferences: [String] = Locale.preferredLanguages) -> Language {
        guard self == .system else {return self}
        for preference in preferences {
            switch Locale(identifier:preference).language.languageCode?.identifier {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }
}

/// Use an explicit bundle so changing the app language doesn't require a relaunch.
/// Category IDs and persisted preferences retain their original values in either language.
struct Translations {
    let language: Language
    private let bundle: Bundle?
    init(_ requested: Language, root: URL? = Bundle.main.resourceURL) {
        let effective = requested.resolved()
        language = effective
        bundle = root.flatMap { Bundle(url:$0.appendingPathComponent(effective.rawValue+".lproj")) }
    }
    func callAsFunction(_ key: String) -> String {
        bundle?.localizedString(forKey:key,value:key,table:"Localizable") ?? key
    }
    func callAsFunction(_ key: String, _ value: CVarArg) -> String {
        String(format: self(key), locale: Locale(identifier:language.rawValue), arguments: [value])
    }
    func category(_ type:String) -> String {
        let prefix="复查 · "
        if type.hasPrefix(prefix) {return self("复查 · %@",self(String(type.dropFirst(prefix.count))))}
        return self(type)
    }
    func hint(_ mark: Mark) -> String {
        var parts=[self(mark.reason)]
        if !mark.manual && !mark.discovered {
            parts.append(self("%ld 分",mark.score))
            if mark.fixed {parts.append(self("手动选择"))}
        }
        return parts.joined(separator:" · ")
    }
    func notes(_ keys:[String]) -> String {
        keys.map {self($0)}.joined(separator:" · ")
    }
}
