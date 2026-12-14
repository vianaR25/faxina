import AppKit
import CryptoKit
import Foundation

public struct Atualizacao: Identifiable, Sendable {
    public enum Fonte: String, Sendable { case sparkle = "Sparkle", appStore = "App Store", homebrew = "Homebrew", releases = "Releases" }
    public var id: String { app.caminho }
    public var app: AppInstalado
    public var fonte: Fonte
    public var nova: String
    public var notas: String?  // texto
    public var paginaDeNotas: URL?
    public var pagina: URL?  // App Store ou site
    public var pacote: URL?
    var sha256: String?, sha512: String?, assinatura: String?, chave: String?
    public var instalaSozinho: Bool {
        pacote.map { ["dmg", "zip", "tgz", "gz", "xz", "bz2", "tar"].contains($0.pathExtension.lowercased()) } ?? false
    }
}

public enum Versoes {
    /// Compara número a número; "1.10" > "1.9", "2.0b1" < "2.0".
    public static func maior(_ a: String, que b: String) -> Bool { comparar(a, b) == .orderedDescending }
    static func pedacos(_ v: String) -> [String] {
        var r: [String] = [], atual = "", num: Bool?
        for c in v.lowercased().drop(while: { $0 == "v" }) {
            if c == "+" { break }
            guard c.isLetter || c.isNumber else { if !atual.isEmpty { r.append(atual); atual = "" }; num = nil; continue }
            if let n = num, n != c.isNumber { r.append(atual); atual = "" }
            num = c.isNumber; atual.append(c)
        }
        if !atual.isEmpty { r.append(atual) }
        return r
    }
    static func comparar(_ a: String, _ b: String) -> ComparisonResult {
        let x = pedacos(a), y = pedacos(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : nil, q = i < y.count ? y[i] : nil
            let m = p.flatMap { Int($0) }, n = q.flatMap { Int($0) }
            if let m, let n { if m != n { return m < n ? .orderedAscending : .orderedDescending }; continue }
            // letra = pré-lançamento: vale menos que nada ou que um número
            if p == nil { return n != nil ? (n! == 0 ? .orderedSame : .orderedAscending) : .orderedDescending }
            if q == nil { return m != nil ? (m! == 0 ? .orderedSame : .orderedDescending) : .orderedAscending }
            if (m == nil) != (n == nil) { return m == nil ? .orderedAscending : .orderedDescending }
            if p! != q! { return p! < q! ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

public enum Atualizador {
    static let sessao: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20; c.httpAdditionalHeaders = ["User-Agent": "Faxina/1.0"]; c.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: c)
    }()
    static func baixar(_ u: URL) async -> Data? {
        guard ["https", "http"].contains(u.scheme ?? ""), let (d, r) = try? await sessao.data(from: u),
            (r as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return d
    }

    /// Pergunta direto a cada fonte. A lista de apps não passa por nenhum servidor intermediário.
    public static func procurar(_ amb: Ambiente, progresso: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async -> (
        lista: [Atualizacao], verificados: Int, semFonte: [AppInstalado], homebrew: OrigemHomebrew
    ) {
        let apps = Apps.instalados(amb).filter { !$0.doSistema }
        let (casks, origem) = await Homebrew.indice(amb)
        var r: [Atualizacao] = [], sem: [AppInstalado] = [], feitos = 0
        await withTaskGroup(of: (AppInstalado, Bool, Atualizacao?).self) { g in
            var fila = apps.makeIterator()
            func proximo() {
                if let a = fila.next() {
                    g.addTask {
                        let (tem, u) = await verificar(a, casks); return (a, tem, u)
                    }
                }
            }
            for _ in 0..<8 { proximo() }
            while let (a, tem, u) = await g.next() {
                if let u { r.append(u) }; if !tem { sem.append(a) }
                feitos += 1; progresso(feitos, apps.count); proximo()
            }
        }
        return (
            r.sorted { $0.app.nome.localizedCaseInsensitiveCompare($1.app.nome) == .orderedAscending }, apps.count - sem.count, sem, origem
        )
    }

    static func verificar(_ a: AppInstalado, _ casks: [String: Homebrew.Cask]) async -> (Bool, Atualizacao?) {
        if a.daAppStore { return (true, await appStore(a)) }
        let info = NSDictionary(contentsOfFile: a.caminho + "/Contents/Info.plist") as? [String: Any] ?? [:]
        if let s = info["SUFeedURL"] as? String, let u = URL(string: s), let d = await baixar(u) {
            let itens = Appcast.ler(d)
            if let m = Appcast.melhor(itens) {
                let nova = m.build.isEmpty ? Versoes.maior(m.versao, que: a.versao) : Versoes.maior(m.build, que: a.build)
                guard nova, m.versao != a.versao || !m.build.isEmpty else { return (true, nil) }
                return (
                    true,
                    Atualizacao(
                        app: a, fonte: .sparkle, nova: m.versao, notas: m.notas, paginaDeNotas: m.paginaDeNotas, pagina: m.pagina,
                        pacote: m.url, assinatura: m.assinatura, chave: info["SUPublicEDKey"] as? String)
                )
            }
        }
        if let y = try? String(contentsOfFile: a.caminho + "/Contents/Resources/app-update.yml", encoding: .utf8),
            let x = await releases(a, y)
        {
            return x
        }
        if let c = casks[(a.caminho as NSString).lastPathComponent.lowercased()] {
            let v = c.versao.split(separator: ",").first.map(String.init) ?? c.versao
            guard v != "latest" else { return (false, nil) }
            guard Versoes.maior(v, que: a.versao),
                Versoes.maior(v, que: a.build) || a.build.count < 3 || a.build == a.versao || !a.build.contains(".")
            else { return (true, nil) }
            return (
                true,
                Atualizacao(
                    app: a, fonte: .homebrew, nova: v, pagina: URL(string: c.site), pacote: URL(string: c.url),
                    sha256: c.sha256 == "no_check" ? nil : c.sha256)
            )
        }
        return (false, nil)
    }

    static func appStore(_ a: AppInstalado) async -> Atualizacao? {
        let pais = (Locale.current.region?.identifier ?? "BR").lowercased()
        var c = URLComponents(string: "https://itunes.apple.com/lookup")!
        c.queryItems = [URLQueryItem(name: "bundleId", value: a.bundleId), URLQueryItem(name: "country", value: pais)]
        guard let d = await baixar(c.url!), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
            let rs = j["results"] as? [[String: Any]]
        else { return nil }
        // App universal devolve a versão do iPhone; só vale a ficha de Mac.
        guard let x = rs.first(where: { $0["kind"] as? String == "mac-software" }), let v = x["version"] as? String,
            Versoes.maior(v, que: a.versao)
        else { return nil }
        let pag = (x["trackViewUrl"] as? String).flatMap { URL(string: $0.replacingOccurrences(of: "https://", with: "macappstore://")) }
        return Atualizacao(app: a, fonte: .appStore, nova: v, notas: x["releaseNotes"] as? String, pagina: pag)
    }

    /// Apps Electron dizem onde publicam (app-update.yml): GitHub ou o site do fabricante.
    static func releases(_ a: AppInstalado, _ yml: String) async -> (Bool, Atualizacao?)? {
        func campo(_ k: String, _ t: String) -> String? {
            t.split(separator: "\n").first { $0.hasPrefix(k + ":") }.map {
                $0.dropFirst(k.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: " '\"\r"))
            }
        }
        var base: String, notas: URL?
        switch campo("provider", yml) {
        case "github":
            guard let o = campo("owner", yml), let r = campo("repo", yml) else { return nil }
            base = "https://github.com/\(o)/\(r)/releases/latest/download/"
            notas = URL(string: "https://github.com/\(o)/\(r)/releases/latest")
        case "generic": guard let u = campo("url", yml) else { return nil }; base = u.hasSuffix("/") ? u : u + "/"
        default: return nil
        }
        let canal = campo("channel", yml) ?? "latest"
        guard let u = URL(string: base + canal + "-mac.yml"), let d = await baixar(u) else { return nil }
        let t = String(decoding: d, as: UTF8.self)
        guard let v = campo("version", t) else { return nil }
        guard Versoes.maior(v, que: a.versao) else { return (true, nil) }
        // arquivos: "- url: X" seguido de "sha512: Y"; prefere o desta arquitetura, em zip.
        var arqs: [(String, String)] = [], url: String?
        for l in t.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if l.hasPrefix("- url:") {
                url = l.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: " '\""))
            } else if l.hasPrefix("sha512:"), let u = url {
                arqs.append((u, l.dropFirst(7).trimmingCharacters(in: CharacterSet(charactersIn: " '\"")))); url = nil
            }
        }
        #if arch(arm64)
            let ordem = { (n: String) in (n.contains("arm64") || n.contains("universal") ? 2 : 0) + (n.hasSuffix(".zip") ? 1 : 0) }
        #else
            let ordem = { (n: String) in (n.contains("arm64") ? 0 : 2) + (n.hasSuffix(".zip") ? 1 : 0) }
        #endif
        let m = arqs.max { ordem($0.0) < ordem($1.0) }
        let pac = m.flatMap {
            URL(
                string: $0.0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.union(CharacterSet(charactersIn: ":?=&%")))
                    ?? $0.0, relativeTo: URL(string: base))?.absoluteURL
        }
        return (true, Atualizacao(app: a, fonte: .releases, nova: v, paginaDeNotas: notas, pagina: notas, pacote: pac, sha512: m?.1))
    }

    // MARK: instalar

    public struct Falha: LocalizedError {
        public let frase: Frase; init(_ p: String, _ e: String) { frase = Frase(p, e) }; public var errorDescription: String? { frase.s }
    }

    /// Baixa, confere (hash, assinatura, Gatekeeper e mesmo desenvolvedor), troca com o app fechado e manda a versão antiga para a Lixeira.
    public static func instalar(_ u: Atualizacao, amb: Ambiente, passo: @escaping @Sendable (Frase) -> Void) async throws {
        guard let pacote = u.pacote, u.instalaSozinho else {
            throw Falha("Este app só atualiza pelo site do fabricante", "This app only updates from the developer's site")
        }
        guard pacote.scheme == "https" else { throw Falha("O fabricante publica sem HTTPS: recusado", "Published without HTTPS: refused") }
        guard !u.app.doRoot, access((u.app.caminho as NSString).deletingLastPathComponent, W_OK) == 0 else {
            throw Falha(
                "O app pertence ao administrador: atualize por dentro dele", "The app belongs to the administrator: update from inside it")
        }
        let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("faxina-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? fm.removeItem(at: tmp) }
        passo(Frase("Baixando", "Downloading"))
        let (baixado, resp) = try await sessao.download(from: pacote)
        defer { try? fm.removeItem(at: baixado) }
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Falha("O download falhou", "Download failed") }
        let arq = tmp.appendingPathComponent(pacote.lastPathComponent.isEmpty ? "pacote" : pacote.lastPathComponent)
        try fm.moveItem(at: baixado, to: arq)

        passo(Frase("Conferindo", "Verifying"))
        if u.sha256 != nil || u.sha512 != nil || u.assinatura != nil {
            let d = try Data(contentsOf: arq, options: .mappedIfSafe)
            if let s = u.sha256, SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() != s.lowercased() {
                throw Falha("O arquivo baixado não confere", "The downloaded file does not match")
            }
            if let s = u.sha512, Data(SHA512.hash(data: d)).base64EncodedString() != s {
                throw Falha("O arquivo baixado não confere", "The downloaded file does not match")
            }
            if let s = u.assinatura.flatMap({ Data(base64Encoded: $0) }), let k = u.chave.flatMap({ Data(base64Encoded: $0) }),
                let pk = try? Curve25519.Signing.PublicKey(rawRepresentation: k), !pk.isValidSignature(s, for: d)
            {
                throw Falha("A assinatura do Sparkle não confere", "The Sparkle signature does not match")
            }
        }
        let aberto = tmp.appendingPathComponent("conteudo"); try fm.createDirectory(at: aberto, withIntermediateDirectories: true)
        var montado = false
        defer { if montado { _ = Shell.rodar("/usr/bin/hdiutil", ["detach", aberto.path, "-force"], limite: 60) } }
        switch arq.pathExtension.lowercased() {
        case "dmg":
            guard
                Shell.rodar(
                    "/usr/bin/hdiutil", ["attach", arq.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", aberto.path],
                    entrada: "Y\n", limite: 300
                ).ok
            else { throw Falha("Não deu para abrir a imagem de disco", "Could not open the disk image") }
            montado = true
        case "zip":
            guard Shell.rodar("/usr/bin/ditto", ["-x", "-k", arq.path, aberto.path], limite: 600).ok else {
                throw Falha("Não deu para abrir o ZIP", "Could not open the ZIP")
            }
        default:
            guard Shell.rodar("/usr/bin/tar", ["-xf", arq.path, "-C", aberto.path], limite: 600).ok else {
                throw Falha("Não deu para abrir o pacote", "Could not open the archive")
            }
        }
        var cands = Leitura.filhos(aberto.path).itens
        cands += cands.filter { $0.pasta && !$0.nome.hasSuffix(".app") && !$0.link }.flatMap { Leitura.filhos($0.caminho).itens }
        guard
            let novo = cands.filter({ $0.nome.hasSuffix(".app") && $0.pasta }).compactMap({ Apps.ler($0.caminho) }).first(where: {
                $0.bundleId == u.app.bundleId
            })
        else { throw Falha("O pacote não traz este app", "The package does not contain this app") }
        guard !Versoes.maior(u.app.versao, que: novo.versao) else {
            throw Falha("O pacote é mais antigo que o app", "The package is older than the app")
        }
        guard Shell.rodar("/usr/bin/codesign", ["--verify", "--deep", "--strict", novo.caminho], limite: 300).ok,
            Shell.rodar("/usr/sbin/spctl", ["-a", "-t", "exec", novo.caminho], limite: 120).ok
        else { throw Falha("O macOS não confia neste pacote", "macOS does not trust this package") }
        guard let ta = time(u.app.caminho), ta == time(novo.caminho) else {
            throw Falha("O desenvolvedor do pacote é outro", "The package comes from a different developer")
        }

        passo(Frase("Fechando o app", "Quitting the app"))
        for a in NSWorkspace.shared.runningApplications where a.bundleURL?.path == u.app.caminho { a.terminate() }
        for _ in 0..<40 where NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == u.app.caminho }) {
            try await Task.sleep(for: .milliseconds(500))
        }
        guard !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == u.app.caminho }) else {
            throw Falha("O app está aberto: feche e tente de novo", "The app is open: quit it and try again")
        }

        passo(Frase("Trocando", "Replacing"))
        // Copia ao lado primeiro: se a cópia falhar, o app antigo nem sai do lugar.
        let ao = u.app.caminho + ".faxina-novo"
        try? fm.removeItem(atPath: ao)
        guard Shell.rodar("/usr/bin/ditto", [novo.caminho, ao], limite: 900).ok else {
            try? fm.removeItem(atPath: ao); throw Falha("Faltou espaço ou permissão para copiar", "Not enough space or permission to copy")
        }
        do { try amb.mandarParaLixeira(URL(fileURLWithPath: u.app.caminho)) } catch { try? fm.removeItem(atPath: ao); throw error }
        try fm.moveItem(atPath: ao, toPath: u.app.caminho)
        passo(Frase("Atualizado", "Updated"))
    }
    static func time(_ app: String) -> String? {
        let s = Shell.rodar("/usr/bin/codesign", ["-dv", app], limite: 60)
        return s.err.split(separator: "\n").first { $0.hasPrefix("TeamIdentifier=") }.map { String($0.dropFirst(15)) }.flatMap {
            $0 == "not set" ? nil : $0
        }
    }
}

