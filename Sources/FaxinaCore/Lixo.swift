import AppKit
import Foundation
import SQLite3

/// Só lê e mede; quem remove é o Faxineiro.
public enum Lixo {
    // Caches que o macOS usa para iCloud, Chaves, Casa, Buscar… Limpar ganha pouco e força nova sincronização.
    static let doSistema = [
        "cloudkit", "com.apple.bird", "com.apple.akd", "com.apple.ak", "com.apple.homekit", "com.apple.homed", "com.apple.cloud",
        "com.apple.icloud", "com.apple.security", "com.apple.keychain", "com.apple.passwords", "com.apple.findmy",
        "com.apple.identityservices",
        "com.apple.ids", "com.apple.passkit", "com.apple.passd", "com.apple.nsurlsessiond", "com.apple.containermanagerd", "com.apple.ap.",
        "com.apple.addressbook", "com.apple.contactsd", "com.apple.accounts", "com.apple.tcc", "com.apple.trust", "com.apple.mobileasset",
        "com.apple.photo", "com.apple.mediaanalysis", "com.apple.spotlight", "com.apple.messages", "com.apple.imagent", "com.apple.mail",
        "familycircle", "passkit", "geoservices", "com.apple.geod", "com.apple.calendar", "com.apple.remindd", "com.apple.notes",
        "com.apple.siri", "com.apple.assistant", "com.apple.biome", "com.apple.parsecd", "com.apple.health", "com.apple.timemachine",
    ]
    static func cacheDoSistema(_ nome: String) -> Bool { let n = nome.lowercased(); return doSistema.contains { n.hasPrefix($0) } }
    /// Ferramentas que demoram para baixar de novo: aparecem, mas desmarcadas.
    static let demorados = ["ms-playwright", "cypress", "torch", "whisper", "ollama", "puppeteer", "electron", "pypoetry", "deno"]

    public struct Opcoes: Sendable { public var soRapidos = false; public init(soRapidos: Bool = false) { self.soRapidos = soRapidos } }

    /// Varre todos os grupos em paralelo. `aoTerminar` é chamado a cada grupo pronto.
    public static func varrer(
        _ amb: Ambiente, guarda: Guarda, cancelar: Cancelamento? = nil, aoTerminar: @escaping (Grupo) -> Void = { _ in }
    ) -> [Grupo] {
        let proc = amb.processos()
        let achados = Projetos.Achados.Preguicoso { Projetos.procurar(amb, cancelar: cancelar) }
        let tarefas: [() -> Grupo] = [
            { cachesDeApps(amb, proc, cancelar) }, { logs(amb, cancelar) }, { xcode(amb, proc, cancelar) }, { dev(amb, proc, cancelar) },
            { pontoCache(amb, cancelar) }, { ferramentasDeIA(amb, proc, achados, cancelar) }, { versoesDeIA(amb, proc, cancelar) },
            { incompletos(amb, cancelar) }, { projetos(amb, proc, achados, cancelar) }, { simuladores(amb) }, { backups(amb, cancelar) },
            { instaladores(amb, cancelar) }, { anexosDoMail(amb, proc, cancelar) }, { ipsw(amb, cancelar) },
        ]
        return mapaParalelo(tarefas) { t in
            var g = t()
            // O que a guarda recusaria na hora de limpar já aparece como retido, com o motivo.
            var ficam: [Item] = []
            for i in g.itens {
                if case .simulador = i.acao { ficam.append(i); continue }
                if case .recusa(let m) = guarda.avaliar(i.caminho, i.contexto) {
                    var x = i; x.retido = m; x.marcado = false; g.retidos.append(x)
                } else {
                    ficam.append(i)
                }
            }
            g.itens = ficam
            aoTerminar(g); return g
        }
    }

    static func medirFilhos(_ pastas: [String], cancelar: Cancelamento?, filtro: (Filho) -> Bool = { _ in true }) -> (
        itens: [(Filho, Medida)], negado: Bool
    ) {
        var fs: [Filho] = [], negado = false
        for p in pastas {
            let (f, e) = Leitura.filhos(p)
            if Leitura.negado(e) { negado = true }
            fs += f.filter { !$0.link && $0.nome != ".DS_Store" && $0.nome != ".localized" && filtro($0) }
        }
        let ms = mapaParalelo(fs) { Medidor.medir($0.caminho, cancelar: cancelar) }
        if zip(fs, ms).contains(where: { $1.negados > 0 && $1.bytes == 0 }) { negado = true }
        return (zip(fs, ms).filter { $0.1.bytes > 0 }, negado)
    }

