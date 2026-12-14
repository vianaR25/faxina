import XCTest

@testable import FaxinaCore

final class TravaTestes: XCTestCase {
    private let pasta = NSTemporaryDirectory() + "faxina-trava-\(UUID().uuidString)"
    override func tearDown() { try? FileManager.default.removeItem(atPath: pasta) }

    func testSoUmAbertoPorVez() {
        var primeiro = TravaUnica(pasta: pasta, espera: 0)
        XCTAssertNotNil(primeiro)
        XCTAssertNil(TravaUnica(pasta: pasta, espera: 0.2), "o segundo não pode abrir")
        XCTAssertNil(TravaUnica(pasta: pasta, espera: 0), "recusar uma vez não solta a trava")
        primeiro = nil
        XCTAssertNotNil(TravaUnica(pasta: pasta, espera: 0), "depois de fechar, abre de novo")
    }
    func testEsperaOAnteriorFechar() {
        var anterior = TravaUnica(pasta: pasta, espera: 0)
        XCTAssertNotNil(anterior)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { anterior = nil }
        let abriu = expectation(description: "abriu")
        let p = pasta
        DispatchQueue.global().async { if TravaUnica(pasta: p, espera: 3) != nil { abriu.fulfill() } }
        wait(for: [abriu], timeout: 5)
    }
    func testSemPastaAbreMesmoAssim() { XCTAssertNotNil(TravaUnica(pasta: "/dev/null/nada", espera: 0)) }
}
