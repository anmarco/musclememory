import AppKit
import ClockCalendar
import SwiftUI

/// Painel com o calendário, que desce do relógio da barra de menus.
@MainActor
final class CalendarPanel: NSObject, NSWindowDelegate {
    static let shared = CalendarPanel()

    private static let hintKey = "clockCalendarHintShown"
    private static let margin: CGFloat = 8

    private var panel: NSPanel?
    private var clickMonitor: Any?

    /// `clock`: frame do relógio em coordenadas do CoreGraphics (y para baixo).
    func toggle(below clock: CGRect) {
        if panel != nil { close() } else { open(below: clock) }
    }

    func close() {
        guard let closing = panel else { return }
        // Antes de fechar: `windowDidResignKey` chama de novo.
        panel = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        closing.orderOut(nil)
    }

    private func open(below clock: CGRect) {
        guard let primary = NSScreen.screens.first else { return }
        let anchor = NSRect(x: clock.minX, y: primary.frame.maxY - clock.maxY, width: clock.width, height: clock.height)
        let center = NSPoint(x: anchor.midX, y: anchor.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? primary

        // Só na primeira vez: o clique deixou de abrir a Central de Notificações.
        let showHint = !UserDefaults.standard.bool(forKey: Self.hintKey)
        UserDefaults.standard.set(true, forKey: Self.hintKey)

        let content = NSHostingView(rootView: CalendarView(showHint: showHint) { [weak self] in
            self?.close()
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        })
        let size = content.fittingSize
        // A barra é mais alta que o relógio; com ela oculta, vale o relógio.
        let top = min(anchor.minY, screen.visibleFrame.maxY) - 4
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + Self.margin),
                    screen.frame.maxX - size.width - Self.margin)

        let new = KeyPanel(
            contentRect: NSRect(x: x, y: top - size.height, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        new.contentView = content
        new.isReleasedWhenClosed = false
        new.isOpaque = false
        new.backgroundColor = .clear
        new.hasShadow = true
        new.level = .popUpMenu
        // O app quase nunca está ativo: sem isto o painel nem apareceria.
        new.hidesOnDeactivate = false
        new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        new.delegate = self
        new.onCancel = { [weak self] in self?.close() }
        panel = new
        new.makeKeyAndOrderFront(nil)

        // Cliques em outros apps. O do relógio não chega aqui: já foi engolido.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in
            Task { @MainActor in CalendarPanel.shared.close() }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        close()
    }
}

/// Recebe o teclado (Esc) sem ativar o app.
private final class KeyPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

private struct CalendarView: View {
    let showHint: Bool
    let openCalendar: () -> Void

    @State private var month = Date()
    private let today = Date()
    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.fixed(30), spacing: 2), count: 7)

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(verbatim: monthTitle).font(.headline)
                Spacer()
                arrow("chevron.left", String(localized: "Mês anterior"), -1)
                arrow("chevron.right", String(localized: "Próximo mês"), 1)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                let names = MonthGrid.weekdays(calendar.veryShortStandaloneWeekdaySymbols, firstWeekday: calendar.firstWeekday)
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    Text(verbatim: name).font(.caption).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                ForEach(MonthGrid.days(ofMonth: month, calendar: calendar), id: \.self) { day($0) }
            }
            Divider()
            Button("Abrir Calendário", action: openCalendar)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showHint {
                Text("Para abrir a Central de Notificações, use ⌥ + clique no relógio.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(width: 250)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var monthTitle: String {
        let title = month.formatted(.dateTime.month(.wide).year())
        return title.prefix(1).uppercased() + title.dropFirst()
    }

    private func arrow(_ symbol: String, _ label: String, _ offset: Int) -> some View {
        Button {
            month = MonthGrid.month(month, offsetBy: offset, calendar: calendar)
        } label: {
            Image(systemName: symbol).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
    }

    private func day(_ date: Date) -> some View {
        let isToday = calendar.isDate(date, inSameDayAs: today)
        let inMonth = calendar.isDate(date, equalTo: month, toGranularity: .month)
        return Text(verbatim: "\(calendar.component(.day, from: date))")
            .monospacedDigit()
            .fontWeight(isToday ? .semibold : .regular)
            .foregroundStyle(isToday ? AnyShapeStyle(.white) : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .frame(width: 28, height: 28)
            .background { if isToday { Circle().fill(Color.accentColor) } }
            .accessibilityLabel(Text(verbatim: date.formatted(date: .complete, time: .omitted)))
    }
}
