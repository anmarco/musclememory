import SwiftUI
import SystemSettings

struct WizardView: View {
    @ObservedObject private var state = AppState.shared
    /// Escolha do usuário para os recomendados (já começa no valor recomendado).
    @State private var desired: [String: Bool] = [:]
    @State private var current: [String: Bool] = [:]
    @State private var fixed = false
    @State private var hasBackup = TrackpadSettings.hasBackup

    private let required = TrackpadSettings.all.filter { $0.importance == .required }
    private let recommended = TrackpadSettings.all.filter { $0.importance == .recommended }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                step(1, "Permissão de Acessibilidade") { permission }
                step(2, "Conflitos com o macOS") { conflicts }
                step(3, "Recomendações para quem vem do Linux") { recommendations }
                step(4, "Ligar o MuscleMemory") { enable }
            }
            .padding(24)
        }
        .onAppear(perform: reload)
    }

    // MARK: - Passos

    private var permission: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Necessária para gerar cliques e para saber quando você está digitando ou clicando fisicamente.")
                .foregroundStyle(.secondary)
            if state.hasAccessibility {
                Label("Concedida", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                HStack {
                    Button("Pedir permissão") { state.requestAccessibility() }
                    Button("Abrir Ajustes do Sistema") { state.openAccessibilitySettings() }
                }
                Text("Ative o MuscleMemory na lista. O app detecta sozinho quando a permissão for dada.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var conflicts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Estes gestos do macOS disputam os mesmos toques que o MuscleMemory usa. Eles precisam ficar desligados.")
                .foregroundStyle(.secondary)
            ForEach(required) { s in
                let ok = current[s.id] == s.recommended
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title)
                        Text(s.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if state.conflicts.isEmpty {
                Label("Nenhum conflito", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            } else {
                Button("Corrigir conflitos") {
                    state.fixConflicts()
                    fixed = true
                    hasBackup = TrackpadSettings.hasBackup
                    reload()
                }
                .buttonStyle(.borderedProminent)
            }

            if fixed || state.systemTapActive {
                Label {
                    Text("O “Tocar para clicar” do macOS só desliga de vez depois de **encerrar a sessão**. Até lá, o MuscleMemory descarta os cliques extras do macOS, mas o toque-e-arrasta pode falhar.")
                } icon: {
                    Image(systemName: "info.circle")
                }
                .font(.callout)
            }
        }
    }

    private var recommendations: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(recommended) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(isOn: Binding(
                        get: { desired[s.id] == s.recommended },
                        set: { desired[s.id] = $0 ? s.recommended : !s.recommended }
                    )) {
                        Text(s.title)
                    }
                    .toggleStyle(.checkbox)
                    Text(s.detail).font(.caption).foregroundStyle(.secondary).padding(.leading, 20)
                }
            }

            HStack {
                Button("Aplicar") {
                    TrackpadSettings.apply(desired)
                    hasBackup = TrackpadSettings.hasBackup
                    reload()
                }
                .disabled(!hasChanges)

                Button("Reverter tudo") {
                    TrackpadSettings.revertAll()
                    hasBackup = false
                    fixed = false
                    reload()
                    state.refreshConflicts()
                    state.pushConfig()
                }
                .disabled(!hasBackup)
                .help("Volta todos os ajustes do macOS que o assistente mudou")
            }

            HStack(spacing: 4) {
                Text("Rolagem, velocidade do cursor e o resto ficam em")
                Button("Ajustes do Sistema > Trackpad") { state.openTrackpadSettings() }
                    .buttonStyle(.link)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var enable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Ativado", isOn: $state.enabled)
            Text(state.statusMessage).font(.caption).foregroundStyle(.secondary)
            Text("""
            Gestos:
            • toque = clique · toque com 2 dedos = direito · toque com 3 dedos = meio
            • toque, toque = duplo clique (seleciona palavra) · 3 toques = seleciona linha
            • toque, depois toque-e-arrasta = arrastar (move texto selecionado, arquivos, janelas)
            • toque, toque, depois toque-e-arrasta = seleciona palavra por palavra
            Polegar apoiado embaixo e palma nas laterais não contam como toque.
            """)
            .font(.callout)
        }
    }

    // MARK: - Auxiliares

    private var hasChanges: Bool {
        recommended.contains { desired[$0.id] != current[$0.id] }
    }

    private func reload() {
        current = Dictionary(uniqueKeysWithValues: TrackpadSettings.all.map { ($0.id, $0.currentValue()) })
        desired = Dictionary(uniqueKeysWithValues: recommended.map { ($0.id, $0.recommended) })
    }

    private func step<Content: View>(_ n: Int, _ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            (Text(verbatim: "\(n). ") + Text(title)).font(.title3.bold())
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}
