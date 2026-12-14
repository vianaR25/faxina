import XCTest
@testable import FaxinaCore

/// Cada teste roda numa pasta pessoal falsa, com uma Lixeira falsa. Nada do Mac de verdade é tocado.
class Base: XCTestCase {
    var raiz = "", home = "", lixeira = ""
    var procs = Processos()
    var vols: [Volume] = []
    let fm = FileManager.default

    override func setUpWithError() throws {
        raiz = Guarda.real(NSTemporaryDirectory())! + "/faxina-teste-" + UUID().uuidString
        home = raiz + "/Users/eu"; lixeira = raiz + "/lixeira"
        for p in [
            "Library/Caches", "Library/Logs", "Library/Preferences", "Library/Application Support", "Documents", "Downloads", "Desktop",
            ".Trash",
        ] { pasta("\(home)/\(p)") }
        pasta(lixeira); pasta(raiz + "/Applications"); pasta(raiz + "/Library/LaunchAgents")
        vols = [Volume(caminho: "/", nome: "Mac", formato: "apfs", total: 1, livre: 1, interno: true, ejetavel: false)]
    }
    override func tearDown() { try? fm.removeItem(atPath: raiz) }

    var amb: Ambiente {
        let l = lixeira, p = procs, v = vols
        return Ambiente(
            home: home, pastasDeApps: [raiz + "/Applications"], libraryGlobal: raiz + "/Library", processos: { p },
            mandarParaLixeira: {
                try FileManager.default.moveItem(atPath: $0.path, toPath: l + "/" + UUID().uuidString + "-" + $0.lastPathComponent)
            }, volumes: { v })
    }
    func pasta(_ p: String) { try! fm.createDirectory(atPath: p, withIntermediateDirectories: true) }
    @discardableResult func arquivo(_ p: String, kb: Int = 8, byte: UInt8 = 7) -> String {
        pasta((p as NSString).deletingLastPathComponent); try! Data(repeating: byte, count: kb * 1024).write(to: URL(fileURLWithPath: p))
        return p
    }
    @discardableResult func texto(_ p: String, _ t: String) -> String {
        pasta((p as NSString).deletingLastPathComponent); try! t.write(toFile: p, atomically: true, encoding: .utf8); return p
    }
    func envelhecer(_ p: String, dias: Double) {
        let d = Date().addingTimeInterval(-dias * 86400)
        let todos = (fm.enumerator(atPath: p)?.allObjects as? [String] ?? []).map { p + "/" + $0 } + [p]
        for x in todos { try? fm.setAttributes([.modificationDate: d], ofItemAtPath: x) }
    }
    func git(_ r: String, _ a: String...) {
        let s = Shell.rodar(
            Shell.gitExe,
            ["-C", r, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + a)
        XCTAssertTrue(s.ok, "git \(a): \(s.err)")
    }
    func pode(_ p: String, _ c: Contexto, protegidos: [String] = [], file: StaticString = #filePath, line: UInt = #line) {
        if case .recusa(let m) = Guarda(amb, protegidos: protegidos).avaliar(p, c) {
            XCTFail("recusou \(p): \(m.pt)", file: file, line: line)
        }
    }
    func recusa(_ p: String, _ c: Contexto, protegidos: [String] = [], file: StaticString = #filePath, line: UInt = #line) {
        if case .pode = Guarda(amb, protegidos: protegidos).avaliar(p, c) { XCTFail("deixou passar \(p) em \(c)", file: file, line: line) }
    }
    let todos: [Contexto] = [
        .lixo, .projeto, .correio, .restos, .app, .escolha, .lixeira, .aoLigar, .disco, .privacidade, .worktree, .nuvem,
    ]
}
