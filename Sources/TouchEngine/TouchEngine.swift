import AppKit
import ApplicationServices
import Foundation
import os

/// Junta tudo: toques → máquina de estados → eventos.
///
/// Toda a lógica roda numa fila serial; o event tap roda no run loop principal
/// e conversa com a fila de forma síncrona.
public final class TouchEngine: @unchecked Sendable {
    public static let shared = TouchEngine()

    public enum StartResult: Equatable {
        case started(devices: Int)
        case needsAccessibility
        case failed(String)
    }

    /// Chamados no main thread. `onFrame` é limitado a ~30 Hz e traz a
    /// classificação de cada contato.
    public var onFrame: ((TouchFrame, [Int32: ContactKind]) -> Void)?
    public var onAction: ((TapAction) -> Void)?
    /// O "Tocar para clicar" do macOS gerou um clique (e ele foi descartado).
    public var onSystemTap: (() -> Void)?

    /// Um clique de fora que chega até esse tempo depois de um tap nosso, sem
    /// dedo no trackpad, é do tap-to-click do macOS.
    static let systemTapWindow: TimeInterval = 0.15

    public private(set) var isRunning = false

    private let queue = DispatchQueue(label: "touchpad.engine", qos: .userInteractive)
    private let machine = TapStateMachine()
    private let emitter = EventEmitter()
    private var timer: DispatchSourceTimer?
    private var latestPerDevice: [Int: [Contact]] = [:]
    private var lastFramePublish: TimeInterval = 0
    private lazy var eventTap = EventTapManager(hooks: .init(
        heldLeftClickCount: { [unowned self] in self.heldLock.withLock { self.heldClickCount } },
        isSystemTapClick: { [unowned self] in
            let (touching, lastTap) = self.heldLock.withLock { (self.touchCount, self.lastTapTime) }
            return touching == 0 && Self.now() - lastTap < Self.systemTapWindow
        },
        systemTapDetected: { [unowned self] in
            Self.log.info("clique do tap-to-click do macOS descartado")
            if let onSystemTap = self.onSystemTap { DispatchQueue.main.async { onSystemTap() } }
        },
        physicalButton: { [unowned self] in
            Self.log.info("clique físico")
            self.queue.sync { self.perform(self.machine.physicalButton(at: Self.now())) }
        },
        keyPressed: { [unowned self] in
            let now = Self.now()
            self.queue.async { self.machine.keyPressed(at: now) }
        }
    ))

    // Cópias lidas pelo event tap sem passar pela fila.
    private let heldLock = NSLock()
    private var heldClickCount: Int?
    private var touchCount = 0
    private var lastTapTime: TimeInterval = -.infinity

    /// Logs: `log stream --predicate 'subsystem == "io.github.anmarco.musclememory"'`
    static let log = Logger(subsystem: "io.github.anmarco.musclememory", category: "engine")
    private var lastLoggedCount = 0

    private init() {}

    // MARK: - Ciclo de vida

    public static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Abre o pedido de permissão de Acessibilidade do sistema.
    public static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Chamar no main thread.
    @discardableResult
    public func start() -> StartResult {
        if isRunning { return .started(devices: 0) }
        guard Self.hasAccessibility, eventTap.start() else { return .needsAccessibility }
        do {
            let n = try MultitouchBridge.start { [unowned self] device, frame in
                let now = Self.now()
                self.queue.async { self.receive(device: device, frame: frame, at: now) }
            }
            isRunning = true
            Self.log.info("engine iniciado em \(n) dispositivo(s)")
            return .started(devices: n)
        } catch {
            eventTap.stop()
            return .failed(String(describing: error))
        }
    }

    /// Chamar no main thread.
    public func stop() {
        guard isRunning else { return }
        MultitouchBridge.stop()
        eventTap.stop()
        queue.sync {
            timer?.cancel()
            timer = nil
            latestPerDevice = [:]
            heldLock.withLock { touchCount = 0 }
            perform(machine.reset())
        }
        isRunning = false
    }

    public func setConfig(_ config: TapConfig) {
        queue.async { self.machine.config = config }
    }

    // MARK: - Processamento (na fila)

    private func receive(device: Int, frame: TouchFrame, at now: TimeInterval) {
        latestPerDevice[device] = frame.contacts.map { c in
            var c = c
            c.id += Int32(device) * 1000 // ids únicos entre dispositivos
            return c
        }
        let merged = TouchFrame(latestPerDevice.values.flatMap { $0 })
        let before = machine.stateDescription
        let actions = machine.handle(frame: merged, at: now)
        let count = merged.contacts.count
        if count != lastLoggedCount || machine.stateDescription != before {
            let fingers = merged.contacts.map { String(format: "(%.1f,%.1f eixo %.1f)", $0.xMM, $0.yMM, $0.majorAxis) }
            Self.log.info("dedos=\(count) \(fingers.joined(separator: " "), privacy: .public) estado=\(self.machine.stateDescription, privacy: .public)")
            if count == 0, let summary = machine.lastSequenceSummary {
                Self.log.info("fim do toque: \(summary, privacy: .public)")
            }
            lastLoggedCount = count
        }
        heldLock.withLock { touchCount = count }
        perform(actions)
        publish(frame: merged, at: now)
    }

    private func perform(_ actions: [TapAction]) {
        for action in actions {
            Self.log.info("ação: \(String(describing: action), privacy: .public)")
            emitter.post(action)
            if let onAction {
                DispatchQueue.main.async { onAction(action) }
            }
        }
        heldLock.withLock {
            heldClickCount = machine.heldLeft?.clickCount
            lastTapTime = machine.lastTapTime
        }
        scheduleTimer()
    }

    private func scheduleTimer() {
        guard let deadline = machine.nextDeadline else {
            timer?.cancel()
            timer = nil
            return
        }
        let delay = max(0, deadline - Self.now())
        if timer == nil {
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.setEventHandler { [unowned self] in
                let before = self.machine.stateDescription
                let actions = self.machine.tick(at: Self.now())
                if self.machine.stateDescription != before {
                    Self.log.info("timeout: \(before, privacy: .public) → \(self.machine.stateDescription, privacy: .public)")
                }
                self.perform(actions)
            }
            t.resume()
            timer = t
        }
        timer?.schedule(deadline: .now() + delay, leeway: .milliseconds(1))
    }

    private func publish(frame: TouchFrame, at now: TimeInterval) {
        guard let onFrame else { return }
        if !frame.contacts.isEmpty && now - lastFramePublish < 1.0 / 30 { return }
        lastFramePublish = now
        let kinds = machine.contactKinds
        DispatchQueue.main.async { onFrame(frame, kinds) }
    }

    static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }
}
