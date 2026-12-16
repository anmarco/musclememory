import SwiftUI
import SystemSettings

@main
struct MuscleMemoryApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            Image(systemName: state.engineRunning ? "hand.tap.fill" : "hand.tap")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            let state = AppState.shared
            state.syncEngine()
            // Primeira vez (ou algo fora do lugar): abre o assistente.
            if !state.hasAccessibility || !state.conflicts.isEmpty {
                Windows.shared.show(.wizard)
            }
        }
    }
}

private struct MenuContent: View {
    @ObservedObject private var state = AppState.shared

    var body: some View {
        if !state.conflicts.isEmpty {
            Button("⚠︎ Conflito com o macOS: corrigir…") { Windows.shared.show(.wizard) }
            Divider()
        } else if state.systemTapActive {
            Button("⚠︎ O macOS ainda gera cliques de toque: encerre a sessão") { Windows.shared.show(.wizard) }
            Divider()
        }
        Toggle("Ativado", isOn: $state.enabled)
        Text(state.statusMessage)
        Divider()
        Button("Assistente de configuração…") { Windows.shared.show(.wizard) }
        Button("Ajustes…") { Windows.shared.show(.settings) }
            .keyboardShortcut(",")
        Button("Depurar toques…") { Windows.shared.show(.debug) }
        Divider()
        Toggle("Abrir ao iniciar sessão", isOn: Binding(
            get: { state.launchAtLogin },
            set: { state.launchAtLogin = $0 }
        ))
        Divider()
        Button("Sair") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

/// Janelas abertas a partir do menu. Gerenciadas à mão porque um app só de
/// barra de menu não tem janela principal para o SwiftUI ancorar.
@MainActor
final class Windows {
    static let shared = Windows()

    enum Kind { case wizard, settings, debug }

    private var open: [Kind: NSWindow] = [:]

    func show(_ kind: Kind) {
        if let w = open[kind] {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let (title, view, size): (String, AnyView, NSSize) = {
            switch kind {
            case .wizard: return (String(localized: "Assistente de configuração"), AnyView(WizardView()), NSSize(width: 620, height: 760))
            case .settings: return (String(localized: "Ajustes"), AnyView(SettingsView()), NSSize(width: 480, height: 620))
            case .debug: return (String(localized: "Depurar toques"), AnyView(DebugView()), NSSize(width: 560, height: 560))
            }
        }()
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = title
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            Task { @MainActor in Windows.shared.open[kind] = nil }
        }
        open[kind] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
