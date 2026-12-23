import Foundation

/// Dias mostrados no calendário (lógica pura, testada em Tests/).
public enum MonthGrid {
    /// 6 semanas, para o painel não mudar de altura entre os meses.
    public static let dayCount = 42

    /// Os 42 dias a partir do começo da semana em que cai o dia 1 do mês,
    /// respeitando o primeiro dia da semana do `calendar`.
    public static func days(ofMonth date: Date, calendar: Calendar) -> [Date] {
        guard let first = calendar.dateInterval(of: .month, for: date)?.start else { return [] }
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return (0..<dayCount).compactMap { calendar.date(byAdding: .day, value: $0 - leading, to: first) }
    }

    /// Começo do mês `offset` meses adiante (negativo volta).
    public static func month(_ date: Date, offsetBy offset: Int, calendar: Calendar) -> Date {
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? date
        return calendar.date(byAdding: .month, value: offset, to: first) ?? date
    }

    /// Põe o primeiro dia da semana na frente. `symbols` começa no domingo, como em `Calendar`.
    public static func weekdays(_ symbols: [String], firstWeekday: Int) -> [String] {
        guard symbols.count == 7, (1...7).contains(firstWeekday) else { return symbols }
        return Array(symbols[(firstWeekday - 1)...] + symbols[..<(firstWeekday - 1)])
    }
}
