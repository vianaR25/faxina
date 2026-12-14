import SQLite3
import XCTest
@testable import FaxinaCore

final class CanaisTestes: Base {
    func faxineiro(_ p: [String] = []) -> Faxineiro { Faxineiro(amb, guarda: Guarda(amb, protegidos: p)) }

    func testVarrerNaoMexeELimparVaiParaLixeira() {
        arquivo(home + "/Library/Caches/com.x.App/dados", kb: 300); arquivo(home + "/Library/Caches/com.aberto.App/dados", kb: 100)
        arquivo(home + "/Library/Caches/CloudKit/x")
        procs.bundleIds = ["com.aberto.app"]
        let antes = fm.subpaths(atPath: home)!.sorted()
        let gs = Lixo.varrer(amb, guarda: Guarda(amb))
        XCTAssertEqual(antes, fm.subpaths(atPath: home)!.sorted())
        let caches = gs.first { $0.id == "caches" }!.itens
        XCTAssertEqual(Set(caches.map { $0.detalhe.pt }), ["com.x.App", "com.aberto.App"])
        XCTAssertFalse(caches.first { $0.detalhe.pt == "com.aberto.App" }!.marcado)
        let r = faxineiro().remover(caches.filter(\.marcado), destino: .lixeira)
        XCTAssertEqual(r.removidos.count, 1); XCTAssertEqual(r.liberados, 0); XCTAssertGreaterThanOrEqual(r.naLixeira, 300 * 1024)
        XCTAssertEqual(try! fm.contentsOfDirectory(atPath: lixeira).count, 1)
        XCTAssertTrue(fm.fileExists(atPath: home + "/Library/Caches/com.aberto.App/dados"))
    }
    func testRetidoEProtegidoFicam() {
        let a = arquivo(home + "/Downloads/a.zip"), b = arquivo(home + "/Downloads/b.zip")
        let r = faxineiro([b]).remover(
            [
                Item(nome: "a", caminho: a, bytes: 1, marcado: true, retido: "motivo", contexto: .escolha),
                Item(nome: "b", caminho: b, bytes: 1, marcado: true, contexto: .escolha),
            ], destino: .definitivo)
        XCTAssertEqual(r.removidos, []); XCTAssertEqual(r.falhas.count, 2)
        XCTAssertTrue(fm.fileExists(atPath: a) && fm.fileExists(atPath: b))
    }
    func testHardLinks() throws {
        let a = arquivo(home + "/Library/Caches/p/um", kb: 400); try fm.linkItem(atPath: a, toPath: home + "/Library/Caches/p/dois")
        XCTAssertLessThan(Medidor.medir(home + "/Library/Caches/p").bytes, 600 * 1024)
        XCTAssertGreaterThanOrEqual(Medidor.medir(home + "/Library/Caches/p").bytes, 400 * 1024)
        try fm.linkItem(atPath: a, toPath: home + "/Documents/fora")
        XCTAssertLessThan(Medidor.medir(home + "/Library/Caches/p").bytes, 100 * 1024)  // um nome ficou de fora: não libera
    }
    func testMedidorELenteBatemComDu() {
        for i in 0..<60 { arquivo(home + "/Downloads/d\(i % 7)/s\(i % 3)/f\(i)", kb: 10 + i * 3) }
        let du = Int64(Shell.rodar("/usr/bin/du", ["-sk", home + "/Downloads"]).out.split(separator: "\t")[0])! * 1024
        XCTAssertEqual(Medidor.medir(home + "/Downloads").bytes, du)
        let n = Lente().mapear(home + "/Downloads")
        XCTAssertEqual(n.bytes, du); XCTAssertEqual(n.filhos.count, 7)
        XCTAssertEqual(n.filhos[0].caminho, home + "/Downloads/" + n.filhos[0].nome)
        let f = n.filhos[0], t = n.bytes; f.soltarDoPai(); XCTAssertEqual(n.bytes, t - f.bytes)
    }
    func testCopiasUmaSempreFica() throws {
        let d = home + "/Downloads/"
        arquivo(d + "a.bin", kb: 2000, byte: 1); arquivo(d + "a (1).bin", kb: 2000, byte: 1)
        arquivo(home + "/Desktop/outro nome.bin", kb: 2000, byte: 1)
        arquivo(d + "quase.bin", kb: 2000, byte: 1); let h = FileHandle(forWritingAtPath: d + "quase.bin")!
        try h.seek(toOffset: 1_900_000); try h.write(contentsOf: Data([9])); try h.close()
        arquivo(d + "proj/node_modules/a.bin", kb: 2000, byte: 1); arquivo(d + "py/a.bin", kb: 2000, byte: 1)
        pasta(d + "py/x-1.0.dist-info")
        try fm.linkItem(atPath: d + "a.bin", toPath: d + "hardlink.bin")
        let g = Copias.identicos(Copias.pastasPadrao(home), guarda: Guarda(amb))
        XCTAssertEqual(g.count, 1); XCTAssertEqual(g[0].copias.count, 2)
        XCTAssertNotEqual(g[0].fica.nome.pt, "a (1).bin"); XCTAssertFalse(g[0].fica.marcado)
        _ = faxineiro().remover(g[0].copias, destino: .definitivo)
        XCTAssertTrue(fm.fileExists(atPath: g[0].fica.caminho) && fm.fileExists(atPath: d + "quase.bin"))
    }
    func testGrandes() {
        arquivo(home + "/Downloads/filme.mov", kb: 3000); arquivo(home + "/Downloads/p.mp3", kb: 10)
        arquivo(home + "/.oculto/x.mov", kb: 3000); arquivo(home + "/Library/y.mov", kb: 3000)
        arquivo(home + "/Pictures/F.photoslibrary/o.jpg", kb: 3000)
        let g = Grandes.varrer(home, guarda: Guarda(amb), minimo: 2_000_000)
        XCTAssertEqual(Set(g.map(\.nome.pt)), ["filme.mov", "F.photoslibrary"])
        XCTAssertNotNil(g.first { $0.nome.pt == "F.photoslibrary" }!.retido)
        XCTAssertEqual(TipoDeArquivo.de("a.DMG"), .disco); XCTAssertEqual(TipoDeArquivo.de("semextensao"), .outro)
    }

