import AppKit
import FaxinaCore
import ServiceManagement
import SwiftUI

enum Tema: String, CaseIterable {
    case sistema, claro, escuro
    var nome: Frase {
        switch self {
        case .sistema: Frase("Seguir o sistema", "Follow system")
        case .claro: Frase("Claro", "Light")
        case .escuro: Frase("Escuro", "Dark")
        }
    }
}
enum CorDeDestaque: String, CaseIterable {
    case menta, ambar, azul, coral, lilas
    var hex: (UInt32, UInt32) {
        switch self {
        case .menta: (0x0B8A5F, 0x3FE0A0)
        case .ambar: (0xA86500, 0xFFB938)
        case .azul: (0x1767C9, 0x62B0FF)
        case .coral: (0xC23B2A, 0xFF7B66)
        case .lilas: (0x6D46C8, 0xB79BFF)
        }
    }
    var cor: Color { Color(hex.0, hex.1) }
    var nome: Frase {
        switch self {
        case .menta: Frase("Menta", "Mint")
        case .ambar: Frase("Âmbar", "Amber")
        case .azul: Frase("Azul", "Blue")
        case .coral: "Coral"
        case .lilas: Frase("Lilás", "Lilac")
        }
    }
}

@MainActor @Observable final class Prefs {
    static let eu = Prefs()
    @ObservationIgnored private let d = UserDefaults.standard

    var idioma: Idioma { didSet { Idioma.atual = idioma; d.set(idioma.rawValue, forKey: "idioma") } }
    var tema: Tema { didSet { d.set(tema.rawValue, forKey: "tema"); aplicarTema() } }
    var cor: CorDeDestaque { didSet { d.set(cor.rawValue, forKey: "cor"); Icone.aplicarNoDock(cor) } }
    var destino: Destino { didSet { d.set(destino.rawValue, forKey: "destino") } }
    var sons: Bool { didSet { d.set(sons, forKey: "sons") } }
    var tirarDoDock: Bool { didSet { d.set(tirarDoDock, forKey: "tirarDoDock") } }
    var avisarDisco: Bool { didSet { d.set(avisarDisco, forKey: "avisarDisco"); if avisarDisco { Avisos.pedirPermissao() } } }
    var avisarApps: Bool { didSet { d.set(avisarApps, forKey: "avisarApps"); if avisarApps { Avisos.pedirPermissao() } } }
    var agenda: Agenda {
        didSet { gravar(agenda, "agenda"); if agenda.ligada && !oldValue.ligada { agendaLigadaEm = Date(); Avisos.pedirPermissao() } }
    }
    var agendaLigadaEm: Date { didSet { d.set(agendaLigadaEm, forKey: "agendaLigadaEm") } }
    var ultimaAgendada: Date? { didSet { d.set(ultimaAgendada, forKey: "ultimaAgendada") } }
    var aceitouAutomatica: Bool { didSet { d.set(aceitouAutomatica, forKey: "aceitouAutomatica") } }
    var protegidos: [String] { didSet { d.set(protegidos, forKey: "protegidos") } }
    var ignoradas: [String: String] { didSet { d.set(ignoradas, forKey: "ignoradas") } }
    var pastasDeCopias: [String] { didSet { d.set(pastasDeCopias, forKey: "pastasDeCopias") } }
    var copiasComDependencias: Bool { didSet { d.set(copiasComDependencias, forKey: "copiasComDependencias") } }
    var viuBoasVindas: Bool { didSet { d.set(viuBoasVindas, forKey: "viuBoasVindas") } }
    /// Bytes limpos por seção, desde a primeira limpeza.
    var limpos: [String: Int64] { didSet { gravar(limpos, "limpos") } }
    /// O que o Faxina mandou para a Lixeira e ainda está lá: não conta duas vezes ao esvaziar.
    var naLixeira: Int64 { didSet { d.set(naLixeira, forKey: "naLixeira") } }

    private init() {
        func ler<T: Decodable>(_ k: String, _ t: T.Type) -> T? {
            UserDefaults.standard.data(forKey: k).flatMap { try? JSONDecoder().decode(t, from: $0) }
        }
        d.register(defaults: ["sons": true])
        idioma = d.string(forKey: "idioma").flatMap(Idioma.init) ?? Idioma.atual
        tema = d.string(forKey: "tema").flatMap(Tema.init) ?? .sistema; cor = d.string(forKey: "cor").flatMap(CorDeDestaque.init) ?? .menta
        destino = d.string(forKey: "destino").flatMap(Destino.init) ?? .lixeira
        sons = d.bool(forKey: "sons"); tirarDoDock = d.bool(forKey: "tirarDoDock")
        avisarDisco = d.bool(forKey: "avisarDisco"); avisarApps = d.bool(forKey: "avisarApps")
        agenda = ler("agenda", Agenda.self) ?? Agenda(); agendaLigadaEm = d.object(forKey: "agendaLigadaEm") as? Date ?? Date()
        ultimaAgendada = d.object(forKey: "ultimaAgendada") as? Date
        aceitouAutomatica = d.bool(forKey: "aceitouAutomatica"); protegidos = d.stringArray(forKey: "protegidos") ?? []
        ignoradas = d.dictionary(forKey: "ignoradas") as? [String: String] ?? [:]
        pastasDeCopias = d.stringArray(forKey: "pastasDeCopias") ?? Copias.pastasPadrao(NSHomeDirectory())
        copiasComDependencias = d.bool(forKey: "copiasComDependencias")
        viuBoasVindas = d.bool(forKey: "viuBoasVindas"); limpos = ler("limpos", [String: Int64].self) ?? [:]
        naLixeira = Int64(d.integer(forKey: "naLixeira"))
        Idioma.atual = idioma
    }
    private func gravar<T: Encodable>(_ v: T, _ k: String) { d.set(try? JSONEncoder().encode(v), forKey: k) }
    func aplicarTema() { NSApp.appearance = tema == .sistema ? nil : NSAppearance(named: tema == .claro ? .aqua : .darkAqua) }

    var totalLimpo: Int64 { limpos.values.reduce(0, +) }
    static let marcos: [Int64] = [10, 50, 100, 500, 1000].map { $0 * 1_000_000_000 }
    /// Soma à seção e devolve o marco que acabou de ser alcançado, se houver.
    func somar(_ r: Resultado, secao: Secao) -> Int64? {
        let antes = totalLimpo
        if secao == .lixeira {
            limpos[secao.chave, default: 0] += max(0, r.liberados - naLixeira); naLixeira = max(0, naLixeira - r.liberados)
        } else {
            limpos[secao.chave, default: 0] += r.total; naLixeira += r.naLixeira
        }
        return Self.marcos.last { antes < $0 && totalLimpo >= $0 }
    }
    func proteger(_ c: String) { if !protegidos.contains(c) { protegidos.append(c) } }

    var abreNoLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set { try? newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
    }
}

enum Som {
    @MainActor static func clique() { tocar("Tink") }
    @MainActor static func pronto() { tocar("Glass") }
    @MainActor private static func tocar(_ n: String) { if Prefs.eu.sons { NSSound(named: n)?.play() } }
}
