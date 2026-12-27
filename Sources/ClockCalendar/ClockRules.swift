import CoreGraphics

/// Decisões puras do calendário no relógio (testadas em Tests/).
public enum ClockRules {
    public enum ClickAction: Equatable, Sendable {
        /// Abre (ou fecha) o nosso painel e engole o clique.
        case togglePanel
        /// Deixa o clique abrir a Central de Notificações do macOS.
        case notificationCenter
        /// Não é conosco: segue intacto.
        case passThrough
    }

    /// `AXIdentifier` do relógio na barra de menus.
    static let clockIdentifier = "com.apple.menuextra.clock"

    public static func isClock(identifier: String?) -> Bool {
        identifier == clockIdentifier
    }

    /// Sem modificador abre o painel; só ⌥ vai para a Central. O resto passa
    /// (⌘ + arrastar reorganiza a barra, ⌃ + clique é o clique direito).
    public static func action(flags: CGEventFlags) -> ClickAction {
        let pressed = flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        if pressed.isEmpty { return .togglePanel }
        return pressed == .maskAlternate ? .notificationCenter : .passThrough
    }
}
