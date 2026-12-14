import Foundation

public enum Destino: String, Codable, Sendable, CaseIterable { case lixeira, definitivo }

public struct Resultado: Sendable {
    public var naLixeira: Int64 = 0  // só libera ao esvaziar
    public var liberados: Int64 = 0  // saiu de vez
    public var removidos: [String] = []  // ids
    public var falhas: [(nome: Frase, motivo: Frase)] = []
    public var total: Int64 { naLixeira + liberados }
    public init() {}
}

public struct Faxineiro {
    let amb: Ambiente, guarda: Guarda
    public init(_ amb: Ambiente, guarda: Guarda) { self.amb = amb; self.guarda = guarda }

    public func remover(_ itens: [Item], destino: Destino, progresso: (Int, Item) -> Void = { _, _ in }) -> Resultado {
        var r = Resultado()
        for (i, item) in itens.enumerated() {
            progresso(i, item)
            if let motivo = item.retido { r.falhas.append((item.nome, motivo)); continue }
            // Já saiu sozinho (em exFAT, apagar "x" leva junto o "._x"): não é falha e não conta como espaço liberado.
            if Self.sumiu(item) { r.removidos.append(item.id); continue }
            if item.acao == .liberar {
                let antes = Nuvem.medir(item.caminho).local
                switch guarda.avaliar(item.caminho, .nuvem, liberar: true) {
                case .recusa(let m): r.falhas.append((item.nome, m))
                case .pode(let c):
                    if let m = Nuvem.liberar(c) {
                        r.falhas.append((item.nome, m))
                    } else {
                        r.removidos.append(item.id); r.liberados += max(0, antes - Nuvem.medir(c).local)
                    }
                }
                continue
            }
            do {
                let deVez = try remover(item, destino)
                r.removidos.append(item.id)
                if deVez { r.liberados += item.bytes } else { r.naLixeira += item.bytes }
            } catch let f as Falha { r.falhas.append((item.nome, f.motivo)) } catch {
                r.falhas.append((item.nome, Frase(error.localizedDescription)))
            }
        }
        return r
    }

    private static func sumiu(_ i: Item) -> Bool {
        if case .simulador = i.acao { return false }
        var s = stat(); return i.caminho.hasPrefix("/") && lstat(i.caminho, &s) != 0 && errno == ENOENT
    }

    struct Falha: Error { let motivo: Frase }

    private func remover(_ item: Item, _ destino: Destino) throws -> Bool {
        if case .simulador(let udid) = item.acao {
            guard UUID(uuidString: udid) != nil else { throw Falha(motivo: "UDID?") }
            let s = Shell.rodar("/usr/bin/xcrun", ["simctl", "delete", udid], limite: 120)
            if !s.ok { throw Falha(motivo: Frase(s.err)) }
            return true
        }
        let caminho: String
        switch guarda.avaliar(item.caminho, item.contexto) {
        case .recusa(let m): throw Falha(motivo: m)
        case .pode(let c): caminho = c
        }
        switch item.acao {
        case .simulador, .liberar: return true
        case .worktree(let repo):
            // Confere tudo de novo: pode ter mudado desde a varredura. Sem --force: o git tem a última palavra.
            if let m = Worktrees.motivoParaManter(caminho, repo: repo, processos: amb.processos()) { throw Falha(motivo: m) }
            let s = Shell.git(repo, ["worktree", "remove", caminho], limite: 120)
            if !s.ok { throw Falha(motivo: Frase(s.err.trimmingCharacters(in: .whitespacesAndNewlines))) }
            return true
        case .finder:
            let s = Shell.rodar(
                "/usr/bin/osascript",
                ["-e", "tell application \"Finder\" to delete (POSIX file \(Shell.aspasAppleScript(caminho)) as alias)"], limite: 300)
            if !s.ok {
                throw Falha(
                    motivo: Frase(
                        "O Finder não removeu (senha cancelada ou sem permissão)",
                        "Finder did not remove it (password cancelled or not allowed)"))
            }
            return false
        case .historicoFirefox:
            try amb.mandarParaLixeira(try Privacidade.copiaDeSeguranca(caminho))
            try Privacidade.limparHistoricoFirefox(caminho)
            return true
        case .padrao, .definitivo:
            if item.contexto == .projeto, let m = Projetos.motivoParaManter(caminho, processos: amb.processos()) { throw Falha(motivo: m) }
            let deVez = item.acao == .definitivo || destino == .definitivo
            func tirar(_ c: String) throws {
                let u = URL(fileURLWithPath: c)
                if deVez { try FileManager.default.removeItem(at: u) } else { try amb.mandarParaLixeira(u) }
            }
            do { try tirar(caminho) } catch {
                let e = error as NSError
                if e.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(e.code) {
                    throw Falha(motivo: Frase("Sem permissão do macOS", "Not permitted by macOS"))
                }
                throw error
            }
            for j in item.juntos where Leitura.existe(j) {
                if case .pode(let c) = guarda.avaliar(j, item.contexto) { try? tirar(c) }
            }
            return deVez
        }
    }
}
