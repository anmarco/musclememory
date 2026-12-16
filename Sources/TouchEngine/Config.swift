import Foundation

/// Configuração do engine.
///
/// Só as quatro opções que o libinput expõe são escolha do usuário (e são as
/// únicas gravadas). Tempos e limites ficam fixos nos padrões do libinput.
public struct TapConfig: Sendable, Equatable, Codable {
    /// Qual botão sai no toque com 2 e com 3 dedos (`tap-button-map` do libinput).
    public enum ButtonMap: String, Sendable, Codable, CaseIterable {
        /// 2 dedos = direito, 3 dedos = meio (padrão do libinput).
        case lrm
        /// 2 dedos = meio, 3 dedos = direito.
        case lmr
    }

    /// Drag lock do libinput: o que acontece ao levantar o dedo durante um arrasto.
    public enum DragLock: String, Sendable, Codable, CaseIterable {
        /// Solta na hora.
        case off
        /// Espera um pouco para dar tempo de reposicionar o dedo.
        case timeout
        /// Só solta com um novo toque.
        case sticky
    }

    // MARK: Opções do usuário

    public var buttonMap: ButtonMap = .lrm
    /// Toque-e-arrasta (e o botão segurado por um instante depois de cada toque).
    public var tapAndDrag: Bool = true
    public var dragLock: DragLock = .off
    /// Ignorar toques logo depois de digitar.
    public var disableWhileTyping: Bool = true

    // MARK: Fixos (não gravados)

    /// Duração máxima de um toque para contar como tap (libinput: 180 ms).
    public var tapTimeout: TimeInterval = 0.18
    /// Quanto um dedo pode se mover e ainda contar como tap (libinput: 1,3 mm).
    public var moveThresholdMM: Double = 1.3
    /// Depois de um tap, o botão fica pressionado esse tempo esperando um
    /// possível toque-e-arrasta (libinput: 180 ms).
    public var tapDragTimeout: TimeInterval = 0.18
    /// Drag lock com tempo (libinput: 300 ms).
    public var dragLockTimeout: TimeInterval = 0.3
    /// Janela de duplo clique (o app usa `NSEvent.doubleClickInterval`).
    public var doubleClickInterval: TimeInterval = 0.5
    /// Disable-while-typing (libinput): 200 ms depois de uma tecla isolada,
    /// 500 ms enquanto está digitando em sequência.
    public var dwtShortTimeout: TimeInterval = 0.2
    public var dwtLongTimeout: TimeInterval = 0.5
    /// Contatos com eixo maior acima disso são palma. Um dedo fica em torno de
    /// 7 no trackpad do MacBook Pro M3.
    public var palmMajorAxisThreshold: Float = 15
    /// Faixa lateral (fração da largura) onde um contato que começa é palma.
    /// Só vale em trackpads com mais de 70 mm de largura, como no libinput.
    public var edgePalmFraction: Double = 0.08
    /// Faixa de baixo (fração da altura) onde fica o polegar apoiado.
    public var thumbZoneFraction: Double = 0.15

    enum CodingKeys: String, CodingKey {
        case buttonMap, tapAndDrag, dragLock, disableWhileTyping
    }

    public init() {}

    /// Botão do toque com `fingers` dedos.
    func button(forFingers fingers: Int) -> MouseButton? {
        switch (fingers, buttonMap) {
        case (1, _): return .left
        case (2, .lrm), (3, .lmr): return .right
        case (3, .lrm), (2, .lmr): return .middle
        default: return nil
        }
    }
}