    func repo(_ n: String) -> String {
        let r = home + "/" + n; texto(r + "/a.txt", "oi"); texto(r + "/.gitignore", "node_modules\n.env\n"); git(r, "init", "-q")
        git(r, "add", "."); git(r, "commit", "-qm", "1"); return r
    }
    func testWorktrees() throws {
        try XCTSkipUnless(Shell.temGit)
        let r = repo("proj")
        for n in ["limpo", "sujo", "fora", "novo", "travado"] { git(r, "worktree", "add", "-q", "-b", n, home + "/wt-" + n) }
        texto(home + "/wt-sujo/a.txt", "mudei"); texto(home + "/wt-fora/b.txt", "novo"); git(home + "/wt-fora", "add", ".")
        git(home + "/wt-fora", "commit", "-qm", "2"); git(r, "worktree", "lock", home + "/wt-travado")
        for n in ["limpo", "sujo", "fora", "travado"] {
            envelhecer(home + "/wt-" + n, dias: 3); envelhecer(r + "/.git/worktrees/wt-" + n, dias: 3)
        }
        let (sai, fica) = Worktrees.varrer([r], processos: procs, cancelar: nil)
        XCTAssertEqual(sai.map { ($0.caminho as NSString).lastPathComponent }, ["wt-limpo"])
        XCTAssertEqual(
            Set(fica.map { ($0.caminho as NSString).lastPathComponent + ": " + $0.retido!.pt }),
            [
                "wt-sujo: Alterações sem commit", "wt-fora: Trabalho fora da branch padrão", "wt-novo: Usado nas últimas 24 horas",
                "wt-travado: Travado",
            ])
        // Mudou entre varrer e limpar: fica.
        var forcado = fica.first { $0.caminho.hasSuffix("wt-sujo") }!; forcado.retido = nil
        XCTAssertEqual(faxineiro().remover([forcado], destino: .definitivo).falhas.count, 1)
        XCTAssertEqual(faxineiro().remover(sai, destino: .lixeira).removidos.count, 1)
        XCTAssertFalse(fm.fileExists(atPath: home + "/wt-limpo"))
        XCTAssertTrue(Shell.git(r, ["show-ref", "--verify", "-q", "refs/heads/limpo"]).ok)
    }
    func testArtefatosDeProjeto() throws {
        try XCTSkipUnless(Shell.temGit)
        let velho = repo("velho"), novo = repo("novo"), semIgnorar = repo("semignorar")
        for p in [velho + "/node_modules", novo + "/node_modules", semIgnorar + "/dist", home + "/semgit/node_modules"] {
            arquivo(p + "/m.js", kb: 1500)
        }
        envelhecer(velho, dias: 30); envelhecer(semIgnorar, dias: 30)
        let g = Lixo.varrer(amb, guarda: Guarda(amb)).first { $0.id == "projetos" }!
        XCTAssertEqual(g.itens.map(\.caminho), [velho + "/node_modules"]); XCTAssertFalse(g.itens[0].marcado)
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: g.retidos.map { ($0.caminho, $0.retido!.pt) }),
            [
                novo + "/node_modules": "Projeto mexido há pouco", semIgnorar + "/dist": "O git não ignora esta pasta",
                home + "/semgit/node_modules": "Sem git: não dá para conferir se volta",
            ])
        XCTAssertEqual(faxineiro().remover(g.itens, destino: .lixeira).removidos.count, 1)
        XCTAssertTrue(fm.fileExists(atPath: velho + "/a.txt"))
    }
    func testVersoesDeIA() throws {
        let v = home + "/.local/share/claude/versions/"
        for n in ["2.0.1", "2.0.2", "2.0.3"] { arquivo(v + n, kb: 100) }
        func grupo() -> Grupo { Lixo.varrer(amb, guarda: Guarda(amb)).first { $0.id == "versoesia" }! }
        XCTAssertEqual(grupo().itens.count, 0)  // sem o link, não dá para saber qual é a atual
        pasta(home + "/.local/bin"); try fm.createSymbolicLink(atPath: home + "/.local/bin/claude", withDestinationPath: v + "2.0.3")
        procs.executaveis = [v + "2.0.2"]
        envelhecer(v + "2.0.1", dias: 9); envelhecer(v + "2.0.2", dias: 5)
        XCTAssertEqual(grupo().itens.map { ($0.caminho as NSString).lastPathComponent }, ["2.0.1"])
    }
    func testDesinstalador() {
        func app(_ n: String, _ id: String) -> AppInstalado {
            let c = raiz + "/Applications/\(n).app/Contents"; pasta(c)
            NSDictionary(dictionary: ["CFBundleIdentifier": id, "CFBundleShortVersionString": "1.0"]).write(
                toFile: c + "/Info.plist", atomically: true)
            return Apps.ler(raiz + "/Applications/\(n).app")!
        }
        let a = app("Nota", "com.acme.nota"); _ = app("Nota Pro", "com.acme.nota.pro")
        for p in [
            "Preferences/com.acme.nota.plist", "Preferences/com.acme.nota.pro.plist", "Preferences/com.acme.notavel.plist",
            "Application Support/Nota/x", "Caches/com.acme.nota/x", "Preferences/com.outro.app.plist",
        ] { arquivo(home + "/Library/" + p) }
        let f = Desinstalador.ficha(a, amb: amb, guarda: Guarda(amb), todos: Apps.instalados(amb))
        XCTAssertEqual(Set(f.itens.map(\.nome.pt)), ["Nota.app", "com.acme.nota.plist", "Nota", "com.acme.nota"])
        let restos = Restos.varrer(amb, guarda: Guarda(amb)).grupos
        XCTAssertTrue(restos.contains { $0.id == "com.outro.app" })
        XCTAssertFalse(restos.contains { $0.id.hasPrefix("com.acme.nota.") || $0.id == "com.acme.nota" })
        XCTAssertTrue(restos.flatMap(\.itens).allSatisfy { !$0.marcado })
    }
    func testIdentificador() {
        XCTAssertEqual(Apps.identificador(doArquivo: "com.x.App.plist"), "com.x.app")
        XCTAssertEqual(Apps.identificador(doArquivo: "AB12CD34EF.com.x.App"), "com.x.app")
        XCTAssertEqual(Apps.identificador(doArquivo: "group.com.x.App"), "com.x.app")
        XCTAssertEqual(Apps.identificador(doArquivo: "com.x.App.1B4E28BA-2FA1-11D2-883F-0016D3CCA427.plist"), "com.x.app")
        XCTAssertNil(Apps.identificador(doArquivo: "Google")); XCTAssertNil(Apps.identificador(doArquivo: "arquivo.txt"))
        XCTAssertEqual(Apps.fabricante("br.com.selah.app"), "br.com.selah")
    }
    func testVersoes() {
        for (a, b) in [
            ("1.10", "1.9"), ("2.0", "2.0b1"), ("4.102.0", "4.59.1"), ("1.0.1", "1.0"), ("v3.1", "3.0.9"),
            ("26.1204.51411", "26.1201.41126"),
        ] { XCTAssertTrue(Versoes.maior(a, que: b), "\(a) > \(b)"); XCTAssertFalse(Versoes.maior(b, que: a)) }
        for (a, b) in [("1.0", "1.0.0"), ("7.1.9", "7.1.9+3")] { XCTAssertEqual(Versoes.comparar(a, b), .orderedSame) }
    }
    func testAppcast() {
        let x = """
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
            <item><sparkle:version>200</sparkle:version><sparkle:shortVersionString>2.0</sparkle:shortVersionString><description><![CDATA[<ul><li>Novo &amp; bom</li></ul>]]></description><enclosure url="https://x.com/a.zip" sparkle:edSignature="abc"/><sparkle:deltas><enclosure url="https://x.com/delta"/></sparkle:deltas></item>
            <item><sparkle:channel>beta</sparkle:channel><enclosure url="https://x.com/b.zip" sparkle:version="300" sparkle:shortVersionString="3.0"/></item>
            <item><sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion><enclosure url="https://x.com/c.zip" sparkle:version="250" sparkle:shortVersionString="2.5"/></item></channel></rss>
            """
        let m = Appcast.melhor(Appcast.ler(Data(x.utf8)))!
        XCTAssertEqual(m.versao, "2.0"); XCTAssertEqual(m.build, "200"); XCTAssertEqual(m.url?.absoluteString, "https://x.com/a.zip")
        XCTAssertEqual(m.notas, "• Novo & bom")
    }
    func testAgenda() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        func d(_ s: String) -> Date {
            let f = DateFormatter(); f.calendar = c; f.timeZone = c.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"; return f.date(from: s)!
        }
        var a = Agenda(); a.diaDaSemana = 2; a.periodo = .tarde  // segunda, 13 h
        XCTAssertFalse(a.deveRodar(agora: d("2026-12-14 14:00"), ultima: nil, ligadaEm: d("2026-12-10 09:00"), calendario: c))
        a.ligada = true
        XCTAssertTrue(a.deveRodar(agora: d("2026-12-14 14:00"), ultima: nil, ligadaEm: d("2026-12-10 09:00"), calendario: c))
        XCTAssertFalse(a.deveRodar(agora: d("2026-12-14 12:00"), ultima: nil, ligadaEm: d("2026-12-10 09:00"), calendario: c))
        XCTAssertFalse(
            a.deveRodar(agora: d("2026-12-14 18:00"), ultima: d("2026-12-14 13:05"), ligadaEm: d("2026-12-01 09:00"), calendario: c))
        XCTAssertTrue(
            a.deveRodar(agora: d("2026-12-16 08:00"), ultima: d("2026-12-07 13:05"), ligadaEm: d("2026-12-01 09:00"), calendario: c))  // Mac estava desligado na segunda
        a.mensal = true; a.diaDoMes = 28; XCTAssertEqual(a.proximo(apos: d("2026-12-14 10:00"), calendario: c), d("2026-12-28 13:00"))
    }
    func testFirefoxGuardaFavoritos() throws {
        let p = home + "/Library/Application Support/Firefox/Profiles/abc.default/places.sqlite"
        pasta((p as NSString).deletingLastPathComponent)
        var db: OpaquePointer?; sqlite3_open(p, &db)
        XCTAssertEqual(
            sqlite3_exec(
                db,
                """
                CREATE TABLE moz_places(id INTEGER PRIMARY KEY, url TEXT, visit_count INT, last_visit_date INT, foreign_count INT); CREATE TABLE moz_historyvisits(id INTEGER PRIMARY KEY, place_id INT);
                CREATE TABLE moz_bookmarks(id INTEGER PRIMARY KEY, fk INT, title TEXT); CREATE TABLE moz_inputhistory(place_id INT, input TEXT);
                INSERT INTO moz_places VALUES(1,'https://favorito',5,1,1),(2,'https://so-visitei',3,1,0); INSERT INTO moz_historyvisits VALUES(1,1),(2,2); INSERT INTO moz_bookmarks VALUES(1,1,'Fav');
                """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        let i = Privacidade.varrer(amb).flatMap(\.itens).first { $0.acao == .historicoFirefox }!
        XCTAssertEqual(faxineiro().remover([i], destino: .lixeira).falhas.count, 0)
        func conta(_ q: String) -> Int32 {
            var d: OpaquePointer?, s: OpaquePointer?; sqlite3_open(p, &d); sqlite3_prepare_v2(d, q, -1, &s, nil); sqlite3_step(s)
            let n = sqlite3_column_int(s, 0); sqlite3_finalize(s); sqlite3_close(d); return n
        }
        XCTAssertEqual(conta("SELECT count(*) FROM moz_historyvisits"), 0); XCTAssertEqual(conta("SELECT count(*) FROM moz_bookmarks"), 1)
        XCTAssertEqual(conta("SELECT count(*) FROM moz_places"), 1)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: lixeira).count, 1)  // cópia de segurança
    }
    func testAoLigarOrfao() {
        func plist(_ n: String, _ exe: String) {
            NSDictionary(dictionary: ["Label": n, "ProgramArguments": [exe]]).write(
                toFile: home + "/Library/LaunchAgents/\(n).plist", atomically: true)
        }
        pasta(home + "/Library/LaunchAgents"); plist("com.vivo.x", "/bin/ls"); plist("com.sumiu.x", "/Applications/Sumiu.app/x")
        let i = AoLigar.varrer(amb, comItensDeInicio: false)
        XCTAssertEqual(i.first { $0.etiqueta == "com.vivo.x" }?.orfao, false)
        XCTAssertEqual(i.first { $0.etiqueta == "com.sumiu.x" }?.orfao, true)
        XCTAssertNil(AoLigar.itemParaRemover(i.first { $0.etiqueta == "com.vivo.x" }!))
        XCTAssertEqual(faxineiro().remover([AoLigar.itemParaRemover(i.first { $0.orfao }!)!], destino: .lixeira).removidos.count, 1)
    }
}
