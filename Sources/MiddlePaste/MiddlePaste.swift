import AppKit
import ApplicationServices
import CoreGraphics
import os

/// Colar com o botão do meio, como a seleção primária do X11.
///
/// Selecionar texto (arrasto, duplo/triplo clique, Shift + setas, ⌘A) guarda
/// a seleção numa memória separada do clipboard, lida pela Acessibilidade
/// (`AXSelectedText`). O botão do meio sobre um campo de texto move o cursor de
/// texto até ali e cola essa seleção. Fora de campos de texto o clique do meio
/// segue normal para o app.
///
/// Apps que já colam com o botão do meio sozinhos (iTerm2, Ghostty, kitty…)
/// recebem o clique sem interferência.
///
/// Independe do engine de toques: vale para o mouse externo e para o toque
/// com 3 dedos. Precisa da permissão de Acessibilidade.
public final class MiddlePaste: @unchecked Sendable {
    public static let shared = MiddlePaste()

    /// Marca dos eventos que este módulo posta. O prefixo "MM" é comum a todos
    /// os módulos do app (ver `EventTapManager.isOurs`).
    public static let marker: Int64 = 0x4D4D_5053 // "MMPS"

    static let log = Logger(subsystem: "io.github.anmarco.musclememory", category: "middlepaste")

    /// Espera depois do evento antes de ler a seleção, para o app atualizá-la.
    static let captureDelay: TimeInterval = 0.06
    /// Espera depois do clique que posiciona o cursor de texto, antes de colar.
    static let pasteDelay: TimeInterval = 0.05
    /// Quanto tempo o clipboard fica com a seleção no caminho do ⌘V.
    static let restoreDelay: TimeInterval = 0.3

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // Só no main thread (callback do event tap).
    private var leftDownLocation: CGPoint?
    private var swallowMiddleUp = false

    /// Fila das chamadas de Acessibilidade, que podem demorar.
    private let axQueue = DispatchQueue(label: "musclememory.middlepaste", qos: .userInitiated)
    private var pendingCapture: DispatchWorkItem?
    /// Apps em que já ligamos `AXManualAccessibility` (Chromium/Electron).
    private var manualAXPids: Set<pid_t> = []

    private let lock = NSLock()
    private var _primary: String?
    private var primary: String? {
        get { lock.withLock { _primary } }
        set { lock.withLock { _primary = newValue } }
    }

    private let source = CGEventSource(stateID: .hidSystemState)
    private let systemWide = AXUIElementCreateSystemWide()

    private init() {
        // Vale para todas as chamadas de Acessibilidade do processo: um app
        // travado não pode segurar o clique do meio.
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
    }

