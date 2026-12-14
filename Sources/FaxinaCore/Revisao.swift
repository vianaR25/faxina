import AppKit
import Foundation

public struct Tarefa: Identifiable, Hashable, Sendable {
    public var id: String
    public var nome: Frase, descricao: Frase, duracao: Frase
    public var admin: Bool
    public var semVolta = false
    let comando: String  // fixo: nada digitado por alguém chega aqui
}
public enum EstadoTarefa: Equatable, Sendable { case esperando, rodando, pronta(String), falhou(String) }

public enum Revisao {
    static let ls = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    public static let tarefas: [Tarefa] = [
        Tarefa(
            id: "dns", nome: Frase("Limpar o cache de DNS", "Flush the DNS cache"),
            descricao: Frase(
                "O navegador não encontra um site que funciona em outros aparelhos",
                "The browser cannot find a site that works on other devices"), duracao: Frase("1 s", "1 s"), admin: true,
            comando: "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"),
        Tarefa(
            id: "spotlight", nome: Frase("Reindexar o Spotlight", "Reindex Spotlight"),
            descricao: Frase(
                "A busca do Mac deixa arquivos de fora. Depois, o índice leva um tempo para ficar completo",
                "Mac search leaves files out. Afterwards, the index takes a while to complete"),
            duracao: Frase("alguns segundos", "a few seconds"), admin: true,
            comando: "/usr/bin/mdutil -E /"),
        Tarefa(
            id: "abrircom", nome: Frase("Refazer o “Abrir com”", "Rebuild “Open With”"),
            descricao: Frase(
                "No botão direito, a lista de apps tem repetidos ou falta algum",
                "On right-click, the app list has repeats or is missing one"), duracao: Frase("até 1 min", "up to 1 min"), admin: false,
            comando: "\(ls) -r -f -domain local -domain user -domain system"),
        Tarefa(
            id: "quicklook", nome: Frase("Limpar as miniaturas do Quick Look", "Clear Quick Look thumbnails"),
            descricao: Frase("A barra de espaço mostra uma imagem velha ou em branco", "The space bar shows an old or blank image"),
            duracao: Frase("alguns segundos", "a few seconds"), admin: false,
            comando: "/usr/bin/qlmanage -r cache && /usr/bin/qlmanage -r"),
        Tarefa(
            id: "fontes", nome: Frase("Reconstruir o banco de fontes", "Rebuild the font database"),
            descricao: Frase(
                "Letras trocadas ou fontes em dobro. É preciso reiniciar no fim",
                "Swapped letters or doubled fonts. Needs a restart at the end"), duracao: Frase("alguns segundos", "a few seconds"),
            admin: false,
            comando: "/usr/bin/atsutil databases -removeUser"),
        Tarefa(
            id: "snapshots", nome: Frase("Remover os snapshots do Time Machine neste Mac", "Remove Time Machine snapshots on this Mac"),
            descricao: Frase(
                "Cópias temporárias do disco interno. As do disco de backup continuam lá",
                "Temporary copies on the internal disk. The ones on your backup disk stay"), duracao: Frase("até 1 min", "up to 1 min"),
            admin: true, semVolta: true,
            comando:
                "for d in $(/usr/bin/tmutil listlocalsnapshotdates / | /usr/bin/grep -E '^[0-9]{4}-'); do /usr/bin/tmutil deletelocalsnapshots \"$d\" || exit 1; done"
        ),
        Tarefa(
            id: "memoria", nome: Frase("Liberar memória inativa", "Free inactive memory"),
            descricao: Frase(
                "Esvazia o que o sistema guarda de programas já encerrados", "Empties what the system keeps from programs already closed"),
            duracao: Frase("alguns segundos", "a few seconds"), admin: true,
            comando: "/usr/sbin/purge"),
        Tarefa(
            id: "disco", nome: Frase("Verificar o disco", "Verify the disk"),
            descricao: Frase(
                "Procura erros no disco interno e informa o resultado", "Looks for errors on the internal disk and reports the result"),
            duracao: Frase("alguns minutos", "a few minutes"), admin: false,
            comando: "/usr/sbin/diskutil verifyVolume /"),
    ]
    static let navegadores: Set<String> = [
        "com.apple.safari", "com.google.chrome", "company.thebrowser.browser", "com.brave.browser", "com.microsoft.edgemac",
        "org.mozilla.firefox",
    ]

    public static func bloqueio(_ t: Tarefa) -> Frase? {
        guard t.id == "fontes" else { return nil }
        let a = NSWorkspace.shared.runningApplications.first { navegadores.contains($0.bundleIdentifier?.lowercased() ?? "") }
        return a.map { Frase("Feche o \($0.localizedName ?? "navegador") primeiro", "Quit \($0.localizedName ?? "the browser") first") }
    }

    /// Roda as marcadas; as de administrador vão juntas, com uma senha só.
    public static func rodar(_ ids: Set<String>, aviso: @escaping (String, EstadoTarefa) -> Void) {
        let alvo = tarefas.filter { ids.contains($0.id) && bloqueio($0) == nil }
        let adm = alvo.filter(\.admin)
        if !adm.isEmpty {
            adm.forEach { aviso($0.id, .rodando) }
            let script = adm.map { t in "o=$( { \(t.comando); } 2>&1 ); echo \"@@\(t.id):$?:$(echo \"$o\" | /usr/bin/tail -n 1)\"" }.joined(
                separator: "; ")
            let s = Shell.comoAdmin(
                script, motivo: T("O Faxina vai rodar: ", "Faxina will run: ") + adm.map(\.nome.s).joined(separator: ", ") + ".")
            let linhas = s.out.components(separatedBy: CharacterSet.newlines)
            for t in adm {
                if let l = linhas.first(where: { $0.hasPrefix("@@\(t.id):") }) {
                    let p = l.dropFirst(2).split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                    aviso(t.id, p[1] == "0" ? .pronta(p.count > 2 ? p[2] : "") : .falhou(p.count > 2 ? p[2] : ""))
                } else {
                    aviso(t.id, .falhou(T("Senha cancelada", "Password cancelled")))
                }
            }
        }
        for t in alvo where !t.admin {
            aviso(t.id, .rodando)
            let s = Shell.rodar("/bin/sh", ["-c", t.comando], limite: 1800)
            let ultima = (s.out + s.err).split(separator: "\n").last.map(String.init) ?? ""
            if s.ok {
                aviso(t.id, .pronta(t.id == "disco" ? T("Nenhum erro encontrado", "No errors found") : ""))
            } else {
                aviso(
                    t.id,
                    .falhou(
                        t.id == "disco"
                            ? T(
                                "Achou erro: abra o Utilitário de Disco e rode o Primeiros Socorros. ",
                                "Found errors: open Disk Utility and run First Aid. ") + ultima : ultima))
            }
        }
    }
}
