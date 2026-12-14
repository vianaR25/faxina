import AppKit
import Foundation

public enum Lixeira {
    public struct Estado: Sendable {
        public var itens: [Item] = [], bytes: Int64 = 0
        /// Sem Acesso Total ao Disco o macOS não deixa ler a Lixeira.
        public var negado = false
        public init(itens: [Item] = [], bytes: Int64 = 0, negado: Bool = false) {
            self.itens = itens; self.bytes = bytes; self.negado = negado
        }
    }
    public static func ler(_ amb: Ambiente, cancelar: Cancelamento? = nil) -> Estado {
        let (fs, e) = Leitura.filhos(amb.home + "/.Trash")
        // A lixeira do iCloud fica em outra pasta, mas o Finder mostra as duas juntas.
        let nuvem = Nuvem.naLixeira(amb.home, noMac: true)
        if Leitura.negado(e) { return Estado(itens: nuvem, bytes: nuvem.reduce(0) { $0 + $1.bytes }, negado: true) }
        let itens =
            (nuvem
            + mapaParalelo(fs.filter { $0.nome != ".DS_Store" }) { f -> Item in
                let u = URL(fileURLWithPath: f.caminho)
                let quando = (try? u.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate
                return Item(
                    nome: Frase(f.nome), caminho: f.caminho, bytes: Medidor.medir(f.caminho, cancelar: cancelar).bytes, data: quando,
                    marcado: true, acao: .definitivo, contexto: .lixeira)
            }).sorted { $0.bytes > $1.bytes }
        return Estado(itens: itens, bytes: itens.reduce(0) { $0 + $1.bytes })
    }
    /// Apaga de vez. O que for do administrador fica para o Finder, que pede a senha.
    public static func esvaziar(_ amb: Ambiente, estado: Estado) -> Resultado {
        var r = Resultado()
        if !estado.negado {
            r = Faxineiro(amb, guarda: Guarda(amb)).remover(estado.itens, destino: .definitivo)
            Nuvem.conferir(amb, guarda: Guarda(amb), itens: estado.itens.filter { r.removidos.contains($0.id) })
            if r.falhas.isEmpty { return r }
        }
        let s = Shell.rodar("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty trash"], limite: 900)
        if s.ok {
            r.falhas = []; r.liberados = max(r.liberados, estado.bytes)
        } else if estado.negado {
            r.falhas = [("Lixeira", Frase("O macOS não deixou o Finder esvaziar", "macOS did not let Finder empty it"))]
        }
        return r
    }
}
