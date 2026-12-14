import XCTest
@testable import FaxinaCore

final class GuardaTestes: Base {
    func testNuncaSaiEmNenhumCanal() {
        arquivo(home + "/Library/Keychains/login.keychain-db"); arquivo(home + "/Library/Messages/chat.db")
        arquivo(home + "/.ssh/id_ed25519")
        arquivo(home + "/Library/Mobile Documents/com~apple~CloudDocs/x.pdf"); arquivo(home + "/Library/Mail/V10/MailData/Envelope Index")
        arquivo(home + "/Pictures/Fototeca.photoslibrary/database/Photos.sqlite"); arquivo(home + "/.claude/projects/conversa.jsonl")
        arquivo(raiz + "/Users/outra/Downloads/a.zip")
        arquivo(home + "/Library/Application Support/Faxina/Desligados/x.plist")
        arquivo(home + "/Library/Mobile Documents/iCloud~com~banco~App/Documents/x")
        arquivo(home + "/Library/Mobile Documents/com~apple~CloudDocs/Desktop/a.txt")
        for c in todos where c != .nuvem { recusa(home + "/Library/Mobile Documents/com~apple~CloudDocs/x.pdf", c) }
        let nunca = [
            home + "/Library/Mobile Documents", home + "/Library/Mobile Documents/com~apple~CloudDocs",
            home + "/Library/Mobile Documents/com~apple~CloudDocs/Desktop", home + "/Library/Mobile Documents/iCloud~com~banco~App",
            home + "/Library/Mobile Documents/iCloud~com~banco~App/Documents/x", home, home + "/Documents", home + "/documents",
            home + "/Desktop", home + "/Library", home + "/Library/Caches", home + "/Library/Application Support",
            home + "/Library/Keychains", home + "/Library/Keychains/login.keychain-db",
            home + "/Library/Messages/chat.db", home + "/.ssh", home + "/.ssh/id_ed25519",
            home + "/Library/Mail/V10/MailData/Envelope Index",
            home + "/Pictures/Fototeca.photoslibrary", home + "/Pictures/Fototeca.photoslibrary/database/Photos.sqlite",
            home + "/.claude/projects/conversa.jsonl", home + "/Library/Application Support/Faxina/Desligados/x.plist",
            raiz + "/Users/outra/Downloads/a.zip", "/", "/System", "/System/Library/CoreServices/Finder.app", "/usr/bin/git", "/etc/hosts",
            "/Library", "/Users", "/Applications", "/private/var/db", "relativo/x", home + "/Downloads/../Documents",
        ]
        for p in nunca { for c in todos { recusa(p, c) } }
    }
    func testLixoSoPelaLista() {
        for p in [
            "/Library/Caches/com.x.App", "/Library/Logs/App", "/.npm/_cacache", "/.cache/ferramenta", "/Downloads/a.crdownload",
            "/Library/Application Support/Claude/Cache", "/Library/Developer/Xcode/DerivedData/App-abc",
        ] { arquivo(home + p + "/x"); pode(home + p, .lixo) }
        for p in [
            "/Library/Caches/CloudKit", "/Library/Caches/com.apple.bird", "/Library/Caches/com.x.App/dentro",
            "/Library/Application Support/Claude/Conversas", "/Library/Application Support/Outro", "/.cache/huggingface", "/Documents/nota",
            "/Projeto",
        ] { arquivo(home + p + "/x"); recusa(home + p, .lixo) }
    }
    func testLinkNaoBurlaAGuarda() throws {
        arquivo(home + "/Documents/importante.txt")
        try fm.createSymbolicLink(atPath: home + "/Downloads/atalho", withDestinationPath: home + "/Documents")
        // Pelo link, o caminho de verdade é Documentos: o canal automático recusa.
        recusa(home + "/Downloads/atalho/importante.txt", .lixo)
        // O próprio link pode sair: só o link some.
        let i = Item(nome: "l", caminho: home + "/Downloads/atalho", bytes: 0, marcado: true, contexto: .escolha)
        XCTAssertEqual(Faxineiro(amb, guarda: Guarda(amb)).remover([i], destino: .definitivo).removidos.count, 1)
        XCTAssertTrue(fm.fileExists(atPath: home + "/Documents/importante.txt"))
    }
    func testProtegidoPorVoce() {
        arquivo(home + "/Downloads/pasta/filme.mov")
        pode(home + "/Downloads/pasta/filme.mov", .escolha)
        for p in ["/Downloads/pasta/filme.mov", "/Downloads/pasta"] {
            recusa(home + "/Downloads/pasta/filme.mov", .escolha, protegidos: [home + p])
        }
        recusa(home + "/Downloads/pasta", .escolha, protegidos: [home + "/Downloads/pasta/filme.mov"])  // a pasta levaria o protegido junto
    }
    func testEscolhaEmDocumentos() {
        arquivo(home + "/Documents/velho.zip"); pode(home + "/Documents/velho.zip", .escolha)
        arquivo(home + "/Projeto/.git/objects/a"); recusa(home + "/Projeto/.git", .escolha)
        recusa(home + "/Projeto/.git/objects", .escolha); pode(home + "/Projeto", .escolha)
    }
    func testApps() {
        arquivo(raiz + "/Applications/X.app/Contents/MacOS/X"); arquivo(raiz + "/Applications/X.app/Contents/Dentro.app/a")
        pode(raiz + "/Applications/X.app", .app); recusa(raiz + "/Applications/X.app", .escolha)
        recusa(raiz + "/Applications/X.app/Contents/Dentro.app", .app); recusa(raiz + "/Applications", .app)
        arquivo(raiz + "/Library/LaunchAgents/com.x.plist"); pode(raiz + "/Library/LaunchAgents/com.x.plist", .aoLigar)
        arquivo(raiz + "/Library/LaunchAgents/com.apple.x.plist"); recusa(raiz + "/Library/LaunchAgents/com.apple.x.plist", .aoLigar)
        arquivo(home + "/Library/Containers/com.apple.Notes/x"); recusa(home + "/Library/Containers/com.apple.Notes", .restos)
    }
    func testDiscos() {
        let v = raiz + "/Volumes/PEN"; arquivo(v + "/.DS_Store"); arquivo(v + "/._foto.jpg"); arquivo(v + "/foto.jpg")
        arquivo(v + "/.Trashes/\(getuid())/velho")
        func vol(_ f: (inout Volume) -> Void) {
            var x = Volume(caminho: v, nome: "PEN", formato: "exfat", total: 1, livre: 1); f(&x); vols = [vols[0], x]
        }
        // A guarda só reconhece discos em /Volumes; aqui confere que raiz, rede, leitura e Time Machine são sempre recusados.
        vol { $0.rede = true }; for c in todos { recusa(v + "/foto.jpg", c); recusa(v, c) }
        vol { $0.somenteLeitura = true }; for c in todos { recusa(v + "/._foto.jpg", c) }
        vol { $0.timeMachine = true }; for c in todos { recusa(v + "/.DS_Store", c) }
    }
    func testPrivacidadeNuncaFavoritosNemSenhas() {
        let c = "library/application support/google/chrome/default/"
        for x in ["history", "cookies", "network/cookies", "cache"] { XCTAssertTrue(Privacidade.permitido(c + x), x) }
        for x in ["bookmarks", "login data", "login data for account", "web data", "preferences", "extensions"] {
            XCTAssertFalse(Privacidade.permitido(c + x), x)
        }
        XCTAssertTrue(Privacidade.permitido("library/safari/history.db"))
        XCTAssertFalse(Privacidade.permitido("library/safari/bookmarks.plist"))
        XCTAssertFalse(Privacidade.permitido("library/application support/firefox/profiles/a/logins.json"))
    }
}
