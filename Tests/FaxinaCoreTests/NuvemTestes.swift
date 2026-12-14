import XCTest
@testable import FaxinaCore

final class NuvemTestes: Base {
    var drive: String { Nuvem.drive(home) }

    func testGuarda() {
        arquivo(drive + "/Downloads/a.zip"); arquivo(drive + "/Desktop/b.txt"); arquivo(drive + "/proj/.git/HEAD")
        arquivo(home + "/Documents/c.txt"); arquivo(Nuvem.lixeira(home) + "/velho.txt")
        arquivo(Nuvem.raiz(home) + "/com~apple~Pages/Documents/carta.pages"); arquivo(Nuvem.raiz(home) + "/com~apple~mail/Data/x")
        for p in ["/Downloads/a.zip", "/Downloads", "/Desktop/b.txt", "/proj"] { pode(drive + p, .nuvem) }
        pode(Nuvem.raiz(home) + "/com~apple~Pages/Documents/carta.pages", .nuvem)
        for p in [
            drive, drive + "/Desktop", drive + "/proj/.git", drive + "/proj/.git/HEAD", Nuvem.raiz(home) + "/com~apple~mail/Data/x",
            Nuvem.lixeira(home) + "/velho.txt", home + "/Documents/c.txt",
        ] { recusa(p, .nuvem) }
        pode(Nuvem.lixeira(home) + "/velho.txt", .lixeira); recusa(Nuvem.lixeira(home), .lixeira)
        recusa(drive + "/Downloads/a.zip", .lixeira)
        recusa(drive + "/Downloads/a.zip", .nuvem, protegidos: [drive + "/Downloads"])
        // Liberar a cópia local vale para a pasta Mesa do iCloud, mas nunca fora dele.
        XCTAssertEqual(Guarda(amb).avaliar(drive + "/Desktop", .nuvem, liberar: true), .pode(drive + "/Desktop"))
        for p in [drive, home + "/Documents", home + "/Documents/c.txt"] {
            if case .pode = Guarda(amb).avaliar(p, .nuvem, liberar: true) { XCTFail(p) }
        }
    }

    func testSugestoesNuncaVemMarcadasEUmaCopiaSempreFica() {
        arquivo(drive + "/Fotos/praia.jpg", kb: 6000, byte: 1); arquivo(drive + "/Fotos 2/praia.jpg", kb: 6000, byte: 1)
        arquivo(drive + "/pacote.zip", kb: 700, byte: 2); arquivo(drive + "/pacote/dentro.txt")
        arquivo(drive + "/filme.mov", kb: 5500, byte: 3); arquivo(drive + "/nota.txt")
        texto(drive + "/app/package.json", "{}"); arquivo(drive + "/app/node_modules/a/index.js", kb: 50)
        arquivo(drive + "/app/dist/x.js", kb: 30); arquivo(drive + "/receitas/build/bolo.txt")
        arquivo(drive + "/py/venv/pyvenv.cfg"); arquivo(drive + "/viagem/venv/ingresso.pdf")
        let gs = Nuvem.varrer(home, guarda: Guarda(amb)); func g(_ i: String) -> [Item] { gs.first { $0.id == "nuvem-" + i }?.itens ?? [] }
        XCTAssertTrue(gs.flatMap(\.itens).allSatisfy { !$0.marcado && $0.contexto == .nuvem })
        XCTAssertEqual(Set(g("projeto").map { String($0.caminho.dropFirst(drive.count)) }), ["/app/node_modules", "/app/dist", "/py/venv"])
        XCTAssertEqual(g("copias").count, 1); XCTAssertEqual(g("zips").map(\.nome.pt), ["pacote.zip"])
        XCTAssertNotNil(g("zips").first?.aviso)
        XCTAssertEqual(g("grandes").map(\.nome.pt), ["filme.mov"], "a foto que fica e a cópia não podem aparecer aqui")
        let r = Faxineiro(amb, guarda: Guarda(amb)).remover(gs.flatMap(\.itens), destino: .lixeira)
        XCTAssertTrue(r.falhas.isEmpty, "\(r.falhas)")
        XCTAssertEqual([drive + "/Fotos/praia.jpg", drive + "/Fotos 2/praia.jpg"].filter(fm.fileExists).count, 1)
        XCTAssertTrue(fm.fileExists(atPath: drive + "/nota.txt"))
        XCTAssertTrue(fm.fileExists(atPath: drive + "/viagem/venv/ingresso.pdf"))
        XCTAssertTrue(fm.fileExists(atPath: drive + "/receitas/build/bolo.txt"))
    }

    func testNaoLiberaOQueNaoSubiu() {
        // Na pasta falsa nada está no iCloud de verdade: liberar tem de recusar e não mexer em nada.
        let f = arquivo(drive + "/Downloads/unico.pdf", kb: 300); let i = Nuvem.baixados(home, guarda: Guarda(amb)).flatMap(\.itens)
        XCTAssertEqual(i.map(\.nome.pt), ["Downloads"]); XCTAssertEqual(i.first?.acao, .liberar)
        let r = Faxineiro(amb, guarda: Guarda(amb)).remover(i, destino: .definitivo)
        XCTAssertEqual(r.removidos, []); XCTAssertEqual(r.falhas.count, 1); XCTAssertTrue(fm.fileExists(atPath: f))
    }

    func testMapaLixeiraECota() {
        arquivo(drive + "/a/grande.bin", kb: 100); arquivo(drive + "/a/b/outro.bin", kb: 50); arquivo(drive + "/mini.txt", kb: 1)
        arquivo(Nuvem.lixeira(home) + "/x.bin", kb: 40)
        let n = Nuvem.mapear(drive); XCTAssertEqual(n.bytes, 151 * 1024); XCTAssertEqual(n.filhos.first?.nome, "a")
        XCTAssertEqual(n.filhos.first?.filhos.first?.caminho, drive + "/a/grande.bin"); XCTAssertEqual(n.soltos, 1024)
        XCTAssertEqual(Nuvem.naLixeira(home).map(\.bytes), [40 * 1024])
        XCTAssertTrue(Lixeira.ler(amb).itens.contains { $0.nome.pt == "x.bin" })
        XCTAssertEqual(Nuvem.lerCota("1998 bytes of quota remaining in personal account\n"), 1998); XCTAssertNil(Nuvem.lerCota("erro"))
    }
}
