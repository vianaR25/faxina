import Foundation

/// iCloud Drive. Aqui o tamanho é o do arquivo na nuvem, não o que ele ocupa no Mac: um arquivo pode estar só lá.
/// Nada é baixado para medir, e nada vem marcado: o que sai daqui some de todos os aparelhos.
public enum Nuvem {
    public static func raiz(_ home: String) -> String { home + "/Library/Mobile Documents" }
    public static func drive(_ home: String) -> String { raiz(home) + "/com~apple~CloudDocs" }
    /// O macOS guarda aqui o que você apaga do iCloud. Enquanto estiver aqui, continua contando na sua conta.
    public static func lixeira(_ home: String) -> String { raiz(home) + "/.Trash" }
    public static func existe(_ home: String) -> Bool { Leitura.existe(drive(home)) }

    /// Espaço que resta na conta inteira (Fotos e backups também contam). Nil = o macOS não informou.
    public static func restante() -> Int64? { lerCota(Shell.rodar("/usr/bin/brctl", ["quota"], limite: 20).out) }
    static func lerCota(_ s: String) -> Int64? {
        guard let r = s.range(of: #"^\d+(?= bytes)"#, options: .regularExpression) else { return nil }; return Int64(s[r])
    }

    public struct Medida: Sendable, Equatable {
        public var nuvem: Int64 = 0, local: Int64 = 0, arquivos = 0, soLa = 0
        public init() {}
    }
    public static func medir(_ caminho: String, cancelar: Cancelamento? = nil) -> Medida {
        var m = Medida(), s = stat(); guard lstat(caminho, &s) == 0 else { return m }
        if s.st_mode & S_IFMT != S_IFDIR {
            m.arquivos = 1; m.nuvem = Int64(s.st_size); m.local = Int64(s.st_blocks) * 512
            m.soLa = s.st_flags & SF_SO_NA_NUVEM != 0 ? 1 : 0; return m
        }
        var pilha = [caminho]
        while let p = pilha.popLast(), cancelar?.cancelado != true {
            for f in Leitura.filhos(p).itens where !f.link {
                if f.pasta {
                    pilha.append(f.caminho)
                } else {
                    m.arquivos += 1; m.nuvem += f.logico; m.local += f.bytes; if f.soNaNuvem { m.soLa += 1 }
                }
            }
        }
        return m
    }

    /// Mapa por pasta, no mesmo formato do mapa do disco.
    public static func mapear(_ caminho: String, nome: String = "iCloud Drive", cancelar: Cancelamento? = nil) -> No {
        let raiz = No(nome: nome, pai: nil, pasta: true, raiz: caminho)
        func descer(_ no: No, _ c: String) {
            if cancelar?.cancelado == true { return }
            let (fs, erro) = Leitura.filhos(c); no.negado = erro != 0
            for f in fs where !f.link {
                let x = No(nome: f.nome, pai: no, pasta: f.pasta, bytes: f.pasta ? 0 : f.logico)
                if f.pasta { descer(x, f.caminho) } else if f.logico < 20_000 { no.soltos += f.logico; no.nSoltos += 1; continue }
                no.filhos.append(x)
            }
            no.bytes = no.soltos + no.filhos.reduce(0) { $0 + $1.bytes }; no.itens = 1 + no.nSoltos + no.filhos.reduce(0) { $0 + $1.itens }
            no.filhos.sort { $0.bytes > $1.bytes }
        }
        descer(raiz, caminho); return raiz
    }

    // MARK: sugestões

    static let bibliotecas: Set<String> = [
        "node_modules", ".next", ".nuxt", ".svelte-kit", ".turbo", ".parcel-cache", ".expo", ".dart_tool", "pods", "deriveddata",
        "__pycache__",
    ]
    static let sinaisDeProjeto: Set<String> = [
        "package.json", "cargo.toml", "pom.xml", "build.gradle", "build.gradle.kts", "pyproject.toml", "pubspec.yaml", "package.swift",
        ".git",
    ]

    public static func varrer(_ home: String, guarda: Guarda, cancelar: Cancelamento? = nil) -> [Grupo] {
        let drive = drive(home)
        var projeto: [Filho] = [], arquivos: [Filho] = [], pilha = [drive]
        while let p = pilha.popLast(), cancelar?.cancelado != true {
            let fs = Leitura.filhos(p).itens, nomes = Set(fs.map { $0.nome.lowercased() }),
                ehProjeto = !nomes.isDisjoint(with: sinaisDeProjeto)
            for f in fs where !f.link {
                let n = f.nome.lowercased()
                guard f.pasta else { arquivos.append(f); continue }
                if n == ".git" { continue }
                let venv = ["venv", ".venv", "env"].contains(n) && Leitura.existe(f.caminho + "/pyvenv.cfg")
                if venv || bibliotecas.contains(n) || (ehProjeto && ["build", "dist", "target", "coverage", ".build"].contains(n)) {
                    projeto.append(f)
                } else {
                    pilha.append(f.caminho)
                }
            }
        }
        func relativo(_ c: String) -> String {
            let p = (c as NSString).deletingLastPathComponent.dropFirst(drive.count)
            return "iCloud Drive" + p.split(separator: "/").map { " › " + $0 }.joined()
        }
        func item(_ f: Filho, _ bytes: Int64, aviso: Frase? = nil) -> Item {
            var m: Frase?; if case .recusa(let x) = guarda.avaliar(f.caminho, .nuvem) { m = x }
            return Item(
                nome: Frase(f.nome), detalhe: Frase(relativo(f.caminho)), caminho: f.caminho, bytes: bytes,
                data: Date(timeIntervalSince1970: Double(f.mtime)), marcado: false, aviso: aviso, retido: m, contexto: .nuvem)
        }
        func grupo(_ id: String, _ t: Frase, _ d: Frase, _ xs: [Item]) -> Grupo {
            Grupo(
                id: "nuvem-" + id, titulo: t, descricao: d, itens: xs.filter { $0.retido == nil }, retidos: xs.filter { $0.retido != nil },
                contaNoTotal: false)
        }

        // As cópias saem da lista dos outros grupos, e a que fica também: assim não dá para apagar todas por engano.
        let conj = Copias.identicos([drive], guarda: guarda, minimo: 100_000, cancelar: cancelar)
        var porCaminho: [String: Filho] = [:]; for f in arquivos { porCaminho[f.caminho] = f }
        var emCopias = Set<String>(), copias: [Item] = []
        for c in conj {
            emCopias.insert(c.fica.caminho)
            for x in c.copias {
                emCopias.insert(x.caminho)
                if let f = porCaminho[x.caminho] {
                    let o = relativo(c.fica.caminho)
                    copias.append(item(f, f.logico, aviso: Frase("Fica a de \(o)", "Keeps the one in \(o)")))
                }
            }
        }
        let resto = arquivos.filter { !emCopias.contains($0.caminho) }
        func compactado(_ f: Filho) -> Bool {
            let t = TipoDeArquivo.de(f.nome); return (t == .compactado || t == .disco) && !f.nome.lowercased().hasSuffix(".pbix")
        }
        let zips = resto.filter { compactado($0) && $0.logico >= 500_000 }.map { f in
            item(
                f, f.logico,
                aviso: Leitura.ehPasta((f.caminho as NSString).deletingPathExtension)
                    ? Frase("Já descompactado ao lado", "Already extracted next to it") : nil)
        }
        let grandes = resto.filter { !compactado($0) && $0.logico >= 5_000_000 }.map { item($0, $0.logico) }
        return [
            grupo(
                "projeto", Frase("Bibliotecas de projeto", "Project libraries"),
                Frase(
                    "venv, node_modules e afins: o projeto baixa de novo, não precisam estar na nuvem",
                    "venv, node_modules and the like: the project downloads them again, they need not be in the cloud"),
                projeto.map { item($0, medir($0.caminho, cancelar: cancelar).nuvem) }),
            grupo(
                "copias", Frase("Cópias idênticas", "Identical copies"),
                Frase(
                    "Iguais até o último byte, e uma sempre fica. Só compara o que está baixado no Mac",
                    "Identical to the last byte, and one always stays. Only compares what is downloaded on this Mac"), copias),
            grupo(
                "zips", Frase("Compactados e instaladores", "Archives and installers"),
                Frase("zip, rar, dmg, pkg e iso", "zip, rar, dmg, pkg and iso"), zips),
            grupo("grandes", Frase("Arquivos grandes", "Large files"), Frase("De 5 MB para cima", "5 MB and up"), grandes),
        ].filter { !$0.itens.isEmpty || !$0.retidos.isEmpty }
    }

    // MARK: liberar no Mac

    /// O que está baixado aqui, por pasta de cima. Liberar tira só a cópia do Mac.
    public static func baixados(_ home: String, guarda: Guarda, cancelar: Cancelamento? = nil) -> [Grupo] {
        let xs = Leitura.filhos(drive(home)).itens.filter { !$0.link && $0.nome != ".DS_Store" }.compactMap { f -> Item? in
            let m = medir(f.caminho, cancelar: cancelar); guard m.local > 100_000 else { return nil }
            return Item(
                nome: Frase(f.nome),
                detalhe: Frase(
                    "\(Fmt.itens(m.arquivos - m.soLa)) aqui, \(m.soLa) só na nuvem",
                    "\(Fmt.itens(m.arquivos - m.soLa)) here, \(m.soLa) cloud-only"), caminho: f.caminho, bytes: m.local, marcado: false,
                acao: .liberar, contexto: .nuvem)
        }
        return xs.isEmpty
            ? []
            : [
                Grupo(
                    id: "nuvem-local", titulo: Frase("Baixados neste Mac", "Downloaded on this Mac"),
                    descricao: Frase(
                        "Continuam no iCloud e baixam de novo quando você abrir",
                        "They stay in iCloud and download again when you open them"), itens: xs, contaNoTotal: false)
            ]
    }

    /// Arquivos que ainda não subiram: liberar perderia a única cópia.
    static func naoSubiram(_ caminho: String) -> Int {
        var n = 0, pilha = [caminho]
        func conferir(_ c: String) {
            let v = try? URL(fileURLWithPath: c).resourceValues(forKeys: [.ubiquitousItemIsUploadedKey, .isUbiquitousItemKey])
            if v?.isUbiquitousItem != true || v?.ubiquitousItemIsUploaded != true { n += 1 }
        }
        guard Leitura.ehPasta(caminho) else { conferir(caminho); return n }
        while let p = pilha.popLast() {
            for f in Leitura.filhos(p).itens where !f.link && f.nome != ".DS_Store" {
                if f.pasta { pilha.append(f.caminho) } else if !f.soNaNuvem { conferir(f.caminho) }
            }
        }
        return n
    }
    static func liberar(_ caminho: String) -> Frase? {
        let n = naoSubiram(caminho)
        if n > 0 { return Frase("\(Fmt.itens(n)) ainda não subiram para o iCloud", "\(Fmt.itens(n)) not uploaded to iCloud yet") }
        // evictUbiquitousItem é recusado pelo sistema (-2008) fora de apps do iCloud; o brctl é a via oficial do macOS.
        let s = Shell.rodar("/usr/bin/brctl", ["evict", caminho], limite: 300)
        return s.ok ? nil : Frase("O iCloud não liberou agora", "iCloud did not release it now")
    }

    // MARK: lixeira do iCloud

    /// Apagar durante a sincronização pode fazer o iCloud recriar a pasta, vazia. Confere e tira de novo.
    public static func esvaziar(_ amb: Ambiente, guarda: Guarda, itens: [Item], espera: TimeInterval = 4) -> Resultado {
        let f = Faxineiro(amb, guarda: guarda), r = f.remover(itens, destino: .definitivo)
        conferir(amb, guarda: guarda, itens: itens.filter { r.removidos.contains($0.id) }, espera: espera); return r
    }
    static func conferir(_ amb: Ambiente, guarda: Guarda, itens: [Item], espera: TimeInterval = 4) {
        let l = lixeira(amb.home) + "/", meus = itens.filter { $0.caminho.hasPrefix(l) }; if meus.isEmpty { return }
        for _ in 0..<3 {
            Thread.sleep(forTimeInterval: espera)
            let voltou = meus.filter { Leitura.existe($0.caminho) }; if voltou.isEmpty { return }
            _ = Faxineiro(amb, guarda: guarda).remover(voltou, destino: .definitivo)
        }
    }

    public static func naLixeira(_ home: String, noMac: Bool = false) -> [Item] {
        Leitura.filhos(lixeira(home)).itens.filter { $0.nome != ".DS_Store" }.map { f in
            let m = medir(f.caminho)
            return Item(
                nome: Frase(f.nome), detalhe: "iCloud", caminho: f.caminho, bytes: noMac ? m.local : m.nuvem,
                data: Date(timeIntervalSince1970: Double(f.mtime)), marcado: true, acao: .definitivo, contexto: .lixeira)
        }.sorted { $0.bytes > $1.bytes }
    }
}
