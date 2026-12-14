import CScan
import Foundation

/// Nó do mapa do disco. Arquivos pequenos ficam somados em `soltos`, para o mapa caber na memória.
public final class No: Identifiable, @unchecked Sendable {
    public let nome: String
    public internal(set) weak var pai: No?
    public let pasta: Bool
    public internal(set) var bytes: Int64
    public internal(set) var itens: Int
    public internal(set) var filhos: [No] = []
    public internal(set) var soltos: Int64 = 0
    public internal(set) var nSoltos = 0
    public internal(set) var negado = false
    private let raiz: String?

    init(nome: String, pai: No?, pasta: Bool, bytes: Int64 = 0, raiz: String? = nil) {
        self.nome = nome; self.pai = pai; self.pasta = pasta; self.bytes = bytes; self.itens = 1; self.raiz = raiz
    }
    public var id: ObjectIdentifier { ObjectIdentifier(self) }
    public var caminho: String {
        if let raiz { return raiz }
        let p = pai?.caminho ?? ""; return p == "/" ? "/" + nome : p + "/" + nome
    }
    public var trilha: [No] { var r = [self], p = pai; while let x = p { r.insert(x, at: 0); p = x.pai }; return r }

    /// Tira um nó já removido do disco e corrige os totais até a raiz.
    public func soltarDoPai() {
        pai?.filhos.removeAll { $0 === self }
        var p = pai; while let x = p { x.bytes -= bytes; x.itens -= itens; p = x.pai }
    }
}

public final class Lente: @unchecked Sendable {
    public struct Parcial: Sendable { public var itens = 0, bytes: Int64 = 0; public var topo: [(nome: String, bytes: Int64)] = [] }
    private let cond = NSCondition()
    private var fila: [(No, String, Int)] = []
    private var ativos = 0
    private var links = Set<UInt64>()
    private var totalItens = 0, totalBytes: Int64 = 0
    private var topo: [Int64] = [], nomesTopo: [String] = []
    private let cancelar: Cancelamento
    static let minimoDeArquivo: Int64 = 2_000_000

    public init(cancelar: Cancelamento = Cancelamento()) { self.cancelar = cancelar }

    public var parcial: Parcial {
        cond.lock(); defer { cond.unlock() }
        return Parcial(itens: totalItens, bytes: totalBytes, topo: zip(nomesTopo, topo).map { ($0, $1) }.sorted { $0.1 > $1.1 })
    }

    public func mapear(_ caminho: String, threads: Int = max(4, ProcessInfo.processInfo.activeProcessorCount)) -> No {
        let raiz = No(nome: (caminho as NSString).lastPathComponent, pai: nil, pasta: true, raiz: caminho)
        fila = [(raiz, caminho, -1)]
        let g = DispatchGroup()
        for _ in 0..<threads {
            g.enter()
            let t = Thread {
                self.trabalhar(); g.leave()
            }
            t.stackSize = 1 << 20; t.qualityOfService = .userInitiated; t.start()
        }
        g.wait()
        _ = somar(raiz)
        return raiz
    }

    private func trabalhar() {
        while true {
            cond.lock()
            while fila.isEmpty && ativos > 0 { cond.wait() }
            guard !cancelar.cancelado, let (no, caminho, ramo) = fila.popLast() else { cond.broadcast(); cond.unlock(); return }
            ativos += 1; cond.unlock()

            var subs: [(No, String, Int)] = [], multi: [(UInt64, Int64)] = [], n = 0, b: Int64 = 0, grandes: [No] = []
            let base = caminho == "/" ? "/" : caminho + "/"
            let erro = listar(caminho) { e in
                let x = e.pointee; n += 1
                if x.type == UInt8(CS_PASTA) {
                    if x.is_mount != 0 || x.flags & SF_SO_NA_NUVEM != 0 { return }
                    let nome = String(cString: x.name)
                    subs.append((No(nome: nome, pai: no, pasta: true), base + nome, ramo))
                } else if x.nlink > 1 {
                    multi.append((x.fileid, x.alloc))
                } else {
                    b += x.alloc
                    if x.alloc >= Self.minimoDeArquivo {
                        grandes.append(No(nome: String(cString: x.name), pai: no, pasta: false, bytes: x.alloc))
                    } else {
                        no.soltos += x.alloc; no.nSoltos += 1
                    }
                }
            }
            no.negado = Leitura.negado(erro)
            no.filhos = grandes + subs.map(\.0)

            cond.lock()
            for (id, t) in multi where links.insert(id).inserted { b += t; no.soltos += t; no.nSoltos += 1 }
            if ramo < 0 {
                nomesTopo = subs.map(\.0.nome); topo = Array(repeating: 0, count: subs.count)
                subs = subs.enumerated().map { ($1.0, $1.1, $0) }
            } else {
                topo[ramo] += b
            }
            totalItens += n; totalBytes += b
            fila += subs; ativos -= 1
            cond.broadcast(); cond.unlock()
        }
    }

    private func somar(_ raiz: No) -> Int64 {
        // Pós-ordem sem recursão: há pastas bem fundas em node_modules.
        var ordem: [No] = [], pilha = [raiz]
        while let n = pilha.popLast() { ordem.append(n); pilha += n.filhos }
        for n in ordem.reversed() where n.pasta {
            n.bytes = n.soltos + n.filhos.reduce(0) { $0 + $1.bytes }
            n.itens = 1 + n.nSoltos + n.filhos.reduce(0) { $0 + $1.itens }
            n.filhos.sort { $0.bytes > $1.bytes }
            // Pastinhas insignificantes viram "soltos": o mapa não mostraria.
            if n.filhos.count > 60 {
                let corte = n.filhos[60...].filter { $0.bytes < 1_000_000 }
                if !corte.isEmpty {
                    n.soltos += corte.reduce(0) { $0 + $1.bytes }; n.nSoltos += corte.reduce(0) { $0 + $1.itens }
                    let ids = Set(corte.map(\.id)); n.filhos.removeAll { ids.contains($0.id) }
                }
            }
        }
        return raiz.bytes
    }
}
