import Foundation
import TouchEngine

// Diagnóstico.
//   mtspike            imprime os toques brutos (não precisa de permissão)
//   mtspike --engine   roda o engine completo e imprime as ações (precisa de
//                      Acessibilidade para o app de terminal)

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments.dropFirst()

if args.contains("--engine") {
    let engine = TouchEngine.shared
    engine.onAction = { action in print("ação:", action) }
    switch engine.start() {
    case .started(let n):
        print("engine rodando em \(n) dispositivo(s). Ctrl+C para sair.")
    case .needsAccessibility:
        print("Sem permissão de Acessibilidade. Libere o app de terminal em Ajustes do Sistema > Privacidade e Segurança > Acessibilidade.")
        TouchEngine.requestAccessibility()
        exit(1)
    case .failed(let msg):
        print("erro:", msg)
        exit(1)
    }
} else {
    nonisolated(unsafe) var lastCount = -1
    do {
        let n = try MultitouchBridge.start { device, frame in
            let count = frame.contacts.count
            if count == 0 && lastCount == 0 { return }
            lastCount = count
            let desc = frame.contacts.map {
                String(format: "#%d (%.1f, %.1f)mm eixo=%.1f/%.1f tam=%.2f",
                       $0.id, $0.xMM, $0.yMM, $0.majorAxis, $0.minorAxis, $0.size)
            }.joined(separator: "  ")
            print("[dev \(device)] \(count) dedo(s) \(desc)")
        }
        print("lendo \(n) dispositivo(s). Encoste no trackpad. Ctrl+C para sair.")
    } catch {
        print("erro:", error)
        exit(1)
    }
}

dispatchMain()
