import Foundation

/// Um contato (dedo) no trackpad, já convertido para milímetros.
public struct Contact: Sendable, Equatable {
    /// Id estável enquanto o dedo estiver encostado.
    public var id: Int32
    /// Posição em mm a partir do canto inferior esquerdo.
    public var xMM: Double
    public var yMM: Double
    /// Eixo maior da elipse do contato (unidade do framework). Palmas têm valores altos.
    public var majorAxis: Float
    public var minorAxis: Float
    /// "Tamanho"/pressão do contato.
    public var size: Float
    /// Tamanho da superfície do trackpad onde o contato está (mm).
    public var surfaceWidthMM: Double
    public var surfaceHeightMM: Double

    public init(id: Int32, xMM: Double, yMM: Double, majorAxis: Float = 8, minorAxis: Float = 8, size: Float = 1,
                surfaceWidthMM: Double = 135, surfaceHeightMM: Double = 85) {
        self.id = id
        self.xMM = xMM
        self.yMM = yMM
        self.majorAxis = majorAxis
        self.minorAxis = minorAxis
        self.size = size
        self.surfaceWidthMM = surfaceWidthMM
        self.surfaceHeightMM = surfaceHeightMM
    }
}

/// Todos os dedos encostados em um instante. Um frame vazio significa que todos levantaram.
public struct TouchFrame: Sendable, Equatable {
    public var contacts: [Contact]

    public init(_ contacts: [Contact]) {
        self.contacts = contacts
    }
}

/// Estados de contato do MultitouchSupport.
enum MTTouchState: Int32 {
    case notTracking = 0, startInRange, hoverInRange, makeTouch, touching, breakTouch, lingerInRange, outOfRange

    /// Conta como dedo encostado.
    var isDown: Bool { self == .makeTouch || self == .touching }
}