final class Appcast: NSObject, XMLParserDelegate {
    struct Edicao {
        var versao = "", build = "", url: URL?, assinatura: String?, notas: String?, paginaDeNotas: URL?, pagina: URL?, minimo = "",
            canal = "", so = ""
    }
    private var itens: [Edicao] = [], atual: Edicao?, texto = "", emDelta = false
    static func ler(_ d: Data) -> [Edicao] { let a = Appcast(), p = XMLParser(data: d); p.delegate = a; p.parse(); return a.itens }
    static func melhor(_ i: [Edicao]) -> Edicao? {
        let v = ProcessInfo.processInfo.operatingSystemVersion, so = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        return i.filter {
            $0.url != nil && $0.canal.isEmpty && ($0.so.isEmpty || $0.so == "macos")
                && ($0.minimo.isEmpty || !Versoes.maior($0.minimo, que: so)) && !($0.versao + $0.build).isEmpty
        }
        .max { a, b in Versoes.comparar(a.build.isEmpty ? a.versao : a.build, b.build.isEmpty ? b.versao : b.build) == .orderedAscending }
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName q: String?, attributes a: [String: String])
    {
        texto = ""
        if e == "item" { atual = Edicao() }
        if e == "sparkle:deltas" { emDelta = true }
        if e == "enclosure", !emDelta, atual != nil {
            atual!.url = a["url"].flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }
            atual!.assinatura = a["sparkle:edSignature"]; atual!.so = a["sparkle:os"] ?? ""
            if let v = a["sparkle:shortVersionString"] { atual!.versao = v }
            if let v = a["sparkle:version"] { atual!.build = v }
        }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { texto += s }
    func parser(_ p: XMLParser, foundCDATA d: Data) { texto += String(decoding: d, as: UTF8.self) }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName q: String?) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        switch e {
        case "sparkle:deltas": emDelta = false
        case "sparkle:version": atual?.build = t
        case "sparkle:shortVersionString": atual?.versao = t
        case "sparkle:minimumSystemVersion": atual?.minimo = t
        case "sparkle:channel": atual?.canal = t
        case "sparkle:releaseNotesLink": atual?.paginaDeNotas = URL(string: t)
        case "link": atual?.pagina = URL(string: t)
        case "description": atual?.notas = Self.semHTML(t)
        case "item":
            if var x = atual { if x.versao.isEmpty { x.versao = x.build }; itens.append(x) }; atual = nil
        default: break
        }
    }
    static func semHTML(_ h: String) -> String {
        var t = h.replacingOccurrences(of: #"(?is)<(style|script).*?</\1>"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)<li[^>]*>"#, with: "\n• ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)<(br|/p|/h\d|/div|/ul)[^>]*>"#, with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.replacingOccurrences(of: #"\n\s*\n+"#, with: "\n", options: .regularExpression).trimmingCharacters(
            in: .whitespacesAndNewlines)
    }
}