    public var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Chamar no main thread. Falha sem permissão de Acessibilidade.
    @discardableResult
    public func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .otherMouseDown, .otherMouseUp, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: middlePasteTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Self.log.info("colar com o botão do meio ligado")
        return true
    }

    /// Chamar no main thread. Esquece a seleção guardada.
    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        swallowMiddleUp = false
        primary = nil
        Self.log.info("colar com o botão do meio desligado")
    }

    // MARK: - Event tap

    fileprivate func handle(type: CGEventType, event: CGEvent) -> CGEvent? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return event
        default:
            break
        }
        // Os eventos do engine de toques ("MMRY") passam por aqui de propósito:
        // a seleção por toque e o toque com 3 dedos contam.
        if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return event }

        switch type {
        case .leftMouseDown:
            leftDownLocation = event.location

        case .leftMouseUp:
            let clickState = event.getIntegerValueField(.mouseEventClickState)
            if PrimaryRules.mouseUpMaySelect(clickState: clickState, from: leftDownLocation, to: event.location) {
                scheduleCapture()
            }
            leftDownLocation = nil

        case .keyDown:
            if PrimaryRules.keyMaySelect(keyCode: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags) {
                scheduleCapture()
            }

        case .otherMouseDown:
            guard event.getIntegerValueField(.mouseEventButtonNumber) == 2,
                  let text = primary, !text.isEmpty,
                  isTextTarget(at: event.location) else { return event }
            swallowMiddleUp = true
            paste(text, at: event.location)
            return nil

        case .otherMouseUp:
            if event.getIntegerValueField(.mouseEventButtonNumber) == 2, swallowMiddleUp {
                swallowMiddleUp = false
                return nil
            }

        default:
            break
        }
        return event
    }

    // MARK: - Captura

    /// Lê a seleção um instante depois. Repetições (tecla segurada) adiam a leitura.
    private func scheduleCapture() {
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let item = DispatchWorkItem { [unowned self] in self.capture(frontPid: frontPid) }
        axQueue.async { [unowned self] in
            self.pendingCapture?.cancel()
            self.pendingCapture = item
            self.axQueue.asyncAfter(deadline: .now() + Self.captureDelay, execute: item)
        }
    }

    /// Na `axQueue`.
    private func capture(frontPid: pid_t?) {
        let appName = frontPid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier } ?? "?"
        if let pid = frontPid, !manualAXPids.contains(pid) {
            // Chromium e Electron só expõem a árvore de acessibilidade com isso.
            // Nos outros apps a chamada só falha.
            manualAXPids.insert(pid)
            let app = AXUIElementCreateApplication(pid)
            var r = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            if r == .attributeUnsupported, Self.isChromium(appName) {
                // O Chrome não aceita o atributo do Electron; liga com o mesmo
                // pedido que os leitores de tela fazem.
                r = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                Self.log.info("AXEnhancedUserInterface em \(appName, privacy: .public): \(r.rawValue)")
            } else {
                Self.log.info("AXManualAccessibility em \(appName, privacy: .public): \(r.rawValue)")
            }
            // O Chrome responde "não implementado" (-25208) mas liga mesmo assim.
            if r == .success || Self.isChromium(appName) {
                // A árvore é montada aos poucos: tenta de novo daqui a pouco.
                axQueue.asyncAfter(deadline: .now() + 0.3) { [unowned self] in self.capture(frontPid: pid) }
                return
            }
        }
        var focused = element(systemWide, kAXFocusedUIElementAttribute)
        if focused == nil, let pid = frontPid {
            focused = element(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        }
        guard let focused else {
            Self.log.info("sem elemento focado em \(appName, privacy: .public)")
            return
        }
        let role = string(focused, kAXRoleAttribute) ?? "?"
        guard let text = selectedText(in: focused), !text.isEmpty else {
            // Como no X11, a seleção primária só some quando outra a substitui.
            Self.log.info("nenhum texto selecionado em \(appName, privacy: .public) (\(role, privacy: .public))")
            return
        }
        primary = text
        Self.log.info("seleção guardada (\(text.count) caracteres) de \(appName, privacy: .public) (\(role, privacy: .public))")
    }

    /// Navegadores baseados no Chromium, que só ligam a Acessibilidade com
    /// `AXEnhancedUserInterface`.
    static func isChromium(_ bundleID: String) -> Bool {
        ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
         "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi",
         "com.operasoftware.Opera"].contains(bundleID)
    }

    /// `AXSelectedText` cobre campos de texto. Em páginas web (Safari, Chrome)
    /// a seleção vem como text marker range, no elemento focado ou na área web
    /// acima dele.
    private func selectedText(in focused: AXUIElement) -> String? {
        if let text = string(focused, kAXSelectedTextAttribute), !text.isEmpty { return text }
        var current: AXUIElement? = focused
        for _ in 0..<8 {
            guard let el = current else { break }
            if let range = value(el, "AXSelectedTextMarkerRange") {
                var out: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(el, "AXStringForTextMarkerRange" as CFString, range, &out) == .success,
                   let text = out as? String, !text.isEmpty {
                    return text
                }
            }
            if string(el, kAXRoleAttribute) == "AXWebArea" { break }
            current = element(el, kAXParentAttribute)
        }
        return nil
    }

    // MARK: - Colar

    /// Hit test síncrono (no callback do event tap; limitado pelo timeout de mensagens).
    private func isTextTarget(at point: CGPoint) -> Bool {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return false }
        var pid: pid_t = 0
        if AXUIElementGetPid(hit, &pid) == .success,
           PrimaryRules.hasNativeMiddlePaste(bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier) {
            return false
        }
        let role = string(hit, kAXRoleAttribute)
        var settable = DarwinBoolean(false)
        var insideWebArea = false
        if PrimaryRules.isGenericRole(role) {
            AXUIElementIsAttributeSettable(hit, kAXSelectedTextRangeAttribute as CFString, &settable)
            if settable.boolValue { insideWebArea = isInsideWebArea(hit) }
        }
        if PrimaryRules.isTextTarget(role: role, selectedRangeSettable: settable.boolValue, insideWebArea: insideWebArea) {
            return true
        }
        // O ponto pode cair num filho do campo (ex.: linha de texto dentro dele).
        var current = hit
        for _ in 0..<3 {
            guard let parent = element(current, kAXParentAttribute) else { break }
            if PrimaryRules.isTextTarget(role: string(parent, kAXRoleAttribute), selectedRangeSettable: false, insideWebArea: false) {
                return true
            }
            current = parent
        }
        return false
    }

    /// O elemento está no conteúdo de uma página web (e não na UI do navegador)?
    private func isInsideWebArea(_ el: AXUIElement) -> Bool {
        var current: AXUIElement? = el
        for _ in 0..<12 {
            guard let c = current else { return false }
            if string(c, kAXRoleAttribute) == "AXWebArea" { return true }
            current = element(c, kAXParentAttribute)
        }
        return false
    }

    private func paste(_ text: String, at point: CGPoint) {
        Self.log.info("colando seleção (\(text.count) caracteres)")
        // Clique esquerdo no ponto: leva o cursor de texto até ali, como no GTK.
        postMouse(.leftMouseDown, at: point)
        postMouse(.leftMouseUp, at: point)
        axQueue.asyncAfter(deadline: .now() + Self.pasteDelay) { [unowned self] in
            if self.insertViaAccessibility(text) { return }
            DispatchQueue.main.async { self.insertViaPasteboard(text) }
        }
    }

    /// Na `axQueue`. Insere sem tocar no clipboard, onde o app aceita.
    private func insertViaAccessibility(_ text: String) -> Bool {
        guard let focused = element(systemWide, kAXFocusedUIElementAttribute) else { return false }
        let before = int(focused, kAXNumberOfCharactersAttribute)
        guard AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFString) == .success
        else { return false }
        // Alguns apps aceitam a chamada e não fazem nada: confere pelo tamanho.
        if let before, let after = int(focused, kAXNumberOfCharactersAttribute), after == before {
            return false
        }
        return true
    }

    /// No main thread. Caminho para apps sem inserção por Acessibilidade
    /// (Terminal, alguns Electron): ⌘V com a seleção e depois devolve o clipboard.
    private func insertViaPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // nspasteboard.org: gerenciadores de clipboard ignoram estes itens.
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))
        pb.writeObjects([item])
        let ourChange = pb.changeCount

        postKey(9, down: true)  // V
        postKey(9, down: false)

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreDelay) {
            // Se alguém copiou algo nesse meio-tempo, não sobrescreve.
            guard pb.changeCount == ourChange else { return }
            pb.clearContents()
            if !saved.isEmpty { pb.writeObjects(saved) }
        }
    }

    // MARK: - Eventos

    private func postMouse(_ type: CGEventType, at point: CGPoint) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        else { return }
        e.setIntegerValueField(.mouseEventClickState, value: 1)
        e.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        e.post(tap: .cghidEventTap)
    }

    private func postKey(_ keyCode: CGKeyCode, down: Bool) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return }
        e.flags = .maskCommand
        e.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        e.post(tap: .cghidEventTap)
    }

    // MARK: - Acessibilidade

    private func value(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v
    }

    private func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = value(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private func string(_ el: AXUIElement, _ attr: String) -> String? {
        value(el, attr) as? String
    }

    private func int(_ el: AXUIElement, _ attr: String) -> Int? {
        (value(el, attr) as? NSNumber)?.intValue
    }
}

private func middlePasteTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let manager = Unmanaged<MiddlePaste>.fromOpaque(refcon).takeUnretainedValue()
    guard let result = manager.handle(type: type, event: event) else { return nil }
    return Unmanaged.passUnretained(result)
}
