import AppKit
import Foundation

public struct AppInstalado: Identifiable, Hashable, Sendable {
    public var id: String { caminho }
    public var caminho: String, nome: String, bundleId: String, versao: String, build: String
    public var daAppStore: Bool, doRoot: Bool
    public var bytes: Int64 = 0
    /// Selado pelo macOS (Safari e cia.): não dá para desinstalar.
    public var doSistema: Bool { var s = stat(); return lstat(caminho, &s) == 0 && s.st_flags & UInt32(SF_RESTRICTED) != 0 }
    public var fabricante: String { Apps.fabricante(bundleId) }
}

public enum Apps {
    static func ler(_ caminho: String) -> AppInstalado? {
        guard let i = NSDictionary(contentsOfFile: caminho + "/Contents/Info.plist") as? [String: Any] ?? iosNoMac(caminho) else {
            return nil
        }
        let id = i["CFBundleIdentifier"] as? String ?? ""
        return AppInstalado(
            caminho: caminho, nome: (caminho as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: ""), bundleId: id,
            versao: (i["CFBundleShortVersionString"] as? String) ?? (i["CFBundleVersion"] as? String) ?? "?",
            build: (i["CFBundleVersion"] as? String) ?? "",
            daAppStore: Leitura.existe(caminho + "/Contents/_MASReceipt/receipt") || Leitura.existe(caminho + "/Wrapper"),
            doRoot: Leitura.donoRoot(caminho))
    }
    /// Apps de iPhone/iPad no Mac guardam o app de verdade em Wrapper/.
    private static func iosNoMac(_ c: String) -> [String: Any]? {
        guard let dentro = Leitura.filhos(c + "/Wrapper").itens.first(where: { $0.nome.hasSuffix(".app") }) else { return nil }
        return NSDictionary(contentsOfFile: dentro.caminho + "/Info.plist") as? [String: Any]
    }

    public static func instalados(_ amb: Ambiente) -> [AppInstalado] {
        var caminhos: [String] = []
        for p in amb.pastasDeApps {
            for f in Leitura.filhos(p).itens where !f.link {
                if f.nome.hasSuffix(".app") {
                    caminhos.append(f.caminho)
                } else if f.pasta && !f.nome.hasPrefix(".") {
                    caminhos += Leitura.filhos(f.caminho).itens.filter { $0.nome.hasSuffix(".app") && !$0.link }.map(\.caminho)
                }
            }
        }
        return mapaParalelo(caminhos) { ler($0) }.compactMap { $0 }.filter { !$0.bundleId.isEmpty }
            .sorted { $0.nome.localizedCaseInsensitiveCompare($1.nome) == .orderedAscending }
    }

    /// Identificadores de tudo o que está instalado, inclusive apps do sistema e ajudantes dentro dos apps.
    static func identificadores(_ amb: Ambiente) -> Set<String> {
        var r = Set<String>()
        for a in instalados(amb) {
            r.insert(a.bundleId.lowercased())
            for sub in [
                "Contents/PlugIns", "Contents/XPCServices", "Contents/Library/LoginItems", "Contents/Library/SystemExtensions",
                "Contents/Frameworks", "Contents/Helpers", "Contents/MacOS",
            ] {
                for f in Leitura.filhos(a.caminho + "/" + sub).itens
                where f.pasta && ["app", "appex", "xpc", "systemextension"].contains((f.nome as NSString).pathExtension) {
                    if let i = NSDictionary(contentsOfFile: f.caminho + "/Contents/Info.plist"), let id = i["CFBundleIdentifier"] as? String
                    {
                        r.insert(id.lowercased())
                    }
                }
            }
        }
        for p in ["/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices"] {
            for f in Leitura.filhos(p).itens where f.nome.hasSuffix(".app") {
                if let a = ler(f.caminho) { r.insert(a.bundleId.lowercased()) }
            }
        }
        return r
    }

