import XCTest
@testable import FaxinaCore

/// Só roda com FAXINA_DISCO=/Volumes/NOME, apontando para uma imagem de disco descartável (scripts/testar-disco.sh).
final class DiscoDeVerdadeTestes: Base {
    func testLimparExFAT() throws {
        guard let v = ProcessInfo.processInfo.environment["FAXINA_DISCO"] else { throw XCTSkip("sem FAXINA_DISCO") }
        let disco = try XCTUnwrap(Volume.montados().first { $0.caminho == v }, "o disco não apareceu na lista")
        XCTAssertEqual(disco.formato, "exfat"); XCTAssertFalse(disco.interno); XCTAssertFalse(disco.soOlhar)
        XCTAssertTrue(disco.semMetadados)
        let foto = arquivo(v + "/fotos/praia.jpg"), meu = texto(v + "/fotos/._meu-arquivo.txt", "não é AppleDouble")
        var cab = Data([0, 5, 0x16, 7]); cab.append(Data(count: 4092)); try cab.write(to: URL(fileURLWithPath: v + "/fotos/._praia.jpg"))
        arquivo(v + "/fotos/.DS_Store"); let velho = arquivo(v + "/.Trashes/\(getuid())/velho.mov", kb: 512)
        vols = [vols[0], disco]
        let grupos = Discos.lixo(disco), itens = grupos.flatMap(\.itens),
            nomes = Set(itens.map { ($0.caminho as NSString).lastPathComponent })
        XCTAssertEqual(
            nomes.intersection(["._praia.jpg", ".DS_Store", "velho.mov", "praia.jpg", "._meu-arquivo.txt"]),
            ["._praia.jpg", ".DS_Store", "velho.mov"])
        let r = Faxineiro(amb, guarda: Guarda(amb)).remover(itens, destino: .lixeira)
        XCTAssertTrue(r.falhas.isEmpty, "\(r.falhas.map { $0.1.pt })"); XCTAssertEqual(r.naLixeira, 0)
        XCTAssertGreaterThan(r.liberados, 500_000)
        XCTAssertTrue(fm.fileExists(atPath: foto)); XCTAssertTrue(fm.fileExists(atPath: meu)); XCTAssertFalse(fm.fileExists(atPath: velho))
        XCTAssertFalse(fm.fileExists(atPath: v + "/fotos/._praia.jpg"))
        XCTAssertTrue(
            Discos.lixo(disco).flatMap(\.itens).filter { $0.caminho.hasSuffix("velho.mov") || $0.caminho.hasSuffix("._praia.jpg") }.isEmpty)
        XCTAssertNil(Discos.ejetar(disco)?.pt); XCTAssertNil(Volume.montados().first { $0.caminho == v })
    }
}
