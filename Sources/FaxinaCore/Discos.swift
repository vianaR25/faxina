import AppKit
import Foundation

public enum Discos {
    /// Lixeira do disco, arquivos ._ e .DS_Store. Sai de vez: na Lixeira do mesmo disco, nada seria liberado.
    public static func lixo(_ v: Volume, cancelar: Cancelamento? = nil) -> [Grupo] {
        guard !v.soOlhar, !v.interno else { return [] }
        let t = v.caminho + "/.Trashes/\(getuid())"
        let lixeira = mapaParalelo(Leitura.filhos(t).itens.filter { $0.nome != ".DS_Store" }) { f in
            Item(
                nome: Frase(f.nome), detalhe: Frase(".Trashes"), caminho: f.caminho,
                bytes: Medidor.medir(f.caminho, cancelar: cancelar).bytes, marcado: true, acao: .definitivo, contexto: .disco)
        }
        var pontos: [Item] = [], ds: [Item] = [], pilha = [v.caminho]
        while let p = pilha.popLast() {
            if cancelar?.cancelado == true { break }
            for f in Leitura.filhos(p).itens where !f.link && !f.montagem {
                if f.pasta {
                    if ![".Trashes", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems"].contains(f.nome) {
                        pilha.append(f.caminho)
                    }; continue
                }
                func item() -> Item {
                    Item(
                        nome: Frase(f.nome), detalhe: Frase(String(p.dropFirst(v.caminho.count))), caminho: f.caminho, bytes: f.bytes,
                        marcado: true, acao: .definitivo, contexto: .disco)
                }
                if f.nome == ".DS_Store" {
                    ds.append(item())
                } else if f.nome.hasPrefix("._"), v.semMetadados, appleDouble(f.caminho) {
                    pontos.append(item())
                }
            }
        }
        return [
            Grupo(
                id: v.caminho + "#t", titulo: Frase("Lixeira do disco", "Disk Trash"),
                descricao: Frase("Arquivos apagados que ainda ocupam este disco", "Deleted files still taking space on this disk"),
                itens: lixeira),
            Grupo(
                id: v.caminho + "#p", titulo: Frase("Arquivos ._ do Mac", "Mac ._ files"),
                descricao: Frase(
                    "Arquivos auxiliares que o macOS cria em discos de outros sistemas",
                    "Helper files macOS creates on disks from other systems"), itens: pontos),
            Grupo(
                id: v.caminho + "#d", titulo: ".DS_Store",
                descricao: Frase("Ajustes de visualização do Finder; ele recria", "Finder view settings; it recreates them"), itens: ds),
        ].filter { !$0.itens.isEmpty }
    }
    /// Confere a assinatura do formato: um arquivo seu chamado "._algo" não entra.
    static func appleDouble(_ c: String) -> Bool {
        guard let h = FileHandle(forReadingAtPath: c) else { return false }
        defer { try? h.close() }
        return (try? h.read(upToCount: 4)) == Data([0x00, 0x05, 0x16, 0x07])
    }
    public static func quemUsa(_ v: Volume) -> [NSRunningApplication] {
        let s = Shell.rodar("/usr/sbin/lsof", ["-t", "-f", "--", v.caminho], limite: 20)
        let pids = Set(s.out.split(separator: "\n").compactMap { Int32($0) })
        return NSWorkspace.shared.runningApplications.filter { pids.contains($0.processIdentifier) && $0.activationPolicy != .prohibited }
    }
    public static func ejetar(_ v: Volume) -> Frase? {
        do { try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: v.caminho)); return nil } catch {
            let q = quemUsa(v).compactMap(\.localizedName)
            return q.isEmpty
                ? Frase("O disco está em uso", "The disk is in use")
                : Frase("Em uso por: \(q.joined(separator: ", "))", "In use by: \(q.joined(separator: ", "))")
        }
    }
}
