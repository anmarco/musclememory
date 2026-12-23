import Foundation
import ClockCalendar
import CoreGraphics
import MiddlePaste
import TouchEngine

// Harness mínimo (sem XCTest/SwiftPM): cada caso alimenta a máquina com frames
// sintéticos num relógio falso e compara as ações emitidas.

var failures = 0
var passed = 0

func check(_ name: String, _ got: [TapAction], _ expected: [TapAction], line: Int = #line) {
    if got == expected {
        passed += 1
    } else {
        failures += 1
        print("FALHOU [\(name)] linha \(line)\n  esperado: \(expected)\n  obtido:   \(got)")
    }
}

func checkTrue(_ name: String, _ cond: Bool, line: Int = #line) {
    if cond { passed += 1 } else { failures += 1; print("FALHOU [\(name)] linha \(line)") }
}

func f(_ id: Int32, _ x: Double = 50, _ y: Double = 40, major: Float = 8) -> Contact {
    Contact(id: id, xMM: x, yMM: y, majorAxis: major)
}

let empty = TouchFrame([])

/// Toque parado de `fingers` dedos, de `t` até `t + dur`. Devolve as ações.
func tap(_ m: TapStateMachine, at t: Double, fingers: Int = 1, dur: Double = 0.05) -> [TapAction] {
    let contacts = (0..<fingers).map { f(Int32($0 + 1), 40 + Double($0) * 15) }
    var a = m.handle(frame: TouchFrame(contacts), at: t)
    a += m.handle(frame: TouchFrame(contacts), at: t + dur / 2)
    a += m.handle(frame: empty, at: t + dur)
    return a
}

/// Toque de um dedo em (x, y).
func tap1(_ m: TapStateMachine, at t: Double, x: Double, y: Double, dur: Double = 0.05) -> [TapAction] {
    var a = m.handle(frame: TouchFrame([f(1, x, y)]), at: t)
    a += m.handle(frame: empty, at: t + dur)
    return a
}

/// Um dedo encosta em `t` e arrasta 10 mm até `t + dur`, depois levanta.
func drag(_ m: TapStateMachine, at t: Double, dur: Double = 0.3, lift: Bool = true) -> [TapAction] {
    var a: [TapAction] = []
    for i in 0...5 {
        a += m.handle(frame: TouchFrame([f(9, 50 + Double(i) * 2)]), at: t + dur * Double(i) / 5)
    }
    if lift { a += m.handle(frame: empty, at: t + dur + 0.01) }
    return a
}

// MARK: - Casos

