import Foundation

public enum Idioma: String, CaseIterable, Codable, Sendable {
    case pt, en
    nonisolated(unsafe) public static var atual: Idioma =
        Locale.preferredLanguages.isEmpty || Locale.preferredLanguages.contains { $0.hasPrefix("pt") } ? .pt : .en
    public var locale: Locale { Locale(identifier: self == .pt ? "pt_BR" : "en_US") }
}

/// Texto nas duas línguas; resolve na hora de mostrar, então trocar o idioma vale na hora.
public struct Frase: Hashable, Sendable, ExpressibleByStringLiteral {
    public let pt: String, en: String
    public init(_ pt: String, _ en: String) { self.pt = pt; self.en = en }
    public init(stringLiteral v: String) { pt = v; en = v }
    public init(_ v: String) { pt = v; en = v }
    public var s: String { Idioma.atual == .pt ? pt : en }
}

public func T(_ pt: String, _ en: String) -> String { Idioma.atual == .pt ? pt : en }

public enum Fmt {
    /// Base 1000, como o Finder.
    public static func partes(_ bytes: Int64) -> (String, String) {
        let b = Double(max(0, bytes))
        let (v, u): (Double, String) =
            b >= 1e12
            ? (b / 1e12, "TB")
            : b >= 1e9
                ? (b / 1e9, "GB")
                : b >= 1e6 ? (b / 1e6, "MB") : b >= 1e3 ? (b / 1e3, "KB") : (b, "B")
        let casas = u == "GB" || u == "TB" ? (v >= 100 ? 1 : 2) : (u == "MB" && v < 10 ? 1 : 0)
        return (String(format: "%.\(casas)f", locale: Idioma.atual.locale, v), u)
    }
    public static func bytes(_ b: Int64) -> String { let p = partes(b); return p.0 + " " + p.1 }
    public static func numero(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Idioma.atual.locale
        return f.string(from: n as NSNumber) ?? "\(n)"
    }
    public static func relativo(_ d: Date?) -> String {
        guard let d, d.timeIntervalSince1970 > 0 else { return "—" }
        let f = RelativeDateTimeFormatter(); f.locale = Idioma.atual.locale; f.unitsStyle = .full
        return f.localizedString(for: min(d, Date()), relativeTo: Date())
    }
    public static func data(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Idioma.atual.locale; f.dateStyle = .medium; f.timeStyle = .short
        return f.string(from: d)
    }
    public static func itens(_ n: Int) -> String { n == 1 ? T("1 item", "1 item") : numero(n) + T(" itens", " items") }
}