public enum OrigemHomebrew: Equatable, Sendable { case rede, copiaLocal(Date), nenhuma }

enum Homebrew {
    struct Cask: Codable, Sendable { var token: String, versao: String, url: String, sha256: String, site: String }
    /// Índice por nome do app. A lista pública inteira é baixada (guardada por 24 h): o Homebrew não fica sabendo quais apps você tem.
    static func indice(_ amb: Ambiente) async -> ([String: Cask], OrigemHomebrew) {
        let arq = URL(fileURLWithPath: amb.suporte + "/homebrew.json")
        func guardado() -> [String: Cask]? {
            (try? Data(contentsOf: arq)).flatMap { try? JSONDecoder().decode([String: Cask].self, from: $0) }
        }
        if let m = Leitura.mtime(arq.path), Date().timeIntervalSince(m) < 86400, let g = guardado() { return (g, .rede) }
        guard let d = await Atualizador.baixar(URL(string: "https://formulae.brew.sh/api/cask.json")!),
            let j = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]]
        else {
            if let (l, d) = doBrewLocal(amb) { return (l, .copiaLocal(d)) }
            if let g = guardado(), let m = Leitura.mtime(arq.path) { return (g, .copiaLocal(m)) }
            return ([:], .nenhuma)
        }
        var r: [String: Cask] = [:]
        for c in j where c["disabled"] as? Bool != true && c["deprecated"] as? Bool != true {
            guard let t = c["token"] as? String, !t.contains("@"), let v = c["version"] as? String, let u = c["url"] as? String else {
                continue
            }
            var url = u, sha = c["sha256"] as? String ?? "no_check"
            // O endereço principal é o do Apple Silicon mais novo; em Intel, usa a variação se houver.
            #if arch(x86_64)
                if let vs = c["variations"] as? [String: [String: Any]], let x = vs["sequoia"] ?? vs["sonoma"], let y = x["url"] as? String
                {
                    url = y; sha = x["sha256"] as? String ?? sha
                }
            #endif
            for a in c["artifacts"] as? [[String: Any]] ?? [] {
                for n in a["app"] as? [Any] ?? [] {
                    if let n = n as? String {
                        r[(n as NSString).lastPathComponent.lowercased()] = Cask(
                            token: t, versao: v, url: url, sha256: sha, site: c["homepage"] as? String ?? "")
                    }
                }
            }
        }
        try? FileManager.default.createDirectory(atPath: amb.suporte, withIntermediateDirectories: true)
        try? JSONEncoder().encode(r).write(to: arq)
        return (r, .rede)
    }

    /// Sem acesso ao site, vale a lista que o próprio `brew` deixou neste Mac (formato interno dele: se mudar, só não ajuda).
    static func doBrewLocal(_ amb: Ambiente) -> ([String: Cask], Date)? {
        let pasta = amb.library + "/Caches/Homebrew/api/internal"
        guard
            let f = Leitura.filhos(pasta).itens.filter({ $0.nome.hasPrefix("packages.") && $0.nome.hasSuffix(".jws.json") }).max(by: {
                $0.mtime < $1.mtime
            }),
            let d = try? Data(contentsOf: URL(fileURLWithPath: f.caminho)),
            let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
            let p = (j["payload"] as? String).flatMap({ try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }),
            let casks = p["casks"] as? [String: [String: Any]]
        else { return nil }
        var r: [String: Cask] = [:]
        for (t, c) in casks where !t.contains("@") && c["deprecate_args"] == nil && c["disable_args"] == nil {
            guard let v = c["version"] as? String, let u = (c["url_args"] as? [Any])?.first as? String else { continue }
            let sha = c["sha256"] as? String ?? ":no_check"
            for a in c["raw_artifacts"] as? [[Any]] ?? [] where a.first as? String == ":app" {
                for n in a.dropFirst().compactMap({ $0 as? [Any] }).flatMap({ $0 }) {
                    if let n = n as? String {
                        r[(n as NSString).lastPathComponent.lowercased()] = Cask(
                            token: t, versao: v, url: u, sha256: sha.hasPrefix(":") ? "no_check" : sha, site: c["homepage"] as? String ?? ""
                        )
                    }
                }
            }
        }
        return r.isEmpty ? nil : (r, Date(timeIntervalSince1970: Double(f.mtime)))
    }
}
