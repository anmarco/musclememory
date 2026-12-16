import CoreGraphics
import Foundation

/// Converte `TapAction` em eventos de mouse reais (CGEvent).
public final class EventEmitter {
    /// Marca colocada nos eventos que nós postamos, para o event tap reconhecê-los.
    public static let marker: Int64 = 0x4D4D_5259 // "MMRY"

    private let source = CGEventSource(stateID: .hidSystemState)

    public init() {}

    public func post(_ action: TapAction) {
        let location = CGEvent(source: nil)?.location ?? .zero
        let (button, count, isDown): (MouseButton, Int, Bool) = {
            switch action {
            case .press(let b, let c): return (b, c, true)
            case .release(let b, let c): return (b, c, false)
            }
        }()

        let type: CGEventType
        let cgButton: CGMouseButton
        switch button {
        case .left:
            type = isDown ? .leftMouseDown : .leftMouseUp
            cgButton = .left
        case .right:
            type = isDown ? .rightMouseDown : .rightMouseUp
            cgButton = .right
        case .middle:
            type = isDown ? .otherMouseDown : .otherMouseUp
            cgButton = .center
        }

        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: location, mouseButton: cgButton) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
    }
}
