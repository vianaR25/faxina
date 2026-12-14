import Foundation

public struct Agenda: Codable, Equatable, Sendable {
    public enum Periodo: String, Codable, CaseIterable, Sendable {
        case manha, tarde, noite
        public var horas: Range<Int> {
            switch self {
            case .manha: 8..<12
            case .tarde: 13..<18
            case .noite: 19..<23
            }
        }
        public var nome: Frase {
            switch self {
            case .manha: Frase("Manhã", "Morning")
            case .tarde: Frase("Tarde", "Afternoon")
            case .noite: Frase("Noite", "Evening")
            }
        }
    }
    public var ligada = false
    public var mensal = false
    public var diaDaSemana = 2  // 1 = domingo
    public var diaDoMes = 1  // 1 a 28
    public var periodo = Periodo.tarde
    public var minimo: Int64 = 1_000_000_000
    public var automatica = false
    public init() {}

    /// Último horário marcado que já chegou. Se a varredura mais recente é anterior a ele, está na hora (ou atrasada).
    public func ultimoMarcado(ate agora: Date, calendario c: Calendar = .current) -> Date? {
        var d = DateComponents(); d.hour = periodo.horas.lowerBound; d.minute = 0; d.second = 0
        if mensal { d.day = min(28, max(1, diaDoMes)) } else { d.weekday = diaDaSemana }
        return c.nextDate(after: agora.addingTimeInterval(1), matching: d, matchingPolicy: .nextTime, direction: .backward)
    }
    public func proximo(apos agora: Date, calendario c: Calendar = .current) -> Date? {
        var d = DateComponents(); d.hour = periodo.horas.lowerBound; d.minute = 0; d.second = 0
        if mensal { d.day = min(28, max(1, diaDoMes)) } else { d.weekday = diaDaSemana }
        return c.nextDate(after: agora, matching: d, matchingPolicy: .nextTime)
    }
    public func deveRodar(agora: Date, ultima: Date?, ligadaEm: Date, calendario: Calendar = .current) -> Bool {
        guard ligada, let m = ultimoMarcado(ate: agora, calendario: calendario) else { return false }
        return m > (ultima ?? ligadaEm)
    }
}
