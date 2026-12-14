import Foundation
import SQLite3

public enum Privacidade {
    struct Navegador { let nome: String, id: String, dados: String, cache: String? }
    static let chromium: [Navegador] = [
        Navegador(nome: "Chrome", id: "com.google.chrome", dados: "Google/Chrome", cache: "Google/Chrome"),
        Navegador(nome: "Arc", id: "company.thebrowser.browser", dados: "Arc/User Data", cache: "Arc/User Data"),
        Navegador(nome: "Brave", id: "com.brave.browser", dados: "BraveSoftware/Brave-Browser", cache: "BraveSoftware/Brave-Browser"),
        Navegador(nome: "Edge", id: "com.microsoft.edgemac", dados: "Microsoft Edge", cache: "Microsoft Edge"),
    ]
    static let arqHistorico = ["History", "History-journal", "Visited Links", "Top Sites", "Top Sites-journal"]
    static let arqCookies = ["Cookies", "Cookies-journal", "Network/Cookies", "Network/Cookies-journal"]
    static let pastasDeCache = ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache"]

    /// Lista exata do que este modo pode tirar. Favoritos (Bookmarks) e senhas (Login Data) nunca estão nela.
    static func permitido(_ rel: String) -> Bool {
        for n in chromium {
            let b = "library/application support/" + n.dados.lowercased() + "/"
            if rel.hasPrefix(b) {
                let resto = rel.dropFirst(b.count).split(separator: "/", maxSplits: 1).map(String.init)
                return resto.count == 2 && (arqHistorico + arqCookies + pastasDeCache).contains { $0.lowercased() == resto[1] }
            }
            if let c = n.cache, rel.hasPrefix("library/caches/" + c.lowercased() + "/") { return true }
        }
        let saf = "library/containers/com.apple.safari/data/library/"
        if ["history.db", "history.db-wal", "history.db-shm", "history.db-lock"].contains(where: { rel == "library/safari/" + $0 }) {
            return true
        }
        if rel.range(of: #"^library/safari/profiles/[0-9a-f-]{36}/history\.db(-wal|-shm|-lock)?$"#, options: .regularExpression) != nil {
            return true
        }
        if rel == saf + "cookies/cookies.binarycookies" || rel == "library/cookies/cookies.binarycookies" { return true }
        if rel.hasPrefix(saf + "caches/") || rel == saf + "webkit/networkcache" { return true }
        let ff = "library/application support/firefox/profiles/"
        if rel.hasPrefix(ff) {
            return ["places.sqlite", "cookies.sqlite", "cookies.sqlite-wal", "cookies.sqlite-shm"].contains { rel.hasSuffix("/" + $0) }
                && rel.dropFirst(ff.count).split(separator: "/").count == 2
        }
        return rel.hasPrefix("library/caches/firefox/profiles/")
    }