    /// "com.x.App.plist", "ABCDE12345.com.x.App", "group.com.x" → "com.x.app"
    static func identificador(doArquivo nome: String) -> String? {
        var n = nome.lowercased()
        for s in [".plist", ".savedstate", ".binarycookies", ".lockfile"] where n.hasSuffix(s) { n = String(n.dropLast(s.count)) }
        var c = n.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if let u = c.last, UUID(uuidString: u) != nil { c.removeLast() }  // ByHost
        if let p = c.first, p.count == 10, p.allSatisfy({ $0.isLetter || $0.isNumber }), p.contains(where: \.isNumber) { c.removeFirst() }  // time do desenvolvedor
        if c.first == "group" || c.first == "systemgroup" { c.removeFirst() }
        guard c.count >= 3, c.allSatisfy({ !$0.isEmpty }), let tld = c.first, (2...6).contains(tld.count), tld.allSatisfy(\.isLetter) else {
            return nil
        }
        return c.joined(separator: ".")
    }
    /// "com.docker.x" → "com.docker"; "br.com.empresa.x" → "br.com.empresa".
    static func fabricante(_ id: String) -> String {
        let c = id.lowercased().split(separator: ".").map(String.init)
        let n = c.count > 2 && c[0].count == 2 && ["com", "org", "net", "gov", "co", "edu"].contains(c[1]) ? 3 : 2
        return c.prefix(n).joined(separator: ".")
    }
    static func pertence(_ id: String, a app: String) -> Bool { id == app || id.hasPrefix(app + ".") }
}

public enum Desinstalador {
    public struct Ficha: Sendable {
        public var app: AppInstalado
        public var itens: [Item]
        public var aberto: Bool
        /// App de segurança: só o desinstalador do fabricante remove direito.
        public var fabricante: URL?
    }

    static let seguranca: [(String, String)] = [
        ("com.avast", "https://support.avast.com/pt-br/article/Uninstall-Antivirus-Mac"),
        ("com.avg", "https://support.avg.com/SupportArticleView?urlName=Uninstall-AVG-AntiVirus-Mac"),
        ("com.norton", "https://support.norton.com/sp/pt/br/home/current/solutions/v20080710141238EN"),
        ("com.symantec", "https://support.norton.com/sp/pt/br/home/current/solutions/v20080710141238EN"),
        ("com.mcafee", "https://www.mcafee.com/support/"), ("com.kaspersky", "https://support.kaspersky.com/common/uninstall"),
        ("com.bitdefender", "https://www.bitdefender.com/consumer/support/"),
        ("com.eset", "https://support.eset.com/"), ("com.sophos", "https://support.sophos.com/"),
        ("com.malwarebytes", "https://support.malwarebytes.com/"), ("com.crowdstrike", "https://www.crowdstrike.com/"),
        ("com.sentinelone", "https://www.sentinelone.com/"),
        ("com.microsoft.wdav", "https://learn.microsoft.com/defender-endpoint/mac-resources"),
        ("com.paloaltonetworks", "https://docs.paloaltonetworks.com/globalprotect"),
        ("com.trendmicro", "https://helpcenter.trendmicro.com/"), ("at.obdev.littlesnitch", "https://help.obdev.at/littlesnitch/"),
        ("com.jamf", "https://www.jamf.com/support/"), ("br.com.gas", "https://www.topazevolution.com/warsaw/"),
        ("com.diebold", "https://www.topazevolution.com/warsaw/"),
    ]

    public static func ficha(_ app: AppInstalado, amb: Ambiente, guarda: Guarda, todos: [AppInstalado], cancelar: Cancelamento? = nil)
        -> Ficha
    {
        let id = app.bundleId.lowercased()
        let aberto =
            NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.path == app.caminho }
            || amb.processos().rodandoDentro(app.caminho)
        let outros = todos.filter { $0.caminho != app.caminho }.map { $0.bundleId.lowercased() }
        let nomes = Set([app.nome.lowercased()])
        var achados: [(caminho: String, pasta: String, marcado: Bool, aviso: Frase?)] = []

