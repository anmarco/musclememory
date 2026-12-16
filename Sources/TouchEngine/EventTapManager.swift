import CoreGraphics
import Foundation

/// Event tap de sessão. Faz quatro coisas:
/// 1. Converte `mouseMoved` em `leftMouseDragged` enquanto o engine segura o
///    botão esquerdo (o cursor continua sendo movido pelo sistema).
/// 2. Avisa o engine de cliques físicos, para não gerar tap junto.
/// 3. Descarta os cliques do "Tocar para clicar" do macOS, se ele ainda
///    estiver ativo (a mudança só vale depois de encerrar a sessão), para cada
///    toque não virar dois cliques.
/// 4. Avisa o engine de teclas, para o disable-while-typing.
///
/// Precisa da permissão de Acessibilidade.
final class EventTapManager {
    struct Hooks {
        /// Botão esquerdo virtual pressionado? Devolve o clickCount ou nil.
        var heldLeftClickCount: () -> Int?
        /// Um clique que não é nosso chegou agora: é do tap-to-click do macOS?
        var isSystemTapClick: () -> Bool
        var systemTapDetected: () -> Void
        var physicalButton: () -> Void
        var keyPressed: () -> Void
    }

    private let hooks: Hooks
    /// Botões cujo mouseDown foi descartado: o mouseUp também precisa ser.
    private var swallowedUps: Set<UInt32> = []
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(hooks: Hooks) {
        self.hooks = hooks
    }

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Cria o tap no run loop principal. Falha sem permissão de Acessibilidade.
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseUp, .rightMouseUp, .otherMouseUp, .keyDown,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> CGEvent? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return event

        case .mouseMoved:
            if let count = hooks.heldLeftClickCount() {
                event.type = .leftMouseDragged
                event.setIntegerValueField(.mouseEventButtonNumber, value: 0)
                event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            }
            return event

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard !isOurs(event) else { return event }
            if hooks.isSystemTapClick() {
                swallowedUps.insert(Self.upType(for: type).rawValue)
                hooks.systemTapDetected()
                return nil
            }
            hooks.physicalButton()
            return event

        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            if !isOurs(event), swallowedUps.remove(type.rawValue) != nil { return nil }
            return event

        case .keyDown:
            // Atalhos (⌘, ⌃, ⌥) não contam como digitação; Shift conta (libinput).
            if event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) {
                hooks.keyPressed()
            }
            return event

        default:
            return event
        }
    }

    /// Postado por algum módulo do app: todas as marcas começam com "MM"
    /// (`EventEmitter.marker`, `MiddlePaste.marker`). Sem isso, o clique que o
    /// colar com o botão do meio posta logo depois de um toque seria tomado
    /// pelo tap-to-click do macOS e descartado.
    private func isOurs(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) >> 16 == EventEmitter.marker >> 16
    }

    private static func upType(for down: CGEventType) -> CGEventType {
        switch down {
        case .leftMouseDown: return .leftMouseUp
        case .rightMouseDown: return .rightMouseUp
        default: return .otherMouseUp
        }
    }
}

private func eventTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let manager = Unmanaged<EventTapManager>.fromOpaque(refcon).takeUnretainedValue()
    guard let result = manager.handle(type: type, event: event) else { return nil }
    return Unmanaged.passUnretained(result)
}
