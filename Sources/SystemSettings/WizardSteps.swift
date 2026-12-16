import Foundation

/// Um ajuste do sistema (liga/desliga) mostrado no assistente.
public struct TrackpadSetting: Identifiable, Sendable {
    public enum Importance: Int, Sendable, Comparable {
        /// Conflita com o MuscleMemory: o assistente corrige, sem escolha.
        case required
        /// Opinião do app para quem vem do Linux: já vem marcado, dá para recusar.
        case recommended

        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public let id: String
    public let title: String
    public let detail: String
    public let importance: Importance
    /// Valor que o assistente aplica.
    public let recommended: Bool
    /// Valor do sistema quando a chave não existe.
    let fallback: Bool
    let keys: [PrefKey]

    /// Ligado se qualquer uma das chaves estiver ligada.
    public func currentValue() -> Bool {
        let values = keys.compactMap { Prefs.decode(Prefs.read($0), $0.encoding) }
        if values.isEmpty { return fallback }
        return values.contains(.bool(true))
    }

    public var isSatisfied: Bool { currentValue() == recommended }
}

/// Os ajustes conhecidos e as operações de aplicar e reverter.
public enum TrackpadSettings {
    private static let mt = "com.apple.AppleMultitouchTrackpad"
    private static let bt = "com.apple.driver.AppleBluetoothMultitouch.trackpad"

    /// Mesma chave no trackpad embutido e no Magic Trackpad.
    private static func both(_ key: String, _ enc: PrefKey.Encoding = .bool) -> [PrefKey] {
        [PrefKey(mt, key, enc), PrefKey(bt, key, enc)]
    }

    public static let all: [TrackpadSetting] = [
        TrackpadSetting(
            id: "tapToClick",
            title: String(localized: "“Tocar para clicar” do macOS"),
            detail: String(localized: "O MuscleMemory faz o toque para clicar no estilo Linux. Com o do macOS ligado junto, cada toque vira dois cliques e o toque-e-arrasta falha."),
            importance: .required, recommended: false, fallback: false,
            keys: both("Clicking") + [
                PrefKey(nil, "com.apple.mouse.tapBehavior", host: .current, .int(on: 1)),
                PrefKey(nil, "com.apple.mouse.tapBehavior", .int(on: 1)),
            ]
        ),
        TrackpadSetting(
            id: "threeFingerTap",
            title: String(localized: "Pesquisar com toque de 3 dedos"),
            detail: String(localized: "O toque com 3 dedos é um clique do MuscleMemory, então o “Pesquisar e detectores de dados” sai desse gesto."),
            importance: .required, recommended: false, fallback: false,
            keys: both("TrackpadThreeFingerTapGesture", .int(on: 2)) + [
                PrefKey(nil, "com.apple.trackpad.threeFingerTapGesture", host: .current, .int(on: 2)),
            ]
        ),
        TrackpadSetting(
            id: "nativeDragging",
            title: String(localized: "Arrastar com 3 dedos / arrasto da Acessibilidade"),
            detail: String(localized: "O MuscleMemory faz o toque-e-arrasta. Os arrastos nativos disputam os mesmos toques e deixam o botão preso."),
            importance: .required, recommended: false, fallback: false,
            keys: both("TrackpadThreeFingerDrag") + both("Dragging") + both("DragLock") + [
                PrefKey(nil, "com.apple.trackpad.threeFingerDragGesture", host: .current),
            ]
        ),
        TrackpadSetting(
            id: "smartZoom",
            title: String(localized: "Smart Zoom (toque duplo com 2 dedos)"),
            detail: String(localized: "Dois cliques direitos seguidos (toque com 2 dedos, duas vezes) disparariam o zoom."),
            importance: .required, recommended: false, fallback: true,
            keys: both("TrackpadTwoFingerDoubleTapGesture", .int(on: 1)) + [
                PrefKey(nil, "com.apple.trackpad.twoFingerDoubleTapGesture", host: .current, .int(on: 1)),
            ]
        ),
        TrackpadSetting(
            id: "secondaryClick",
            title: String(localized: "Apertar com 2 dedos = clique direito"),
            detail: String(localized: "Igual ao “clickfinger” do Linux: apertar o trackpad com 2 dedos abre o menu de contexto."),
            importance: .recommended, recommended: true, fallback: true,
            keys: both("TrackpadRightClick") + [
                PrefKey(nil, "com.apple.trackpad.enableSecondaryClick", host: .current),
            ]
        ),
        TrackpadSetting(
            id: "forceClick",
            title: String(localized: "Desligar o Force Click"),
            detail: String(localized: "Apertar com mais força abre “Pesquisar” ou a pré-visualização. Isso não existe no Linux e dispara sem querer quando você clica firme."),
            importance: .recommended, recommended: false, fallback: true,
            keys: [PrefKey(nil, "com.apple.trackpad.forceClick")] + both("ForceSuppressed", .inverted)
        ),
    ]

    // MARK: - Aplicar / reverter

    private static let backupKey = "systemSettingsBackup"
    private static let absent = "__absent__"

    /// Grava os valores pedidos (só os que mudam), guardando os originais na
    /// primeira vez para o “Reverter tudo”.
    public static func apply(_ changes: [String: Bool]) {
        var backup = UserDefaults.standard.dictionary(forKey: backupKey) ?? [:]
        for setting in all {
            guard let value = changes[setting.id], value != setting.currentValue() else { continue }
            for k in setting.keys {
                if backup[k.id] == nil { backup[k.id] = Prefs.read(k) ?? absent }
                Prefs.write(k, Prefs.encode(.bool(value), k.encoding))
            }
        }
        UserDefaults.standard.set(backup, forKey: backupKey)
        Prefs.activate()
    }

    public static var hasBackup: Bool {
        !(UserDefaults.standard.dictionary(forKey: backupKey) ?? [:]).isEmpty
    }

    /// Volta todas as chaves que o wizard alterou para os valores originais.
    public static func revertAll() {
        let backup = UserDefaults.standard.dictionary(forKey: backupKey) ?? [:]
        for (id, original) in backup {
            // Pelo id, para também voltar chaves de ajustes que saíram da lista.
            guard let k = PrefKey(id: id) else { continue }
            Prefs.write(k, (original as? String) == absent ? nil : original)
        }
        UserDefaults.standard.removeObject(forKey: backupKey)
        Prefs.activate()
    }

    /// Ajustes obrigatórios que ainda não estão no valor certo.
    public static var conflicts: [TrackpadSetting] {
        all.filter { $0.importance == .required && !$0.isSatisfied }
    }

    public static var hasConflicts: Bool { !conflicts.isEmpty }

    /// Corrige todos os conflitos.
    public static func fixConflicts() {
        apply(Dictionary(uniqueKeysWithValues: conflicts.map { ($0.id, $0.recommended) }))
    }
}
