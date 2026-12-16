import CMultitouch
import Foundation

/// Acesso aos toques brutos via MultitouchSupport.framework (privado).
/// Isolado aqui porque é a parte que um update do macOS pode quebrar.
public enum MultitouchBridge {
    public enum StartError: Error, CustomStringConvertible {
        case frameworkUnavailable
        case noDevices

        public var description: String {
            switch self {
            case .frameworkUnavailable: return "Não consegui carregar o MultitouchSupport.framework."
            case .noDevices: return "Nenhum trackpad encontrado."
            }
        }
    }

    /// Recebe (índice do dispositivo, frame) numa thread do framework.
    public typealias Handler = @Sendable (Int, TouchFrame) -> Void

    nonisolated(unsafe) private static var handler: Handler?

    /// Inicia a leitura de todos os trackpads. Retorna quantos foram iniciados.
    @discardableResult
    public static func start(handler: @escaping Handler) throws -> Int {
        self.handler = handler
        let n = mm_mt_start(frameCallback)
        if n < 0 { throw StartError.frameworkUnavailable }
        if n == 0 { throw StartError.noDevices }
        return Int(n)
    }

    public static func stop() {
        mm_mt_stop()
        handler = nil
    }

    private static let frameCallback: MMFrameCallback = { device, touches, count, _, widthMM, heightMM in
        guard let handler = MultitouchBridge.handler else { return }
        var contacts: [Contact] = []
        if let touches, count > 0 {
            contacts.reserveCapacity(Int(count))
            for i in 0..<Int(count) {
                let t = touches[i]
                guard MTTouchState(rawValue: t.state)?.isDown == true else { continue }
                contacts.append(Contact(
                    id: t.pathIndex,
                    xMM: Double(t.normalized.position.x * widthMM),
                    yMM: Double(t.normalized.position.y * heightMM),
                    majorAxis: t.majorAxis,
                    minorAxis: t.minorAxis,
                    size: t.zTotal,
                    surfaceWidthMM: Double(widthMM),
                    surfaceHeightMM: Double(heightMM)
                ))
            }
        }
        handler(Int(device), TouchFrame(contacts))
    }
}
