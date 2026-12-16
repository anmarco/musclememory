import Foundation

public enum MouseButton: String, Sendable, Equatable, Codable, CaseIterable {
    case left, right, middle
}

/// O que a máquina de estados pede para o sistema fazer.
public enum TapAction: Sendable, Equatable {
    case press(MouseButton, clickCount: Int)
    case release(MouseButton, clickCount: Int)
}

/// Como a máquina trata cada contato.
public enum ContactKind: String, Sendable, Equatable {
    /// Dedo normal: conta para toques e arrastos.
    case finger
    /// Começou na faixa de baixo. Só conta quando não há nenhum dedo normal.
    case thumb
    /// Começou na faixa lateral: palma, ignorado até sair da faixa.
    case edge
    /// Contato grande demais: palma, ignorado até levantar.
    case palm
    /// Já estava parado no trackpad quando outro dedo chegou: ignorado até levantar.
    case resting
}

/// Máquina de estados de tap no estilo do libinput. Lógica pura: recebe frames,
/// teclas e o relógio, e devolve ações. Não posta eventos nem lê o relógio.
///
/// Gestos:
/// - tap (1 dedo) → clique esquerdo. Com o toque-e-arrasta ligado, o mouseDown
///   sai na hora e o mouseUp fica segurado por `tapDragTimeout`, esperando um
///   possível arrasto.
/// - tap, toque-e-arrasta → arrasto com o botão esquerdo pressionado.
/// - tap, tap → duplo clique (clickCount 2); tap, tap, tap → clickCount 3.
/// - tap, tap, toque-e-arrasta → arrasto com clickCount 2 (palavra por palavra).
/// - tap com 2/3 dedos → direito/meio (ou o inverso, conforme `buttonMap`).
///
/// Para não brigar com os gestos do macOS, o botão esquerdo é solto assim que
/// um segundo dedo entra num arrasto (scroll, swipe, pinça...). Polegar
/// apoiado, palma e contatos parados não contam como dedo.
public final class TapStateMachine {
    public var config: TapConfig

    enum State: Equatable {
        /// Nada encostado e nenhum botão pressionado.
        case idle
        /// Dedos encostados, nenhum botão pressionado.
        case touching
        /// Botão esquerdo pressionado depois de um tap, nenhum dedo encostado.
        case tapped(count: Int, deadline: TimeInterval)
        /// Botão pressionado e um novo toque começou: vira arrasto ou outro tap.
        case dragOrDoubleTap(count: Int)
        /// Arrastando com o botão esquerdo pressionado.
        case dragging(count: Int, resumed: Bool)
        /// Drag lock: dedo levantou durante o arrasto, botão ainda pressionado.
        /// `deadline` infinito = drag lock fixo.
        case dragLockWait(count: Int, deadline: TimeInterval)
    }

    /// Um contato desde que encostou.
    struct Track {
        var start: TimeInterval
        var x0: Double
        var y0: Double
        var moved = false
        var kind: ContactKind
    }

    /// Um toque: do primeiro dedo ativo encostar até o último levantar.
    struct Sequence {
        var start: TimeInterval
        var members: Set<Int32> = []
        var maxFingers = 0
        var moved = false
        /// Não pode virar tap (tecla recente, clique físico, arrasto cancelado...).
        var invalid = false
    }

    private(set) var state: State = .idle
    private var tracks: [Int32: Track] = [:]
    private var sequence: Sequence?
    private var lastKeyTime: TimeInterval = -.infinity
    private var dwtUntil: TimeInterval = -.infinity
    private var lastClickTime: TimeInterval = -.infinity
    private var lastClickCount = 0

    public init(config: TapConfig = TapConfig()) {
        self.config = config
    }

    // MARK: - Consultas

    /// Botão esquerdo pressionado pela máquina, com o clickCount atual.
    public var heldLeft: (clickCount: Int, dragging: Bool)? {
        switch state {
        case .idle, .touching: return nil
        case .tapped(let c, _), .dragOrDoubleTap(let c), .dragLockWait(let c, _): return (c, false)
        case .dragging(let c, _): return (c, true)
        }
    }

    /// Classificação de cada contato encostado.
    public var contactKinds: [Int32: ContactKind] { tracks.mapValues(\.kind) }

    /// Quando terminou o último toque reconhecido como tap.
    public private(set) var lastTapTime: TimeInterval = -.infinity

    /// Estado atual, para logs.
    public var stateDescription: String { "\(state)" }

    /// Resumo do último toque terminado, para logs.
    public private(set) var lastSequenceSummary: String?

    /// Próximo instante em que `tick` precisa ser chamado.
    public var nextDeadline: TimeInterval? {
        switch state {
        case .tapped(_, let d): return d
        case .dragLockWait(_, let d): return d.isFinite ? d : nil
        case .dragOrDoubleTap: return sequence.map { $0.start + config.tapTimeout }
        case .idle, .touching, .dragging: return nil
        }
    }

