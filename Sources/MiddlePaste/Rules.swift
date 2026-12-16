import CoreGraphics

/// Decisões puras do colar com o botão do meio (testadas em Tests/).
public enum PrimaryRules {
    /// Quanto o cursor precisa andar entre o down e o up para contar como arrasto.
    public static let dragThreshold: Double = 3

    /// O botão esquerdo soltou: pode ter terminado uma seleção? Arrasto, duplo
    /// ou triplo clique.
    public static func mouseUpMaySelect(clickState: Int64, from: CGPoint?, to: CGPoint) -> Bool {
        if clickState >= 2 { return true }
        guard let from else { return false }
        return hypot(to.x - from.x, to.y - from.y) > dragThreshold
    }

    // Códigos de tecla (layout-independentes para estas).
    static let navigationKeys: Set<Int64> = [
        123, 124, 125, 126, // setas
        115, 119,           // Home, End
        116, 121,           // Page Up, Page Down
    ]
    static let keyA: Int64 = 0

    /// Uma tecla que muda a seleção: Shift + navegação (com ou sem ⌥/⌘) ou ⌘A.
    public static func keyMaySelect(keyCode: Int64, flags: CGEventFlags) -> Bool {
        if flags.contains(.maskShift) && navigationKeys.contains(keyCode) { return true }
        if keyCode == keyA && flags.contains(.maskCommand)
            && flags.isDisjoint(with: [.maskShift, .maskControl, .maskAlternate]) { return true }
        return false
    }

    /// Apps que já colam com o botão do meio por conta própria (terminais que
    /// seguem o X11, o próprio X11). Neles o clique do meio passa direto.
    static let nativeMiddlePasteApps: Set<String> = [
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "com.github.wez.wezterm",
        "org.xquartz.X11",
        "org.macosforge.xquartz.X11",
    ]

    /// O app já tem colar com o botão do meio próprio?
    public static func hasNativeMiddlePaste(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return nativeMiddlePasteApps.contains(bundleID)
    }

    /// Papéis de acessibilidade que aceitam texto colado.
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    /// Papéis que nunca são alvo, mesmo com a seleção configurável (página web,
    /// texto fixo, link): ali o clique do meio segue para o app.
    static let nonTextRoles: Set<String> = ["AXWebArea", "AXStaticText", "AXLink", "AXImage"]

    /// O elemento sob o cursor aceita texto? `selectedRangeSettable` cobre
    /// editores com papel genérico (ex.: `AXGroup` com contenteditable).
    public static func isTextTarget(role: String?, selectedRangeSettable: Bool) -> Bool {
        if let role, textRoles.contains(role) { return true }
        if let role, nonTextRoles.contains(role) { return false }
        return selectedRangeSettable
    }
}
