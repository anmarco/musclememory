import AppKit
import ApplicationServices
import CoreGraphics
import os

/// Clique no relógio da barra de menus, para abrir um calendário no lugar da
/// Central de Notificações.
///
/// O relógio é achado pela Acessibilidade, só quando o clique cai na barra de
/// menus. Se não for reconhecido, o clique segue normal para o macOS.
public final class ClockClick: @unchecked Sendable {
    public static let shared = ClockClick()

    static let log = Logger(subsystem: "io.github.anmarco.musclememory", category: "clock")

    /// Clique no relógio, com o frame dele (origem no canto superior esquerdo
    /// da tela principal, como no CoreGraphics). Chamado no main thread.
    public var onClick: ((CGRect) -> Void)?

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// O que fazer com o mouseUp do clique que já tratamos. Só no main thread.
    private var pendingUp: ClockRules.ClickAction?

    private let systemWide = AXUIElementCreateSystemWide()

    private init() {
        // Um processo travado não pode segurar os cliques na barra.
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
    }

    public var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Chamar no main thread. Falha sem permissão de Acessibilidade.
    @discardableResult
    public func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        // No fim da fila: o `EventTapManager` precisa descartar antes os cliques
        // repetidos do "Tocar para clicar", senão o painel abriria e fecharia.
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: clockTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Self.log.info("calendário no relógio ligado")
        return true
    }

    /// Chamar no main thread.
    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        pendingUp = nil
        Self.log.info("calendário no relógio desligado")
    }

    // MARK: - Event tap

    fileprivate func handle(type: CGEventType, event: CGEvent) -> CGEvent? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            pendingUp = nil
            return event

        case .leftMouseDown:
            pendingUp = nil
            let action = ClockRules.action(flags: event.flags)
            guard action != .passThrough,
                  let frame = clockFrame(at: event.location) else { return event }
            pendingUp = action
            if action == .notificationCenter { return withoutOption(event) }
            // Fora do callback, para não segurar o tap enquanto o painel abre.
            DispatchQueue.main.async { [unowned self] in self.onClick?(frame) }
            return nil

        case .leftMouseUp:
            defer { pendingUp = nil }
            switch pendingUp {
            case .togglePanel: return nil
            case .notificationCenter: return withoutOption(event)
            default: return event
            }

        default:
            return event
        }
    }

    /// Para o macOS, ⌥ + clique no relógio é outro atalho: sem o ⌥ ele vira o
    /// clique comum, que abre a Central de Notificações.
    private func withoutOption(_ event: CGEvent) -> CGEvent {
        event.flags.remove(.maskAlternate)
        return event
    }

    // MARK: - Achar o relógio

    /// Faixa da barra de menus que contém o ponto. Filtro barato, para só
    /// consultar a Acessibilidade em cliques na barra.
    private func menuBar(at point: CGPoint) -> CGRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        for screen in NSScreen.screens {
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY,
                             screen.safeAreaInsets.top, NSStatusBar.system.thickness)
            let bar = CGRect(x: screen.frame.minX, y: primary.frame.maxY - screen.frame.maxY,
                             width: screen.frame.width, height: height)
            if bar.contains(point) { return bar }
        }
        return nil
    }

    /// Frame do relógio, se for ele que está no ponto.
    private func clockFrame(at point: CGPoint) -> CGRect? {
        guard let bar = menuBar(at: point) else { return nil }
        // O relógio é mais baixo que a barra, mas o macOS aceita o clique na
        // altura toda. Nas bordas (cursor encostado no topo da tela) o ponto
        // não cai nele: tenta de novo na mesma coluna, no meio da barra.
        guard let clock = clock(at: point) ?? clock(at: CGPoint(x: point.x, y: bar.midY)) else { return nil }
        return frame(of: clock)
    }

    private func clock(at point: CGPoint) -> AXUIElement? {
        var hit: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit)
        guard result == .success, let hit else {
            Self.log.info("nada na barra em \(point.x),\(point.y): erro \(result.rawValue)")
            return nil
        }
        // O ponto pode cair num filho do relógio (o texto dentro dele).
        var current = hit
        for _ in 0...3 {
            if isClock(current) { return current }
            guard let parent = value(current, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            current = parent as! AXUIElement
        }
        let role = value(hit, kAXRoleAttribute) as? String ?? "-"
        Self.log.info("não é o relógio em \(point.x),\(point.y): \(role, privacy: .public)")
        return nil
    }

    private func isClock(_ el: AXUIElement) -> Bool {
        ClockRules.isClock(identifier: value(el, kAXIdentifierAttribute) as? String)
    }

    private func frame(of el: AXUIElement) -> CGRect? {
        guard let p = value(el, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = value(el, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func value(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v
    }
}

private func clockTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let manager = Unmanaged<ClockClick>.fromOpaque(refcon).takeUnretainedValue()
    guard let result = manager.handle(type: type, event: event) else { return nil }
    return Unmanaged.passUnretained(result)
}
