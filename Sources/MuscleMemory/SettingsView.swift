import SwiftUI
import TouchEngine

/// As mesmas opções que o libinput/GNOME oferecem. Tempos, limites e a
/// rejeição de palma ficam fixos nos padrões do libinput.
struct SettingsView: View {
    @ObservedObject private var state = AppState.shared

    var body: some View {
        Form {
            Section {
                Picker("Toque com vários dedos", selection: $state.config.buttonMap) {
                    Text("2 dedos = direito · 3 dedos = meio").tag(TapConfig.ButtonMap.lrm)
                    Text("2 dedos = meio · 3 dedos = direito").tag(TapConfig.ButtonMap.lmr)
                }
                .pickerStyle(.radioGroup)
            } header: {
                Text("Toques")
            }

            Section {
                Toggle("Tocar e arrastar", isOn: $state.config.tapAndDrag)
                if state.config.tapAndDrag {
                    Picker("Ao levantar o dedo no meio do arrasto", selection: $state.config.dragLock) {
                        Text("Soltar na hora").tag(TapConfig.DragLock.off)
                        Text("Esperar um instante para reposicionar").tag(TapConfig.DragLock.timeout)
                        Text("Continuar até tocar de novo").tag(TapConfig.DragLock.sticky)
                    }
                    .pickerStyle(.radioGroup)
                }
            } header: {
                Text("Arrastar")
            } footer: {
                Text("Toque e, logo em seguida, encoste de novo e arraste. Um segundo dedo encerra o arrasto, para não atrapalhar a rolagem e os gestos do macOS.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Ignorar toques enquanto digita", isOn: $state.config.disableWhileTyping)
            } header: {
                Text("Digitação")
            } footer: {
                Text("Polegar apoiado na parte de baixo, palma nas laterais e dedos parados são ignorados automaticamente. Veja como cada contato é tratado em “Depurar toques”.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Colar com o botão do meio", isOn: $state.middlePasteEnabled)
            } header: {
                Text("Seleção primária")
            } footer: {
                Text("Como no Linux: selecionar texto o guarda numa seleção separada do clipboard, e o botão do meio (ou o toque com 3 dedos) cola essa seleção no campo de texto sob o cursor. Fora de campos de texto o clique do meio funciona normalmente. Alguns apps (como o VS Code) não informam a seleção ao macOS.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Calendário ao clicar no relógio", isOn: $state.clockCalendarEnabled)
            } header: {
                Text("Relógio")
            } footer: {
                Text("Como no Linux: clicar no relógio da barra de menus desce um calendário. A Central de Notificações continua em ⌥ + clique no relógio e no gesto de 2 dedos a partir da borda direita do trackpad.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("Restaurar padrões") { state.resetConfig() }
                    .disabled(state.config == TapConfig())
            }
        }
        .formStyle(.grouped)
    }
}