        func meu(_ nome: String) -> Bool {
            guard let x = Apps.identificador(doArquivo: nome) ?? (nome.lowercased().hasPrefix(id) ? nome.lowercased() : nil) else {
                return false
            }
            guard Apps.pertence(x, a: id) else { return false }
            // Se outro app instalado tem um identificador mais longo que também bate, o arquivo é dele.
            return !outros.contains { $0.count > id.count && Apps.pertence(x, a: $0) }
        }
        let porNome: Set<String> = ["Application Support", "Caches", "Logs"]
        for (raiz, global) in [(amb.library, false), (amb.libraryGlobal, true)] {
            let pastas =
                global
                ? ["Application Support", "Caches", "Preferences", "Logs", "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools"]
                : Guarda.pastasDeRestos
            for p in pastas {
                for f in Leitura.filhos(raiz + "/" + p).itens {
                    let casa = !id.isEmpty && meu(f.nome) || porNome.contains(p) && f.pasta && nomes.contains(f.nome.lowercased())
                    guard casa else { continue }
                    let grupo = p == "Group Containers" && outros.contains { $0.hasPrefix(app.fabricante + ".") }
                    achados.append(
                        (
                            f.caminho, (global ? "/Library/" : "~/Library/") + p, !grupo && !global,
                            grupo
                                ? Frase(
                                    "Compartilhado com outros apps do mesmo fabricante", "Shared with other apps from the same developer")
                                : global ? Frase("Pede senha de administrador", "Asks for the admin password") : nil
                        ))
                }
            }
        }
        // "Google Chrome" guarda em Google/Chrome.
        let partes = app.nome.split(separator: " ", maxSplits: 1).map(String.init)
        if partes.count == 2 {
            for p in ["Application Support", "Caches"] {
                let c = amb.library + "/" + p + "/" + partes[0] + "/" + partes[1]
                if Leitura.ehPasta(c) { achados.append((c, "~/Library/" + p + "/" + partes[0], true, nil)) }
            }
        }
        // Plug-ins e métodos de entrada: só quando a identificação bate, e nunca marcados.
        for (raiz, r) in [(amb.library, "~/Library/"), (amb.libraryGlobal, "/Library/")] {
            for p in Guarda.pastasDePlugins {
                for f in Leitura.filhos(raiz + "/" + p).itens where f.pasta {
                    if let x = (NSDictionary(contentsOfFile: f.caminho + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String)?
                        .lowercased(), !id.isEmpty, Apps.pertence(x, a: id)
                    {
                        achados.append((f.caminho, r + p, false, Frase("Plug-in deste app", "Plug-in from this app")))
                    }
                }
            }
        }
        var itens = [
            Item(
                nome: Frase(app.nome + ".app"), detalhe: Frase(T("Versão ", "Version ") + app.versao), caminho: app.caminho,
                bytes: Medidor.medir(app.caminho, cancelar: cancelar).bytes, marcado: true,
                aviso: app.doRoot ? Frase("O Finder pede a senha", "Finder asks for the password") : nil,
                acao: app.doRoot ? .finder : .padrao, contexto: .app)
        ]
        itens += mapaParalelo(achados) { a in
            let m = Medidor.medir(a.caminho, cancelar: cancelar)
            return Item(
                nome: Frase((a.caminho as NSString).lastPathComponent), detalhe: Frase(a.pasta), caminho: a.caminho, bytes: m.bytes,
                marcado: a.marcado, aviso: a.aviso,
                acao: Leitura.donoRoot(a.caminho) || a.caminho.hasPrefix(amb.libraryGlobal + "/") ? .finder : .padrao, contexto: .app)
        }.sorted { $0.bytes > $1.bytes }
        itens = itens.map { i in
            if case .recusa(let m) = guarda.avaliar(i.caminho, i.contexto) { var x = i; x.retido = m; x.marcado = false; return x }
            return i
        }
        let fab = seguranca.first { id.hasPrefix($0.0) }.flatMap { URL(string: $0.1) }
        return Ficha(app: app, itens: itens, aberto: aberto, fabricante: fab)
    }

    /// Tira o ícone do Dock, com uma cópia dos ajustes do Dock guardada antes.
    public static func tirarDoDock(_ caminho: String, amb: Ambiente) -> Bool {
        let dom = "com.apple.dock" as CFString
        guard let apps = CFPreferencesCopyAppValue("persistent-apps" as CFString, dom) as? [[String: Any]] else { return false }
        func rota(_ t: [String: Any]) -> String? {
            let d = (t["tile-data"] as? [String: Any])?["file-data"] as? [String: Any]
            return (d?["_CFURLString"] as? String).flatMap { URL(string: $0)?.path ?? $0 }
        }
        let ficam = apps.filter { rota($0).map { ($0 as NSString).standardizingPath != caminho } ?? true }
        guard ficam.count < apps.count else { return false }
        let pasta = amb.suporte + "/Dock"
        try? FileManager.default.createDirectory(atPath: pasta, withIntermediateDirectories: true)
        guard Shell.rodar("/usr/bin/defaults", ["export", "com.apple.dock", pasta + "/dock-\(Int(Date().timeIntervalSince1970)).plist"]).ok
        else { return false }
        CFPreferencesSetAppValue("persistent-apps" as CFString, ficam as CFArray, dom)
        guard CFPreferencesAppSynchronize(dom) else { return false }
        return Shell.rodar("/usr/bin/killall", ["Dock"]).ok
    }
}

