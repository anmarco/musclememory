import AppKit
import ClockCalendar
import MiddlePaste
import ServiceManagement
import SystemSettings
import TouchEngine

/// Estado do app: liga/desliga o engine, permissões, configuração persistida.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published private(set) var engineRunning = false
    @Published private(set) var hasAccessibility = TouchEngine.hasAccessibility
    @Published private(set) var statusMessage = ""
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "enabled")
            syncEngine()
        }
    }
    /// Colar com o botão do meio (seleção primária). Independe do trackpad.
    @Published var middlePasteEnabled: Bool {
        didSet {
            UserDefaults.standard.set(middlePasteEnabled, forKey: "middlePaste")
            syncMiddlePaste()
        }
    }
    /// Calendário ao clicar no relógio. Independe do trackpad.
    @Published var clockCalendarEnabled: Bool {
        didSet {
            UserDefaults.standard.set(clockCalendarEnabled, forKey: "clockCalendar")
            syncClockCalendar()
        }
    }
    @Published var config: TapConfig {
        didSet { saveConfig() }
    }

    /// Ajustes do macOS que conflitam com o engine e ainda não foram corrigidos.
    @Published private(set) var conflicts: [TrackpadSetting] = []
    /// O "Tocar para clicar" do macOS ainda está gerando cliques (precisa
    /// encerrar a sessão). O engine descarta esses cliques enquanto isso.
    @Published private(set) var systemTapActive = false

    // Depuração
    @Published var debugActive = false { didSet { wireDebug() } }
    @Published private(set) var lastFrame = TouchFrame([])
    @Published private(set) var lastKinds: [Int32: ContactKind] = [:]
    @Published private(set) var actionLog: [(Date, TapAction)] = []

    private var permissionTimer: Timer?
    private var conflictTimer: Timer?

    private static let configKey = "tapConfig2"

    private init() {
        Self.migrateFromOldName()
        enabled = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true
        // Ligado por padrão, como o gtk-enable-primary-paste do GNOME.
        middlePasteEnabled = UserDefaults.standard.object(forKey: "middlePaste") as? Bool ?? true
        clockCalendarEnabled = UserDefaults.standard.object(forKey: "clockCalendar") as? Bool ?? true
        // O formato antigo ("tapConfig") tinha tempos e limites soltos: volta aos padrões.
        UserDefaults.standard.removeObject(forKey: "tapConfig")
        if let data = UserDefaults.standard.data(forKey: Self.configKey),
           let saved = try? JSONDecoder().decode(TapConfig.self, from: data) {
            config = saved
        } else {
            config = TapConfig()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            // Os dispositivos multitouch precisam ser reabertos depois de dormir.
            Task { @MainActor in
                AppState.shared.restartEngine()
                AppState.shared.refreshConflicts()
            }
        }
        TouchEngine.shared.onSystemTap = {
            Task { @MainActor in AppState.shared.systemTapActive = true }
        }
        // Alguém pode religar um gesto em Ajustes do Sistema: confere de tempos em tempos.
        conflictTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in AppState.shared.refreshConflicts() }
        }
        refreshConflicts()
    }

    /// O app se chamava BetterTouchPad (outro bundle id). Traz as preferências
    /// de lá uma vez, principalmente o backup usado pelo "Reverter tudo".
    private static func migrateFromOldName() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromBetterTouchPad"),
              let old = UserDefaults(suiteName: "io.github.bettertouchpad") else { return }
        for key in ["enabled", "tapConfig2", "systemSettingsBackup"] where defaults.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: "migratedFromBetterTouchPad")
    }

    // MARK: - Conflitos

    func refreshConflicts() {
        let now = TrackpadSettings.conflicts
        if now.map(\.id) != conflicts.map(\.id) { conflicts = now }
    }

    func fixConflicts() {
        TrackpadSettings.fixConflicts()
        refreshConflicts()
        pushConfig()
    }

    // MARK: - Engine

    func syncEngine() {
        hasAccessibility = TouchEngine.hasAccessibility
        let engine = TouchEngine.shared
        if enabled && !engine.isRunning {
            pushConfig()
            switch engine.start() {
            case .started:
                statusMessage = String(localized: "Ativo")
            case .needsAccessibility:
                statusMessage = String(localized: "Falta a permissão de Acessibilidade")
                watchForPermission()
            case .failed(let msg):
                statusMessage = msg
            }
        } else if !enabled && engine.isRunning {
            engine.stop()
            statusMessage = String(localized: "Desligado")
        } else if !enabled {
            statusMessage = String(localized: "Desligado")
        }
        engineRunning = engine.isRunning
        syncMiddlePaste()
        syncClockCalendar()
    }

    func syncMiddlePaste() {
        let paste = MiddlePaste.shared
        if middlePasteEnabled && !paste.isRunning {
            guard TouchEngine.hasAccessibility, paste.start() else {
                watchForPermission()
                return
            }
        } else if !middlePasteEnabled && paste.isRunning {
            paste.stop()
        }
    }

    func syncClockCalendar() {
        let clock = ClockClick.shared
        if clockCalendarEnabled && !clock.isRunning {
            clock.onClick = { frame in
                MainActor.assumeIsolated { CalendarPanel.shared.toggle(below: frame) }
            }
            guard TouchEngine.hasAccessibility, clock.start() else {
                watchForPermission()
                return
            }
        } else if !clockCalendarEnabled && clock.isRunning {
            clock.stop()
            CalendarPanel.shared.close()
        }
    }

    func restartEngine() {
        guard TouchEngine.shared.isRunning else { return }
        TouchEngine.shared.stop()
        syncEngine()
    }

    /// Envia a configuração para o engine, com o intervalo de duplo clique do sistema.
    func pushConfig() {
        var c = config
        c.doubleClickInterval = NSEvent.doubleClickInterval
        TouchEngine.shared.setConfig(c)
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }
        pushConfig()
    }

    func resetConfig() {
        config = TapConfig()
    }

    // MARK: - Permissão

    func requestAccessibility() {
        TouchEngine.requestAccessibility()
        watchForPermission()
    }

    func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        watchForPermission()
    }

    func openTrackpadSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension")!)
    }

    /// Espera a permissão ser concedida e liga o engine sozinho.
    private func watchForPermission() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                let state = AppState.shared
                guard TouchEngine.hasAccessibility else { return }
                state.permissionTimer?.invalidate()
                state.permissionTimer = nil
                state.syncEngine()
            }
        }
    }

    // MARK: - Abrir ao iniciar sessão

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                statusMessage = String(localized: "Não consegui mudar o início automático: \(error.localizedDescription)")
            }
            objectWillChange.send()
        }
    }

    // MARK: - Depuração

    private func wireDebug() {
        let engine = TouchEngine.shared
        if debugActive {
            engine.onFrame = { frame, kinds in
                let state = AppState.shared
                state.lastFrame = frame
                state.lastKinds = kinds
            }
            engine.onAction = { action in
                let state = AppState.shared
                state.actionLog.insert((Date(), action), at: 0)
                if state.actionLog.count > 30 { state.actionLog.removeLast() }
            }
        } else {
            engine.onFrame = nil
            engine.onAction = nil
        }
    }
}
