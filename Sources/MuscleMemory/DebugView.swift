import SwiftUI
import TouchEngine

/// Mostra os dedos ao vivo (com o tamanho de cada contato, para calibrar a
/// rejeição de palma) e as últimas ações geradas.
struct DebugView: View {
    @ObservedObject private var state = AppState.shared

    // Área de desenho aproximada do trackpad de um MacBook Pro 14" (mm).
    private let padSize = CGSize(width: 135, height: 85)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !state.engineRunning {
                Text("O engine está desligado: ligue-o para ver os toques.").foregroundStyle(.orange)
            }
            Canvas { ctx, size in
                let sx = size.width / padSize.width, sy = size.height / padSize.height
                for c in state.lastFrame.contacts {
                    let kind = state.lastKinds[c.id] ?? .finger
                    let r = CGFloat(c.majorAxis) * 1.5 * sx
                    let p = CGPoint(x: c.xMM * sx, y: size.height - c.yMM * sy)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(Self.color(kind).opacity(0.6)))
                    ctx.draw(Text(String(format: "%.1f", c.majorAxis)).font(.caption2),
                             at: CGPoint(x: p.x, y: p.y - r - 8))
                }
            }
            .aspectRatio(padSize.width / padSize.height, contentMode: .fit)
            .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary))

            HStack(spacing: 12) {
                ForEach([ContactKind.finger, .thumb, .resting, .edge, .palm], id: \.self) { k in
                    Label { Text(Self.name(k)) } icon: { Circle().fill(Self.color(k)).frame(width: 10) }
                }
            }
            .font(.caption)
            Text("Número acima de cada contato = tamanho. Só os dedos (e o polegar, quando está sozinho) contam como toque.")
                .font(.caption).foregroundStyle(.secondary)

            Text("Ações").font(.headline)
            List(Array(state.actionLog.enumerated()), id: \.offset) { _, entry in
                HStack {
                    Text(entry.0.formatted(date: .omitted, time: .standard)).monospacedDigit().foregroundStyle(.secondary)
                    Text(describe(entry.1))
                }
            }
        }
        .padding(16)
        .onAppear { state.debugActive = true }
        .onDisappear { state.debugActive = false }
    }

    private static func color(_ k: ContactKind) -> Color {
        switch k {
        case .finger: return .accentColor
        case .thumb: return .yellow
        case .resting: return .gray
        case .edge, .palm: return .red
        }
    }

    private static func name(_ k: ContactKind) -> String {
        switch k {
        case .finger: return String(localized: "dedo")
        case .thumb: return String(localized: "polegar")
        case .resting: return String(localized: "apoiado")
        case .edge: return String(localized: "palma (borda)")
        case .palm: return String(localized: "palma (tamanho)")
        }
    }

    private func describe(_ a: TapAction) -> String {
        switch a {
        case .press(let b, let c): return "↓ \(name(b)) ×\(c)"
        case .release(let b, let c): return "↑ \(name(b)) ×\(c)"
        }
    }

    private func name(_ b: MouseButton) -> String {
        switch b {
        case .left: return String(localized: "esquerdo")
        case .right: return String(localized: "direito")
        case .middle: return String(localized: "meio")
        }
    }
}