    // MARK: - Entradas

    public func handle(frame: TouchFrame, at now: TimeInterval) -> [TapAction] {
        var actions = tick(at: now)
        let newIDs = updateTracks(frame.contacts, at: now)

        // Um dedo novo chegou: o que já estava parado ali vira "apoiado"
        // (polegar, dedo descansando). Não mexe em nada durante um arrasto.
        if !newIDs.isEmpty && heldLeft == nil {
            for (id, t) in tracks where !newIDs.contains(id) && (t.kind == .finger || t.kind == .thumb)
                && !t.moved && now - t.start > config.tapTimeout {
                tracks[id]?.kind = .resting
            }
        }

        var active = activeIDs()
        if let seq = sequence, seq.members.isDisjoint(with: active) {
            // Os dedos do toque saíram (ou ficaram de fora, apoiados): fim do toque.
            if seq.members.contains(where: { tracks[$0] != nil }) { sequence?.invalid = true }
            actions += endSequence(at: now)
            // O que sobrou encostado (ex.: polegar) não começa um toque novo.
            for (id, t) in tracks where !newIDs.contains(id) && (t.kind == .finger || t.kind == .thumb) {
                tracks[id]?.kind = .resting
            }
            active = activeIDs()
        }
        guard !active.isEmpty else { return actions }

        if sequence == nil {
            var seq = Sequence(start: now)
            if config.disableWhileTyping && now < dwtUntil { seq.invalid = true }
            sequence = seq
            sequenceBegan()
        }
        sequence!.members.formUnion(active)
        sequence!.maxFingers = max(sequence!.maxFingers, active.count)
        if active.contains(where: { tracks[$0]?.moved == true }) { sequence!.moved = true }
        actions += sequenceUpdated(activeCount: active.count)
        return actions
    }

    /// Processa timeouts.
    public func tick(at now: TimeInterval) -> [TapAction] {
        switch state {
        case .tapped(let c, let d) where now >= d:
            state = .idle
            return [.release(.left, clickCount: c)]
        case .dragLockWait(let c, let d) where now >= d:
            state = .idle
            return [.release(.left, clickCount: c)]
        case .dragOrDoubleTap(let c):
            // Dedo parado por mais que o tempo de tap: já é arrasto (como no libinput).
            if let seq = sequence, now - seq.start > config.tapTimeout {
                state = .dragging(count: c, resumed: false)
            }
            return []
        default:
            return []
        }
    }

    /// Tecla pressionada (para o disable-while-typing).
    public func keyPressed(at now: TimeInterval) {
        let typing = now - lastKeyTime < config.dwtLongTimeout
        dwtUntil = now + (typing ? config.dwtLongTimeout : config.dwtShortTimeout)
        lastKeyTime = now
    }

    /// Clique físico (apertar o trackpad ou um mouse). O toque atual não vira
    /// tap e o botão virtual é solto.
    public func physicalButton(at now: TimeInterval) -> [TapAction] {
        sequence?.invalid = true
        resetClickChain()
        return releaseHeld()
    }

    /// Solta tudo e volta ao estado inicial.
    public func reset() -> [TapAction] {
        let actions = releaseHeld()
        sequence = nil
        tracks = [:]
        state = .idle
        return actions
    }

    // MARK: - Contatos

    /// Atualiza os contatos e devolve os ids que acabaram de encostar.
    private func updateTracks(_ contacts: [Contact], at now: TimeInterval) -> Set<Int32> {
        let present = Set(contacts.map(\.id))
        tracks = tracks.filter { present.contains($0.key) }

        var newIDs: Set<Int32> = []
        let threshold2 = config.moveThresholdMM * config.moveThresholdMM
        for c in contacts {
            let isPalm = c.majorAxis > config.palmMajorAxisThreshold
            guard var t = tracks[c.id] else {
                tracks[c.id] = Track(start: now, x0: c.xMM, y0: c.yMM, kind: isPalm ? .palm : classify(c))
                newIDs.insert(c.id)
                continue
            }
            let dx = c.xMM - t.x0, dy = c.yMM - t.y0
            if dx * dx + dy * dy > threshold2 { t.moved = true }
            if isPalm {
                t.kind = .palm
            } else if t.kind == .edge && !inEdgeZone(c) {
                // Saiu da borda: era um dedo vindo de lá.
                t.kind = .finger
                t.moved = true
            }
            tracks[c.id] = t
        }
        return newIDs
    }

    private func classify(_ c: Contact) -> ContactKind {
        if inEdgeZone(c) { return .edge }
        if c.yMM < c.surfaceHeightMM * config.thumbZoneFraction { return .thumb }
        return .finger
    }