do {
    let m = TapStateMachine()
    check("tap: press na hora", tap(m, at: 0), [.press(.left, clickCount: 1)])
    check("tap: segura até o timeout", m.tick(at: 0.1), [])
    check("tap: solta no timeout", m.tick(at: 0.25), [.release(.left, clickCount: 1)])
    checkTrue("tap: nada pressionado", m.heldLeft == nil)
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    check("duplo tap rápido", tap(m, at: 0.10),
          [.release(.left, clickCount: 1), .press(.left, clickCount: 2)])
    check("duplo tap: solta", m.tick(at: 0.5), [.release(.left, clickCount: 2)])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    _ = m.tick(at: 0.3)
    check("duplo tap lento (dentro do intervalo)", tap(m, at: 0.35), [.press(.left, clickCount: 2)])
    _ = m.tick(at: 0.7)
    check("triplo tap", tap(m, at: 0.75), [.press(.left, clickCount: 3)])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    _ = m.tick(at: 0.3)
    check("tap fora do intervalo de duplo clique", tap(m, at: 1.0), [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    check("tap-arrasta: nada durante", drag(m, at: 0.1, lift: false), [])
    checkTrue("tap-arrasta: arrastando com count 1", m.heldLeft?.dragging == true && m.heldLeft?.clickCount == 1)
    check("tap-arrasta: solta ao levantar", m.handle(frame: empty, at: 0.5), [.release(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    _ = tap(m, at: 0.10)
    check("tap, tap, arrasta: nada durante", drag(m, at: 0.20, lift: false), [])
    checkTrue("tap, tap, arrasta: count 2 (palavra por palavra)",
              m.heldLeft?.dragging == true && m.heldLeft?.clickCount == 2)
    check("tap, tap, arrasta: solta", m.handle(frame: empty, at: 0.6), [.release(.left, clickCount: 2)])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    // Encosta e fica parado além do tempo de tap: vira arrasto, não clique.
    _ = m.handle(frame: TouchFrame([f(5)]), at: 0.1)
    _ = m.tick(at: 0.35)
    checkTrue("tap + segurar parado vira arrasto", m.heldLeft?.dragging == true)
    check("tap + segurar: solta só uma vez", m.handle(frame: empty, at: 0.6), [.release(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    check("2 dedos = direito", tap(m, at: 0, fingers: 2),
          [.press(.right, clickCount: 1), .release(.right, clickCount: 1)])
    check("3 dedos = meio", tap(m, at: 1, fingers: 3),
          [.press(.middle, clickCount: 1), .release(.middle, clickCount: 1)])
    check("4 dedos = nada", tap(m, at: 2, fingers: 4), [])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.buttonMap = .lmr
    m.config = cfg
    check("lmr: 2 dedos = meio", tap(m, at: 0, fingers: 2),
          [.press(.middle, clickCount: 1), .release(.middle, clickCount: 1)])
    check("lmr: 3 dedos = direito", tap(m, at: 1, fingers: 3),
          [.press(.right, clickCount: 1), .release(.right, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var a: [TapAction] = []
    for i in 0...5 {
        let dy = Double(i) * 3
        a += m.handle(frame: TouchFrame([f(1, 40, 40 + dy), f(2, 55, 40 + dy)]), at: Double(i) * 0.02)
    }
    a += m.handle(frame: empty, at: 0.12)
    check("scroll de 2 dedos não clica", a, [])
}

do {
    let m = TapStateMachine()
    check("toque longo não clica", tap(m, at: 0, dur: 0.5), [])
}

do {
    let m = TapStateMachine()
    m.keyPressed(at: 0)
    check("DWT: tap logo após tecla é ignorado", tap(m, at: 0.1), [])
    check("DWT: depois do timeout volta a clicar", tap(m, at: 1.0), [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var a = m.handle(frame: TouchFrame([f(1)]), at: 0)
    a += m.physicalButton(at: 0.03)
    a += m.handle(frame: empty, at: 0.08)
    check("clique físico não gera tap", a, [])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    check("clique físico solta o botão virtual", m.physicalButton(at: 0.06), [.release(.left, clickCount: 1)])
    check("clique físico: nada pendente", m.tick(at: 1), [])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    check("tap seguido de tap com 2 dedos", tap(m, at: 0.1, fingers: 2),
          [.release(.left, clickCount: 1), .press(.right, clickCount: 1), .release(.right, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.dragLock = .timeout
    m.config = cfg
    _ = tap(m, at: 0)
    check("drag lock: não solta ao levantar", drag(m, at: 0.1), [])
    checkTrue("drag lock: ainda pressionado", m.heldLeft != nil)
    check("drag lock: retoma o arrasto", drag(m, at: 0.5), [])
    check("drag lock: solta no timeout", m.tick(at: 1.2), [.release(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.dragLock = .timeout
    m.config = cfg
    _ = tap(m, at: 0)
    _ = drag(m, at: 0.1)
    check("drag lock: tap termina o arrasto", tap(m, at: 0.5), [.release(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.palmMajorAxisThreshold = 20
    m.config = cfg
    let palm = f(7, 10, 10, major: 30)
    var a = m.handle(frame: TouchFrame([palm]), at: 0)
    a += m.handle(frame: TouchFrame([palm, f(1)]), at: 1.0)
    a += m.handle(frame: TouchFrame([palm]), at: 1.05)
    check("palma é ignorada", a, [.press(.left, clickCount: 1)])
}

// MARK: - Conflitos com gestos do macOS

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    // Começo de um scroll: um dedo pousa, depois o segundo.
    var a = m.handle(frame: TouchFrame([f(1, 50, 40)]), at: 0.10)
    a += m.handle(frame: TouchFrame([f(1, 50, 40), f(2, 65, 40)]), at: 0.12)
    check("tap + scroll: solta o botão quando o 2º dedo chega", a, [.release(.left, clickCount: 1)])
    var b: [TapAction] = []
    for i in 1...5 {
        let dy = Double(i) * 3
        b += m.handle(frame: TouchFrame([f(1, 50, 40 + dy), f(2, 65, 40 + dy)]), at: 0.12 + Double(i) * 0.02)
    }
    b += m.handle(frame: empty, at: 0.3)
    check("tap + scroll: nenhum clique depois", b, [])
    checkTrue("tap + scroll: nada pressionado", m.heldLeft == nil)
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    _ = drag(m, at: 0.1, lift: false)
    checkTrue("arrasto em andamento", m.heldLeft?.dragging == true)
    // Entram mais dois dedos (swipe de 3 dedos).
    let a = m.handle(frame: TouchFrame([f(9, 60), f(2, 75), f(3, 90)]), at: 0.45)
    check("arrasto + swipe: solta o botão", a, [.release(.left, clickCount: 1)])
    var b: [TapAction] = []
    for i in 1...5 {
        let dx = Double(i) * 4
        b += m.handle(frame: TouchFrame([f(9, 60 + dx), f(2, 75 + dx), f(3, 90 + dx)]), at: 0.45 + Double(i) * 0.02)
    }
    b += m.handle(frame: empty, at: 0.6)
    check("arrasto + swipe: nada depois", b, [])
    checkTrue("arrasto + swipe: nada pressionado", m.heldLeft == nil && m.nextDeadline == nil)
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    _ = m.handle(frame: TouchFrame([f(9)]), at: 0.1)
    _ = m.tick(at: 0.35) // parado: vira arrasto
    check("arrasto parado + 2º dedo: solta", m.handle(frame: TouchFrame([f(9), f(2, 70)]), at: 0.4),
          [.release(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    // Polegar apoiado embaixo (y < 15% de 85 mm), parado.
    let thumb = f(7, 60, 5)
    var a = m.handle(frame: TouchFrame([thumb]), at: 0)
    a += m.handle(frame: TouchFrame([thumb]), at: 0.5)
    a += m.handle(frame: TouchFrame([thumb, f(1)]), at: 1.0)
    a += m.handle(frame: TouchFrame([thumb, f(1)]), at: 1.03)
    a += m.handle(frame: TouchFrame([thumb]), at: 1.06)
    check("polegar apoiado + toque = esquerdo", a, [.press(.left, clickCount: 1)])
    check("polegar apoiado: solta normal", m.tick(at: 1.3), [.release(.left, clickCount: 1)])
    check("polegar apoiado: levantar não clica", m.handle(frame: empty, at: 2.0), [])
}

do {
    let m = TapStateMachine()
    // Polegar recém-apoiado (menos que o tempo de tap) + toque do indicador.
    let thumb = f(7, 60, 5)
    var a = m.handle(frame: TouchFrame([thumb]), at: 0)
    a += m.handle(frame: TouchFrame([thumb, f(1)]), at: 0.05)
    a += m.handle(frame: TouchFrame([thumb]), at: 0.10)
    check("polegar recente + toque = esquerdo", a, [.press(.left, clickCount: 1)])
    _ = m.tick(at: 0.4)
    check("polegar recente: não arrasta nem clica depois", m.handle(frame: empty, at: 1.0), [])
    checkTrue("polegar recente: nada pressionado", m.heldLeft == nil)
}

do {
    let m = TapStateMachine()
    let thumb = f(7, 60, 5)
    var a = m.handle(frame: TouchFrame([thumb]), at: 0)
    a += m.handle(frame: TouchFrame([thumb, f(1, 50), f(2, 65)]), at: 1.0)
    a += m.handle(frame: TouchFrame([thumb]), at: 1.05)
    check("polegar apoiado + toque de 2 dedos = direito", a,
          [.press(.right, clickCount: 1), .release(.right, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    check("toque só do polegar ainda clica", tap1(m, at: 0, x: 60, y: 5), [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    check("toque na borda esquerda não clica", tap1(m, at: 0, x: 4, y: 40), [])
    check("toque na borda direita não clica", tap1(m, at: 1, x: 131, y: 40), [])
}

do {
    let m = TapStateMachine()
    // Dedo descansando no meio, outro dedo toca.
    var a = m.handle(frame: TouchFrame([f(5, 90)]), at: 0)
    a += m.handle(frame: TouchFrame([f(5, 90), f(1, 40)]), at: 0.5)
    a += m.handle(frame: TouchFrame([f(5, 90)]), at: 0.55)
    check("dedo apoiado não impede o toque de outro", a, [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.dragLock = .sticky
    m.config = cfg
    _ = tap(m, at: 0)
    check("drag lock fixo: não solta ao levantar", drag(m, at: 0.1), [])
    checkTrue("drag lock fixo: sem prazo", m.nextDeadline == nil)
    check("drag lock fixo: não solta com o tempo", m.tick(at: 10), [])
    check("drag lock fixo: retoma", drag(m, at: 10.1), [])
    check("drag lock fixo: tap solta", tap(m, at: 11), [.release(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.tapAndDrag = false
    m.config = cfg
    check("sem toque-e-arrasta: clique completo", tap(m, at: 0),
          [.press(.left, clickCount: 1), .release(.left, clickCount: 1)])
    check("sem toque-e-arrasta: duplo", tap(m, at: 0.1),
          [.press(.left, clickCount: 2), .release(.left, clickCount: 2)])
    check("sem toque-e-arrasta: arrastar só move", drag(m, at: 0.3), [])
}

do {
    let m = TapStateMachine()
    m.keyPressed(at: 0)
    check("DWT: tecla isolada bloqueia 200 ms", tap(m, at: 0.15), [])
    check("DWT: depois de 200 ms clica", tap(m, at: 0.25), [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    m.keyPressed(at: 0)
    m.keyPressed(at: 0.1) // digitando
    check("DWT: digitando bloqueia 500 ms", tap(m, at: 0.5), [])
    check("DWT: depois de 500 ms clica", tap(m, at: 0.65), [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    var cfg = TapConfig()
    cfg.disableWhileTyping = false
    m.config = cfg
    m.keyPressed(at: 0)
    check("DWT desligado", tap(m, at: 0.05), [.press(.left, clickCount: 1)])
}

do {
    let m = TapStateMachine()
    _ = tap(m, at: 0)
    checkTrue("lastTapTime marcado", m.lastTapTime == 0.05)
}

do {
    var cfg = TapConfig()
    cfg.buttonMap = .lmr
    cfg.dragLock = .sticky
    cfg.tapTimeout = 9
    let data = try! JSONEncoder().encode(cfg)
    let back = try! JSONDecoder().decode(TapConfig.self, from: data)
    checkTrue("config: grava só as opções", back.buttonMap == .lmr && back.dragLock == .sticky && back.tapTimeout == 0.18)
}

// MARK: - Colar com o botão do meio

do {
    let p = CGPoint(x: 100, y: 100)
    checkTrue("seleção: clique simples parado não seleciona",
              !PrimaryRules.mouseUpMaySelect(clickState: 1, from: p, to: CGPoint(x: 101, y: 101)))
    checkTrue("seleção: arrasto seleciona",
              PrimaryRules.mouseUpMaySelect(clickState: 1, from: p, to: CGPoint(x: 140, y: 100)))
    checkTrue("seleção: duplo clique seleciona", PrimaryRules.mouseUpMaySelect(clickState: 2, from: p, to: p))
    checkTrue("seleção: triplo clique seleciona", PrimaryRules.mouseUpMaySelect(clickState: 3, from: nil, to: p))
    checkTrue("seleção: up sem down conhecido não seleciona",
              !PrimaryRules.mouseUpMaySelect(clickState: 1, from: nil, to: p))

    checkTrue("tecla: Shift+seta", PrimaryRules.keyMaySelect(keyCode: 124, flags: .maskShift))
    checkTrue("tecla: Shift+⌥+seta", PrimaryRules.keyMaySelect(keyCode: 123, flags: [.maskShift, .maskAlternate]))
    checkTrue("tecla: seta sozinha não", !PrimaryRules.keyMaySelect(keyCode: 124, flags: []))
    checkTrue("tecla: Shift+letra não", !PrimaryRules.keyMaySelect(keyCode: 0, flags: .maskShift))
    checkTrue("tecla: ⌘A", PrimaryRules.keyMaySelect(keyCode: 0, flags: .maskCommand))
    checkTrue("tecla: ⌘⇧A não", !PrimaryRules.keyMaySelect(keyCode: 0, flags: [.maskCommand, .maskShift]))

    func alvo(_ role: String?, settable: Bool = false, web: Bool = false) -> Bool {
        PrimaryRules.isTextTarget(role: role, selectedRangeSettable: settable, insideWebArea: web)
    }
    checkTrue("alvo: campo de texto", alvo("AXTextField"))
    checkTrue("alvo: Terminal (AXTextArea)", alvo("AXTextArea"))
    checkTrue("alvo: link não", !alvo("AXLink", settable: true, web: true))
    checkTrue("alvo: página web não, mesmo configurável", !alvo("AXWebArea", settable: true, web: true))
    checkTrue("alvo: grupo editável na página", alvo("AXGroup", settable: true, web: true))
    checkTrue("alvo: grupo editável fora da página não", !alvo("AXGroup", settable: true, web: false))
    checkTrue("alvo: grupo não editável não", !alvo("AXGroup", settable: false, web: true))
    checkTrue("alvo: sem papel, editável na página", alvo(nil, settable: true, web: true))
    checkTrue("alvo: aba do Chrome não", !alvo("AXRadioButton", settable: true, web: false))
    checkTrue("alvo: botão configurável não", !alvo("AXButton", settable: true, web: true))
    checkTrue("app nativo: iTerm2", PrimaryRules.hasNativeMiddlePaste(bundleID: "com.googlecode.iterm2"))
    checkTrue("app nativo: Terminal não", !PrimaryRules.hasNativeMiddlePaste(bundleID: "com.apple.Terminal"))
    checkTrue("app nativo: sem bundle não", !PrimaryRules.hasNativeMiddlePaste(bundleID: nil))
}

// MARK: - Calendário no relógio

do {
    checkTrue("relógio: identificador", ClockRules.isClock(identifier: "com.apple.menuextra.clock"))
    checkTrue("relógio: Central de Controle não", !ClockRules.isClock(identifier: "com.apple.menuextra.controlcenter"))
    checkTrue("relógio: sem identificador não", !ClockRules.isClock(identifier: nil))

    checkTrue("relógio: clique abre o painel", ClockRules.action(flags: []) == .togglePanel)
    checkTrue("relógio: Caps Lock não conta", ClockRules.action(flags: .maskAlphaShift) == .togglePanel)
    checkTrue("relógio: ⌥ abre a Central", ClockRules.action(flags: .maskAlternate) == .notificationCenter)
    checkTrue("relógio: ⌘ passa", ClockRules.action(flags: .maskCommand) == .passThrough)
    checkTrue("relógio: ⌃ passa", ClockRules.action(flags: .maskControl) == .passThrough)
    checkTrue("relógio: ⌥⌘ passa", ClockRules.action(flags: [.maskAlternate, .maskCommand]) == .passThrough)

    var cal = Calendar(identifier: .gregorian)
    // Com horário de verão, para pegar conta feita em segundos.
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func ymd(_ d: Date?) -> String {
        guard let d else { return "nil" }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    cal.firstWeekday = 1
    var days = MonthGrid.days(ofMonth: date(2026, 12, 23), calendar: cal)
    checkTrue("mês: 42 dias", days.count == 42)
    checkTrue("mês: semana no domingo", ymd(days.first) == "2026-11-29")
    checkTrue("mês: vira o ano", ymd(days.last) == "2027-1-9")
    cal.firstWeekday = 2
    days = MonthGrid.days(ofMonth: date(2026, 12, 23), calendar: cal)
    checkTrue("mês: semana na segunda", ymd(days.first) == "2026-11-30")
    // 1/11/2026 é domingo: com a semana na segunda, é o último da primeira linha.
    days = MonthGrid.days(ofMonth: date(2026, 11, 10), calendar: cal)
    checkTrue("mês: dia 1 no fim da linha", ymd(days[6]) == "2026-11-1")
    checkTrue("mês: dias sem repetição no horário de verão", Set(days.map { ymd($0) }).count == 42)
    days = MonthGrid.days(ofMonth: date(2028, 2, 10), calendar: cal)
    checkTrue("mês: fevereiro bissexto", days.contains { ymd($0) == "2028-2-29" })

    checkTrue("mês: próximo vira o ano", ymd(MonthGrid.month(date(2026, 12, 31), offsetBy: 1, calendar: cal)) == "2027-1-1")
    checkTrue("mês: anterior a partir do dia 31", ymd(MonthGrid.month(date(2027, 3, 31), offsetBy: -1, calendar: cal)) == "2027-2-1")

    let names = ["D", "S", "T", "Q", "Q", "S", "Sáb"]
    checkTrue("dias: domingo primeiro", MonthGrid.weekdays(names, firstWeekday: 1) == names)
    checkTrue("dias: segunda primeiro", MonthGrid.weekdays(names, firstWeekday: 2) == ["S", "T", "Q", "Q", "S", "Sáb", "D"])
}

print("\(passed) ok, \(failures) falha(s)")
exit(failures == 0 ? 0 : 1)