public enum Restos {
    /// Arquivos na Library com o identificador de um app que não está mais no Mac. A ligação é pelo nome, então nada vem marcado.
    public static func varrer(_ amb: Ambiente, guarda: Guarda, cancelar: Cancelamento? = nil) -> (grupos: [Grupo], parcial: Bool) {
        let ids = Apps.identificadores(amb), proc = amb.processos()
        var parcial = false, porId: [String: [(Filho, String)]] = [:]
        // Da Apple, mas sem "com.apple": Atalhos, impressão, Swift.
        let daApple = ["is.workflow", "org.cups", "org.swift", "com.facebook.family"]
        for p in Guarda.pastasDeRestos {
            let (fs, e) = Leitura.filhos(amb.library + "/" + p)
            if Leitura.negado(e) { parcial = true }
            for f in fs where !f.link {
                guard let id = Apps.identificador(doArquivo: f.nome), !id.hasPrefix("com.apple."), !id.contains(".com.apple."),
                    !daApple.contains(where: { Apps.pertence(id, a: $0) })
                else { continue }
                if ids.contains(where: { Apps.pertence(id, a: $0) || Apps.pertence($0, a: id) }) { continue }
                if p == "LaunchAgents", let x = NSDictionary(contentsOfFile: f.caminho),
                    let exe = AoLigar.programa(x as? [String: Any] ?? [:]), Leitura.existe(exe)
                {
                    continue
                }
                porId[id, default: []].append((f, p))
            }
        }
        // Junta com.x.app.helper em com.x.app quando os dois existem.
        for id in porId.keys.sorted(by: { $0.count > $1.count }) {
            if let pai = porId.keys.filter({ $0 != id && Apps.pertence(id, a: $0) }).max(by: { $0.count < $1.count }) {
                porId[pai]! += porId.removeValue(forKey: id)!
            }
        }
        let vivos = porId.filter { id, _ in
            if cancelar?.cancelado == true || proc.donoAberto(id) { return false }
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), !u.path.contains("/.Trash/"), Leitura.existe(u.path)
            {
                return false
            }
            return true
        }
        let fabricantes = Set(ids.map(Apps.fabricante))
        let gs = mapaParalelo(Array(vivos)) { id, fs -> Grupo in
            let fab = Apps.fabricante(id)
            let mesmo =
                fabricantes.contains(fab)
                ? Frase("Há outro app deste fabricante no Mac: confira", "Another app from this developer is installed: check") : nil
            let itens = fs.map { f, p -> Item in
                var motivo: Frase?
                if case .recusa(let m) = guarda.avaliar(f.caminho, .restos) { motivo = m }
                let m = Medidor.medir(f.caminho, cancelar: cancelar)
                return Item(
                    nome: Frase(f.nome), detalhe: Frase("~/Library/" + p), caminho: f.caminho, bytes: m.bytes,
                    data: Date(timeIntervalSince1970: Double(m.recente)), marcado: false, aviso: mesmo, retido: motivo, contexto: .restos)
            }
            return Grupo(
                id: id, titulo: Frase(nomeBonito(id)), descricao: Frase(id), itens: itens.filter { $0.retido == nil },
                retidos: itens.filter { $0.retido != nil })
        }
        return (gs.filter { !$0.itens.isEmpty }.sorted { $0.bytes > $1.bytes }, parcial)
    }
    static func nomeBonito(_ id: String) -> String {
        let genericos: Set<String> = [
            "app", "mac", "macos", "desktop", "client", "helper", "osx", "main", "shared", "agent", "cli", "installer", "family", "chat",
            "xpcservice", "ce", "my", "host",
        ]
        func bonito(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
        let c = id.split(separator: ".").map(String.init), raiz = Apps.fabricante(id).split(separator: ".").map(String.init),
            fab = raiz.last ?? id
        let n = c.dropFirst(raiz.count).last { !genericos.contains($0) } ?? fab
        return n == fab || n.contains(fab) ? bonito(n) : bonito(fab) + " " + bonito(n)
    }
}