    private func inEdgeZone(_ c: Contact) -> Bool {
        let w = c.surfaceWidthMM
        guard w > 70 else { return false }
        return c.xMM < w * config.edgePalmFraction || c.xMM > w * (1 - config.edgePalmFraction)
    }

    /// Contatos que contam como dedo: os normais; polegares só se não houver outro.
    private func activeIDs() -> Set<Int32> {
        let fingers = Set(tracks.filter { $0.value.kind == .finger }.keys)
        if !fingers.isEmpty { return fingers }
        return Set(tracks.filter { $0.value.kind == .thumb }.keys)
    }

    // MARK: - Transições

    private func sequenceBegan() {
        switch state {
        case .idle: state = .touching
        case .tapped(let c, _): state = .dragOrDoubleTap(count: c)
        case .dragLockWait(let c, _): state = .dragging(count: c, resumed: true)
        case .touching, .dragOrDoubleTap, .dragging: break
        }
    }

    private func sequenceUpdated(activeCount: Int) -> [TapAction] {
        guard let seq = sequence else { return [] }
        switch state {
        case .dragOrDoubleTap(let c):
            if seq.maxFingers > 1 {
                // Mais dedos: não é arrasto nem duplo tap; pode virar tap de 2/3 dedos.
                state = .touching
                return [.release(.left, clickCount: c)]
            }
            if seq.moved {
                state = .dragging(count: c, resumed: false)
            }
            return []
        case .dragging(let c, _) where activeCount > 1:
            // Segundo dedo durante o arrasto: é um gesto do sistema (scroll,
            // swipe, pinça). Solta o botão para não arrastar junto.
            sequence?.invalid = true
            state = .touching
            resetClickChain()
            return [.release(.left, clickCount: c)]
        default:
            return []
        }
    }

    private func endSequence(at now: TimeInterval) -> [TapAction] {
        guard let seq = sequence else { return [] }
        sequence = nil
        return sequenceEnded(seq, at: now)
    }

    private func sequenceEnded(_ seq: Sequence, at now: TimeInterval) -> [TapAction] {
        let isTap = !seq.invalid && !seq.moved
            && now - seq.start <= config.tapTimeout
            && (1...3).contains(seq.maxFingers)
        if isTap { lastTapTime = now }
        lastSequenceSummary = String(format: "dedos=%d moveu=%@ inválido=%@ duração=%.0fms tap=%@",
                                     seq.maxFingers, "\(seq.moved)", "\(seq.invalid)",
                                     (now - seq.start) * 1000, "\(isTap)")

        switch state {
        case .touching:
            guard isTap else {
                state = .idle
                resetClickChain()
                return []
            }
            if seq.maxFingers == 1 {
                let count = (now - lastClickTime <= config.doubleClickInterval) ? lastClickCount + 1 : 1
                return pressAfterTap(count: count, at: now)
            }
            state = .idle
            resetClickChain()
            guard let button = config.button(forFingers: seq.maxFingers) else { return [] }
            return [.press(button, clickCount: 1), .release(button, clickCount: 1)]

        case .dragOrDoubleTap(let c):
            // Levantou rápido e sem mover: é o próximo clique da sequência.
            guard isTap else {
                state = .idle
                resetClickChain()
                return [.release(.left, clickCount: c)]
            }
            return [.release(.left, clickCount: c)] + pressAfterTap(count: c + 1, at: now)

        case .dragging(let c, let resumed):
            if resumed && isTap {
                // Um tap durante o drag lock termina o arrasto.
                state = .idle
                resetClickChain()
                return [.release(.left, clickCount: c)]
            }
            switch config.dragLock {
            case .off:
                state = .idle
                resetClickChain()
                return [.release(.left, clickCount: c)]
            case .timeout:
                state = .dragLockWait(count: c, deadline: now + config.dragLockTimeout)
            case .sticky:
                state = .dragLockWait(count: c, deadline: .infinity)
            }
            return []

        case .idle, .tapped, .dragLockWait:
            state = .idle
            return []
        }
    }

    private func pressAfterTap(count: Int, at now: TimeInterval) -> [TapAction] {
        lastClickTime = now
        lastClickCount = count
        guard config.tapAndDrag else {
            state = .idle
            return [.press(.left, clickCount: count), .release(.left, clickCount: count)]
        }
        state = .tapped(count: count, deadline: now + config.tapDragTimeout)
        return [.press(.left, clickCount: count)]
    }

    private func releaseHeld() -> [TapAction] {
        guard let held = heldLeft else { return [] }
        state = sequence == nil ? .idle : .touching
        return [.release(.left, clickCount: held.clickCount)]
    }

    private func resetClickChain() {
        lastClickTime = -.infinity
        lastClickCount = 0
    }
}
