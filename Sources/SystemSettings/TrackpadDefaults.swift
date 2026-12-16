import Foundation

/// Uma chave de preferência do sistema (o que `defaults read/write` mexe).
public struct PrefKey: Hashable, Sendable {
    public enum Host: String, Sendable { case any, current }
    public enum Encoding: Hashable, Sendable {
        case bool
        /// Booleano gravado como inteiro: `on` quando ligado, 0 quando desligado.
        case int(on: Int)
        /// Booleano gravado ao contrário (ex.: `ForceSuppressed`).
        case inverted
        case double
    }

    /// Domínio; `nil` = domínio global (NSGlobalDomain).
    public var domain: String?
    public var key: String
    public var host: Host
    public var encoding: Encoding

    public init(_ domain: String?, _ key: String, host: Host = .any, _ encoding: Encoding = .bool) {
        self.domain = domain
        self.key = key
        self.host = host
        self.encoding = encoding
    }

    var id: String { "\(domain ?? "NSGlobalDomain")|\(key)|\(host.rawValue)" }

    /// Reconstrói a chave a partir de `id` (a codificação não importa para gravar o valor bruto).
    init?(id: String) {
        let parts = id.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let host = Host(rawValue: parts[2]) else { return nil }
        self.init(parts[0] == "NSGlobalDomain" ? nil : parts[0], parts[1], host: host)
    }

    fileprivate var cfApp: CFString { (domain as CFString?) ?? kCFPreferencesAnyApplication }
    fileprivate var cfHost: CFString { host == .current ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost }
}

/// Leitura e escrita direta das preferências via CFPreferences (passa pelo cfprefsd,
/// igual ao `defaults`).
enum Prefs {
    static func read(_ k: PrefKey) -> Any? {
        CFPreferencesCopyValue(k.key as CFString, k.cfApp, kCFPreferencesCurrentUser, k.cfHost)
    }

    static func write(_ k: PrefKey, _ value: Any?) {
        CFPreferencesSetValue(k.key as CFString, value as CFPropertyList?, k.cfApp, kCFPreferencesCurrentUser, k.cfHost)
        CFPreferencesSynchronize(k.cfApp, kCFPreferencesCurrentUser, k.cfHost)
    }

    static func decode(_ raw: Any?, _ encoding: PrefKey.Encoding) -> SettingValue? {
        guard let raw else { return nil }
        switch encoding {
        case .bool, .int, .inverted:
            let b: Bool
            if let v = raw as? Bool { b = v } else if let n = raw as? NSNumber { b = n.intValue != 0 } else { return nil }
            return .bool(encoding == .inverted ? !b : b)
        case .double:
            if let n = raw as? NSNumber { return .double(n.doubleValue) }
            if let s = raw as? String, let d = Double(s) { return .double(d) }
            return nil
        }
    }

    static func encode(_ value: SettingValue, _ encoding: PrefKey.Encoding) -> Any {
        switch (value, encoding) {
        case (.bool(let b), .bool): return b
        case (.bool(let b), .int(let on)): return b ? on : 0
        case (.bool(let b), .inverted): return !b
        case (.double(let d), _): return d
        case (.bool(let b), .double): return b ? 1.0 : 0.0
        }
    }

    /// Faz o sistema reler as preferências de trackpad/mouse sem logout, quando possível.
    static func activate() {
        let tool = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
        guard FileManager.default.isExecutableFile(atPath: tool) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = ["-u"]
        try? p.run()
        p.waitUntilExit()
    }
}

public enum SettingValue: Equatable, Sendable {
    case bool(Bool)
    case double(Double)

    public var boolValue: Bool { if case .bool(let b) = self { return b }; return false }
    public var doubleValue: Double { if case .double(let d) = self { return d }; return 0 }
}