    static func nomeDoApp(_ id: String) -> String? {
        guard id.contains("."), let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return u.deletingPathExtension().lastPathComponent
    }

    static func cachesDeApps(_ amb: Ambiente, _ proc: Processos, _ c: Cancelamento?) -> Grupo {
        let (itens, negado) = medirFilhos([amb.library + "/Caches"], cancelar: c) { !cacheDoSistema($0.nome) }
        return Grupo(
            id: "caches", titulo: Frase("Caches de apps", "App caches"),
            descricao: Frase("Arquivos de apoio; cada app refaz os seus", "Support files; each app rebuilds its own"),
            itens: itens.map { f, m in
                let uso = proc.donoAberto(f.nome), lento = demorados.contains { f.nome.lowercased().hasPrefix($0) }
                return Item(
                    nome: Frase(nomeDoApp(f.nome) ?? f.nome), detalhe: Frase(f.nome), caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)),
                    marcado: !uso && !lento, emUso: uso,
                    aviso: uso
                        ? Frase("App aberto agora", "App is open")
                        : lento ? Frase("Demora para baixar de novo", "Slow to download again") : nil, contexto: .lixo)
            }, acessoParcial: negado, automatico: true)
    }

    static func logs(_ amb: Ambiente, _ c: Cancelamento?) -> Grupo {
        let (itens, negado) = medirFilhos([amb.library + "/Logs"], cancelar: c)
        return Grupo(
            id: "logs", titulo: "Logs", descricao: Frase("Registros antigos de apps e do sistema", "Old app and system logs"),
            itens: itens.map { f, m in
                Item(
                    nome: Frase(f.nome), detalhe: "~/Library/Logs", caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)), marcado: true, contexto: .lixo)
            }, acessoParcial: negado)
    }

    static func xcode(_ amb: Ambiente, _ proc: Processos, _ c: Cancelamento?) -> Grupo {
        let x = amb.library + "/Developer/Xcode", aberto = proc.bundleIds.contains("com.apple.dt.xcode")
        let suportes = Leitura.filhos(x).itens.filter { $0.nome.hasSuffix("DeviceSupport") }.map(\.caminho)
        let (itens, negado) = medirFilhos([x + "/DerivedData", amb.library + "/Developer/CoreSimulator/Caches"] + suportes, cancelar: c)
        return Grupo(
            id: "xcode", titulo: "Xcode",
            descricao: Frase("DerivedData, suporte a aparelhos e caches do simulador", "DerivedData, device support and simulator caches"),
            itens: itens.map { f, m in
                let pai = (f.caminho as NSString).deletingLastPathComponent
                return Item(
                    nome: Frase(f.nome), detalhe: Frase((pai as NSString).lastPathComponent), caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)),
                    marcado: !aberto, emUso: aberto, aviso: aberto ? Frase("Xcode aberto agora", "Xcode is open") : nil, contexto: .lixo)
            }, acessoParcial: negado)
    }

    static func dev(_ amb: Ambiente, _ proc: Processos, _ c: Cancelamento?) -> Grupo {
        let alvos: [(String, String)] = [
            ("npm", "/.npm/_cacache"), ("npx", "/.npm/_npx"), ("pnpm", "/Library/pnpm/store"), ("bun", "/.bun/install/cache"),
            ("Gradle", "/.gradle/caches"), ("Cargo", "/.cargo/registry/cache"),
        ]
        let itens = mapaParalelo(alvos) { nome, rel -> Item? in
            let p = amb.home + rel, m = Medidor.medir(p, cancelar: c), uso = proc.rodandoDentro(p)
            return m.bytes > 0
                ? Item(
                    nome: Frase(nome), detalhe: Frase("~" + rel), caminho: p, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)), marcado: !uso, emUso: uso,
                    aviso: uso ? Frase("Um programa está rodando daqui", "A program is running from here") : nil, contexto: .lixo) : nil
        }.compactMap { $0 }
        return Grupo(
            id: "dev", titulo: "Dev",
            descricao: Frase(
                "Pacotes que npm, pnpm, bun, Gradle e Cargo guardam para não baixar outra vez",
                "Packages npm, pnpm, bun, Gradle and Cargo keep to avoid downloading twice"), itens: itens)
    }

    static func pontoCache(_ amb: Ambiente, _ c: Cancelamento?) -> Grupo {
        let (itens, negado) = medirFilhos([amb.home + "/.cache"], cancelar: c) { $0.nome != "huggingface" }
        let modelos = Medidor.medir(amb.home + "/.cache/huggingface", cancelar: c).bytes
        let retidos =
            modelos == 0
            ? []
            : [
                Item(
                    nome: "huggingface", detalhe: "~/.cache/huggingface", caminho: amb.home + "/.cache/huggingface", bytes: modelos,
                    marcado: false,
                    retido: Frase(
                        "Modelos de IA que você baixou: apague pelo mapa do disco se não usa mais",
                        "AI models you downloaded: remove them in Disk map if unused"), contexto: .lixo)
            ]
        return Grupo(
            id: "pontocache", titulo: "~/.cache",
            descricao: Frase(
                "Usado por programas de terminal. Confira antes: há downloads grandes aqui",
                "Used by terminal programs. Check first: there are large downloads here"),
            itens: itens.map { f, m in
                Item(
                    nome: Frase(f.nome), detalhe: Frase("~/.cache/" + f.nome), caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)), marcado: false, contexto: .lixo)
            }, retidos: retidos, acessoParcial: negado)
    }

    static func ferramentasDeIA(_ amb: Ambiente, _ proc: Processos, _ achados: Projetos.Achados.Preguicoso, _ c: Cancelamento?) -> Grupo {
        let base = amb.library + "/Application Support/"
        let apps: [(String, String, [String])] = [
            ("Claude", "com.anthropic.claudefordesktop", ["Cache", "Code Cache"]),
            ("Cursor", "com.todesktop.230313mzl4w4u92", ["CachedData"]),
            ("Code", "com.microsoft.vscode", ["CachedData", "CachedExtensionVSIXs", "Cache"]),
            ("Antigravity", "com.google.antigravity", ["CachedData", "CachedExtensionVSIXs", "Cache"]),
            ("Antigravity IDE", "com.google.antigravity-ide", ["CachedData", "CachedExtensionVSIXs", "Cache"]),
            ("Windsurf", "com.exafunction.windsurf", ["CachedData", "CachedExtensionVSIXs", "Cache"]),
        ]
        var itens: [Item] = []
        for (app, id, pastas) in apps {
            let uso =
                proc.bundleIds.contains(id) || proc.nomes.contains(app.lowercased())
                || (app == "Code" && proc.nomes.contains("visual studio code"))
            for p in pastas {
                let m = Medidor.medir(base + app + "/" + p, cancelar: c)
                if m.bytes > 0 {
                    itens.append(
                        Item(
                            nome: Frase((app == "Code" ? "VS Code" : app) + " · " + p), detalhe: Frase("Application Support/\(app)/\(p)"),
                            caminho: base + app + "/" + p, bytes: m.bytes,
                            data: Date(timeIntervalSince1970: Double(m.recente)), marcado: !uso, emUso: uso,
                            aviso: uso ? Frase("App aberto agora", "App is open") : nil, contexto: .lixo))
                }
            }
        }
        let (wt, retidos) = Worktrees.varrer(achados.valor.repositorios, processos: proc, cancelar: c)
        return Grupo(
            id: "ia", titulo: Frase("Ferramentas de IA", "AI tools"),
            descricao: Frase(
                "Caches de Claude, Cursor, VS Code e parecidos, e worktrees do git sem nada dentro. Conversas e ajustes nunca entram",
                "Claude, Cursor, VS Code caches and empty git worktrees. Chats and settings are never included"),
            itens: itens + wt, retidos: retidos)
    }

    /// Versões antigas de CLIs de IA: nunca a atual (para onde o link aponta) nem uma que esteja rodando.
    static func versoesDeIA(_ amb: Ambiente, _ proc: Processos, _ c: Cancelamento?) -> Grupo {
        var itens: [Item] = [], retidos: [Item] = []
        for (nome, pasta, links) in [("Claude Code", "claude", ["claude"]), ("Cursor Agent", "cursor-agent", ["cursor-agent", "agent"])] {
            let raiz = amb.home + "/.local/share/\(pasta)/versions"
            let vs = Leitura.filhos(raiz).itens.filter { !$0.link && $0.nome.first?.isNumber == true }
            guard !vs.isEmpty else { continue }
            let alvos = links.compactMap { Guarda.real(amb.home + "/.local/bin/" + $0) }
            // Sem saber qual é a atual, nenhuma sai.
            let maisNova = vs.max { $0.mtime < $1.mtime }?.caminho
            for v in vs {
                let m = Medidor.medir(v.caminho, cancelar: c), real = Guarda.real(v.caminho) ?? v.caminho
                let atual = alvos.contains { $0 == real || $0.hasPrefix(real + "/") }
                let rodando = proc.executaveis.contains { $0 == real || $0.hasPrefix(real + "/") }
                let motivo: Frase? =
                    atual
                    ? Frase("É a versão atual", "Current version")
                    : rodando
                        ? Frase("Está rodando agora", "Running now")
                        : alvos.isEmpty
                            ? Frase("Sem como saber qual é a atual", "Cannot tell which one is current")
                            : v.caminho == maisNova ? Frase("É a mais recente", "Most recent version") : nil
                let i = Item(
                    nome: Frase("\(nome) \(v.nome)"), detalhe: Frase("~/.local/share/\(pasta)/versions"), caminho: v.caminho,
                    bytes: m.bytes, data: Date(timeIntervalSince1970: Double(v.mtime)), marcado: true, retido: motivo, contexto: .lixo)
                if motivo == nil { itens.append(i) } else { retidos.append(i) }
            }
        }
        return Grupo(
            id: "versoesia", titulo: Frase("Versões antigas de CLIs de IA", "Old AI CLI versions"),
            descricao: Frase("Só versões antigas e paradas", "Only old versions that are not running"), itens: itens, retidos: retidos)
    }

    static func incompletos(_ amb: Ambiente, _ c: Cancelamento?) -> Grupo {
        let ext: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]
        let (itens, negado) = medirFilhos([amb.home + "/Downloads"], cancelar: c) {
            ext.contains(($0.nome as NSString).pathExtension.lowercased())
        }
        return Grupo(
            id: "incompletos", titulo: Frase("Downloads incompletos", "Incomplete downloads"),
            descricao: Frase("Arquivos que pararam pela metade em Downloads", "Files that stopped halfway in Downloads"),
            itens: itens.map { f, m in
                let recente = Date().timeIntervalSince1970 - Double(m.recente) < 3600
                return Item(
                    nome: Frase(f.nome), detalhe: "~/Downloads", caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)), marcado: !recente, emUso: recente,
                    aviso: recente ? Frase("Pode estar baixando agora", "May be downloading now") : nil, contexto: .lixo)
            }, acessoParcial: negado)
    }

    static func projetos(_ amb: Ambiente, _ proc: Processos, _ achados: Projetos.Achados.Preguicoso, _ c: Cancelamento?) -> Grupo {
        let (itens, retidos) = Projetos.avaliar(achados.valor, processos: proc, cancelar: c)
        return Grupo(
            id: "projetos", titulo: Frase("Artefatos de projeto", "Project artifacts"),
            descricao: Frase(
                "Pastas que o projeto gera de novo, como node_modules e dist. Precisam estar no .gitignore e sem uso há uma semana",
                "Folders the project generates again, like node_modules and dist. Must be in .gitignore and unused for a week"),
            itens: itens, retidos: retidos, contaNoTotal: false)
    }

    static func simuladores(_ amb: Ambiente) -> Grupo {
        var itens: [Item] = []
        let pasta = amb.library + "/Developer/CoreSimulator/Devices"
        if Leitura.ehPasta(pasta), Leitura.existe("/Applications/Xcode.app") {
            let s = Shell.rodar("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable", "-j"], limite: 25)
            if let j = try? JSONSerialization.jsonObject(with: Data(s.out.utf8)) as? [String: Any],
                let d = j["devices"] as? [String: [[String: Any]]]
            {
                for (rt, l) in d {
                    for x in l {
                        guard let id = x["udid"] as? String, x["isAvailable"] as? Bool != true else { continue }
                        let so = rt.split(separator: ".").last.map(String.init) ?? rt
                        itens.append(
                            Item(
                                nome: Frase((x["name"] as? String) ?? id), detalhe: Frase(so), caminho: pasta + "/" + id,
                                bytes: Medidor.medir(pasta + "/" + id).bytes, marcado: false,
                                aviso: Frase("Sai de vez, pelo simctl", "Removed for good, via simctl"), acao: .simulador(udid: id),
                                contexto: .lixo))
                    }
                }
            }
        }
        return Grupo(
            id: "simuladores", titulo: Frase("Simuladores indisponíveis", "Unavailable simulators"),
            descricao: Frase("Simuladores do Xcode cujo sistema não está mais instalado", "Xcode simulators whose runtime is gone"),
            itens: itens, contaNoTotal: false)
    }

    static func backups(_ amb: Ambiente, _ c: Cancelamento?) -> Grupo {
        let raiz = amb.library + "/Application Support/MobileSync/Backup"
        let (itens, negado) = medirFilhos([raiz], cancelar: c) { $0.pasta }
        func plist(_ p: String) -> [String: Any] { (NSDictionary(contentsOfFile: p) as? [String: Any]) ?? [:] }
        return Grupo(
            id: "backups", titulo: Frase("Backups de aparelhos", "Device backups"),
            descricao: Frase(
                "iPhone e iPad. Pode ser a única cópia: escolha um por um", "iPhone and iPad. It may be the only copy: pick one by one"),
            itens: itens.map { f, m in
                let info = plist(f.caminho + "/Info.plist"), man = plist(f.caminho + "/Manifest.plist"),
                    st = plist(f.caminho + "/Status.plist")
                let metade = (st["SnapshotState"] as? String).map { $0 != "finished" } ?? true
                let cripto = man["IsEncrypted"] as? Bool == true
                let d = info["Last Backup Date"] as? Date
                return Item(
                    nome: Frase((info["Device Name"] as? String) ?? f.nome),
                    detalhe: Frase([info["Product Name"] as? String, d.map(Fmt.data)].compactMap { $0 }.joined(separator: " · ")),
                    caminho: f.caminho, bytes: m.bytes, data: d, marcado: false,
                    aviso: metade ? Frase("Parou pela metade", "Incomplete") : cripto ? Frase("Criptografado", "Encrypted") : nil,
                    contexto: .lixo)
            }, contaNoTotal: false, acessoParcial: negado)
    }

    static func instaladores(_ amb: Ambiente, _ c: Cancelamento?) -> Grupo {
        let ext: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
        let (itens, negado) = medirFilhos([amb.home + "/Downloads"], cancelar: c) {
            ext.contains(($0.nome as NSString).pathExtension.lowercased())
        }
        let montadas = itens.isEmpty ? "" : Shell.rodar("/usr/bin/hdiutil", ["info"], limite: 10).out
        return Grupo(
            id: "instaladores", titulo: Frase("Instaladores", "Installers"),
            descricao: Frase("dmg, pkg, iso e xip em Downloads", "dmg, pkg, iso and xip in Downloads"),
            itens: itens.map { f, m in
                let montada = montadas.contains(f.caminho + "\n")
                let chegou = (try? URL(fileURLWithPath: f.caminho).resourceValues(forKeys: [.addedToDirectoryDateKey]))?
                    .addedToDirectoryDate
                return Item(
                    nome: Frase(f.nome), detalhe: "~/Downloads", caminho: f.caminho, bytes: m.bytes,
                    data: chegou ?? Date(timeIntervalSince1970: Double(f.mtime)), marcado: false, emUso: montada,
                    aviso: montada ? Frase("Imagem montada agora", "Mounted right now") : nil, contexto: .lixo)
            }, contaNoTotal: false, acessoParcial: negado)
    }

    /// Anexos que o Mail já baixou. Só contas de servidor (baixam de novo) e só com o Mail fechado.
    static func anexosDoMail(_ amb: Ambiente, _ proc: Processos, _ c: Cancelamento?) -> Grupo {
        var itens: [Item] = [], retidos: [Item] = [], negado = false
        let aberto = proc.bundleIds.contains("com.apple.mail")
        let mail = amb.library + "/Mail", (versoes, e) = Leitura.filhos(mail)
        if Leitura.negado(e) { negado = true }
        let contas = contasDeCorreio(amb)
        for v in versoes where v.pasta && v.nome.hasPrefix("V") {
            for conta in Leitura.filhos(v.caminho).itens where conta.pasta && UUID(uuidString: conta.nome) != nil {
                if c?.cancelado == true { break }
                let pastas = anexosEm(conta.caminho)
                guard !pastas.isEmpty else { continue }
                let bytes = mapaParalelo(pastas) { Medidor.medir($0, cancelar: c).bytes }.reduce(0, +)
                let info = contas[conta.nome.uppercased()]
                let motivo: Frase? =
                    info == nil
                    ? Frase("Sem como conferir se a conta é de servidor", "Cannot verify this is a server account")
                    : !info!.servidor
                        ? Frase("Conta POP: os anexos não voltam", "POP account: attachments would not come back")
                        : aberto ? Frase("Feche o Mail primeiro", "Quit Mail first") : nil
                var i = Item(
                    nome: Frase(info?.nome ?? conta.nome),
                    detalhe: Frase("\(pastas.count) pastas de anexos", "\(pastas.count) attachment folders"), caminho: pastas[0],
                    bytes: bytes, marcado: false,
                    aviso: Frase("O Mail baixa de novo ao abrir a mensagem", "Mail downloads them again when you open a message"),
                    retido: motivo, contexto: .correio, id: conta.caminho)
                i.juntos = Array(pastas.dropFirst())
                if motivo == nil { itens.append(i) } else { retidos.append(i) }
            }
        }
        let (soltos, n2) = medirFilhos([amb.library + "/Containers/com.apple.mail/Data/Library/Mail Downloads"], cancelar: c)
        for (f, m) in soltos {
            let i = Item(
                nome: Frase(f.nome), detalhe: "Mail Downloads", caminho: f.caminho, bytes: m.bytes, marcado: false,
                retido: aberto ? Frase("Feche o Mail primeiro", "Quit Mail first") : nil, contexto: .correio)
            if aberto { retidos.append(i) } else { itens.append(i) }
        }
        return Grupo(
            id: "mail", titulo: Frase("Anexos do Mail", "Mail attachments"),
            descricao: Frase("Anexos do Mail guardados no Mac, separados por conta", "Mail attachments kept on this Mac, by account"),
            itens: itens, retidos: retidos, contaNoTotal: false, acessoParcial: negado || n2)
    }
    private static func anexosEm(_ raiz: String) -> [String] {
        var r: [String] = [], pilha = [raiz]
        while let p = pilha.popLast() {
            for f in Leitura.filhos(p).itens where f.pasta {
                if f.nome == "Attachments" { r.append(f.caminho) } else { pilha.append(f.caminho) }
            }
        }
        return r
    }
    private static func contasDeCorreio(_ amb: Ambiente) -> [String: (nome: String, servidor: Bool)] {
        var db: OpaquePointer?, r: [String: (String, Bool)] = [:]
        defer { sqlite3_close(db) }
        let uri =
            "file:" + (amb.library + "/Accounts/Accounts4.sqlite").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
            + "?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return [:] }
        var st: OpaquePointer?; defer { sqlite3_finalize(st) }
        let sql = """
            SELECT a.ZIDENTIFIER, COALESCE(p.ZACCOUNTDESCRIPTION, a.ZACCOUNTDESCRIPTION, p.ZUSERNAME, a.ZUSERNAME), t.ZIDENTIFIER
            FROM ZACCOUNT a JOIN ZACCOUNTTYPE t ON a.ZACCOUNTTYPE = t.Z_PK LEFT JOIN ZACCOUNT p ON a.ZPARENTACCOUNT = p.Z_PK
            """
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [:] }
        while sqlite3_step(st) == SQLITE_ROW {
            func s(_ i: Int32) -> String { sqlite3_column_text(st, i).map { String(cString: $0) } ?? "" }
            let tipo = s(2).lowercased()
            r[s(0).uppercased()] = (
                s(1), tipo.contains("imap") || tipo.contains("exchange") || tipo.contains("hotmail") || tipo.contains("office365")
            )
        }
        return r
    }

    static func ipsw(_ amb: Ambiente, _ c: Cancelamento?) -> Grupo {
        let pastas = Leitura.filhos(amb.library + "/iTunes").itens.filter { $0.nome.hasSuffix("Software Updates") }.map(\.caminho)
        let (itens, negado) = medirFilhos(pastas, cancelar: c) { $0.nome.lowercased().hasSuffix(".ipsw") }
        return Grupo(
            id: "ipsw", titulo: Frase("Atualizações do iOS", "iOS updates"),
            descricao: Frase("Atualizações de iPhone e iPad que já foram baixadas", "iPhone and iPad updates already downloaded"),
            itens: itens.map { f, m in
                Item(
                    nome: Frase(f.nome), detalhe: "~/Library/iTunes", caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(f.mtime)), marcado: false, contexto: .lixo)
            }, contaNoTotal: false, acessoParcial: negado)
    }
}