    public static func varrer(_ amb: Ambiente) -> [Grupo] {
        let proc = amb.processos(), sup = amb.library + "/Application Support/", cac = amb.library + "/Caches/"
        var r: [Grupo] = []
        let historico = Frase("Histórico", "History"),
            cookies = Frase("Cookies (sai dos sites em que você entrou)", "Cookies (signs you out of websites)"),
            cache = Frase("Cache", "Cache")

        func monta(_ nome: Frase, _ chave: String, _ caminhos: [String], _ motivo: Frase?, acao: Acao = .padrao) -> Item? {
            let c = caminhos.filter(Leitura.existe); guard let p = c.first else { return nil }
            let b = c.reduce(Int64(0)) { $0 + Medidor.medir($1).bytes }
            return Item(
                nome: nome, detalhe: Frase(p.replacingOccurrences(of: amb.home, with: "~")), caminho: p, bytes: b, marcado: false,
                retido: motivo, acao: acao, contexto: .privacidade, id: chave, juntos: Array(c.dropFirst()))
        }
        func junta(_ nav: String, _ perfil: String, _ itens: [Item?], parcial: Bool = false) {
            let v = itens.compactMap { $0 }; guard !v.isEmpty || parcial else { return }
            r.append(
                Grupo(
                    id: nav + perfil, titulo: Frase(nav + (perfil.isEmpty ? "" : " · " + perfil)), descricao: "",
                    itens: v.filter { $0.retido == nil }, retidos: v.filter { $0.retido != nil }, contaNoTotal: false,
                    acessoParcial: parcial))
        }
        func aberto(_ id: String, _ nome: String) -> Frase? {
            proc.bundleIds.contains(id) ? Frase("Feche o \(nome) primeiro", "Quit \(nome) first") : nil
        }

        for n in chromium {
            let base = sup + n.dados, motivo = aberto(n.id, n.nome)
            let estado =
                (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: base + "/Local State")))) as? [String: Any]
            let info = ((estado?["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]]) ?? [:]
            for f in Leitura.filhos(base).itens where f.pasta && (f.nome == "Default" || f.nome.hasPrefix("Profile ")) {
                let nome = (info[f.nome]?["name"] as? String) ?? f.nome
                junta(
                    n.nome, nome,
                    [
                        monta(historico, f.caminho + "#h", arqHistorico.map { f.caminho + "/" + $0 }, motivo),
                        monta(cookies, f.caminho + "#c", arqCookies.map { f.caminho + "/" + $0 }, motivo),
                        monta(
                            cache, f.caminho + "#k",
                            (n.cache.map { c in pastasDeCache.map { cac + c + "/" + f.nome + "/" + $0 } } ?? [])
                                + pastasDeCache.map { f.caminho + "/" + $0 }, motivo),
                    ])
            }
        }
        let ms = aberto("com.apple.safari", "Safari"), dentro = amb.library + "/Containers/com.apple.Safari/Data/Library"
        let negado = Leitura.negado(Leitura.filhos(amb.library + "/Safari").erro)
        func hist(_ b: String) -> [String] { ["History.db", "History.db-wal", "History.db-shm", "History.db-lock"].map { b + "/" + $0 } }
        junta(
            "Safari", "",
            [
                monta(historico, "safari#h", hist(amb.library + "/Safari"), ms),
                monta(cookies, "safari#c", [dentro + "/Cookies/Cookies.binarycookies"], ms),
                monta(cache, "safari#k", Leitura.filhos(dentro + "/Caches").itens.map(\.caminho) + [dentro + "/WebKit/NetworkCache"], ms),
            ], parcial: negado)
        for f in Leitura.filhos(amb.library + "/Safari/Profiles").itens where UUID(uuidString: f.nome) != nil {
            junta("Safari", String(f.nome.prefix(8)), [monta(historico, f.caminho + "#h", hist(f.caminho), ms)])
        }

        let mf = aberto("org.mozilla.firefox", "Firefox")
        for f in Leitura.filhos(sup + "Firefox/Profiles").itens where f.pasta {
            let nome = f.nome.split(separator: ".").dropFirst().joined(separator: ".")
            junta(
                "Firefox", nome,
                [
                    // O mesmo arquivo guarda os favoritos: aqui só as visitas saem, e uma cópia vai para a Lixeira antes.
                    monta(historico, f.caminho + "#h", [f.caminho + "/places.sqlite"], mf, acao: .historicoFirefox),
                    monta(
                        cookies, f.caminho + "#c",
                        ["cookies.sqlite", "cookies.sqlite-wal", "cookies.sqlite-shm"].map { f.caminho + "/" + $0 }, mf),
                    monta(cache, f.caminho + "#k", Leitura.filhos(cac + "Firefox/Profiles/" + f.nome).itens.map(\.caminho), mf),
                ])
        }
        return r
    }

    static func copiaDeSeguranca(_ db: String) throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("places-\(Int(Date().timeIntervalSince1970)).sqlite")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: db), to: u); return u
    }
    struct ErroDeBanco: LocalizedError { let m: String; var errorDescription: String? { m } }
    static func limparHistoricoFirefox(_ caminho: String) throws {
        var db: OpaquePointer?; defer { sqlite3_close(db) }
        guard sqlite3_open_v2(caminho, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { throw ErroDeBanco(m: "SQLite") }
        // foreign_count > 0 = página com favorito ou palavra-chave: fica.
        let sql = """
            BEGIN IMMEDIATE;
            DELETE FROM moz_historyvisits;
            DELETE FROM moz_places WHERE foreign_count = 0 AND id NOT IN (SELECT fk FROM moz_bookmarks WHERE fk IS NOT NULL);
            UPDATE moz_places SET visit_count = 0, last_visit_date = NULL;
            DELETE FROM moz_inputhistory;
            COMMIT;
            """
        var e: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &e) != SQLITE_OK {
            let m = e.map { String(cString: $0) } ?? "SQLite"; sqlite3_free(e); sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw ErroDeBanco(m: m)
        }
        sqlite3_exec(db, "VACUUM", nil, nil, nil)
    }
}
