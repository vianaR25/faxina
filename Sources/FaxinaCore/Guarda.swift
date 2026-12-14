import Foundation

/// Todo caminho passa por aqui antes de sair do lugar, em qualquer seção. Não há como desligar.
/// As seções automáticas funcionam por lista do que PODE sair; o resto é recusado.
public struct Guarda: Sendable {
    public enum Veredito: Equatable, Sendable {
        case pode(String)  // caminho canônico
        case recusa(Frase)
    }
    let amb: Ambiente
    public var protegidos: [String]
    let home: String
    let propriaApp: String
    let volumes: [Volume]

    public init(_ amb: Ambiente, protegidos: [String] = []) {
        volumes = amb.volumes()
        self.amb = amb; self.home = Self.real(amb.home) ?? amb.home
        self.protegidos = protegidos.map { Self.canonico($0) ?? $0 }
        propriaApp = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.bundlePath : "/Applications/Faxina.app"
    }

    static func real(_ p: String) -> String? {
        guard let r = realpath(p, nil) else { return nil }
        defer { free(r) }; return String(cString: r)
    }
    /// Resolve links da pasta-mãe, mas não do próprio item: apagar um link tira só o link.
    public static func canonico(_ p: String) -> String? {
        guard p.hasPrefix("/"), !p.contains("\0") else { return nil }
        let c = p.split(separator: "/")
        guard let ultimo = c.last, !c.contains(".."), !c.contains(".") else { return nil }
        guard let pai = real("/" + c.dropLast().joined(separator: "/")) else { return nil }
        return pai == "/" ? "/" + ultimo : pai + "/" + ultimo
    }
    static func dentro(_ p: String, _ raiz: String) -> Bool {
        let a = p.lowercased(), b = raiz.lowercased(); return a == b || a.hasPrefix(b + "/")
    }

    // Pastas da sua conta que nunca saem, nem por dentro (minúsculas, relativas à pasta pessoal).
    static let intocaveis: [(String, Frase)] = {
        let sis = Frase("Dados do macOS", "macOS data")
        var r: [(String, Frase)] = [
            ("library/keychains", Frase("Chaves", "Keychains")), ("library/passwords", Frase("Senhas", "Passwords")),
            ("library/mail", Frase("Dados do Mail", "Mail data")),
            ("library/containers/com.apple.mail", Frase("Dados do Mail", "Mail data")),
            ("library/messages", Frase("Mensagens", "Messages")), ("library/mobile documents", "iCloud Drive"),
            ("library/cloudstorage", Frase("Arquivos na nuvem", "Cloud files")), ("library/application support/clouddocs", "iCloud Drive"),
            ("library/safari", Frase("Dados do Safari", "Safari data")),
        ]
        r += [
            "library/accounts", "library/calendars", "library/cookies", "library/identityservices", "library/biome", "library/homekit",
            "library/application support/addressbook", "library/application support/com.apple.tcc", "library/photos",
            "library/preferences/com.apple.security", "library/sharing", "library/suggestions", "library/trial",
        ].map { ($0, sis) }
        r += [
            ".ssh", ".gnupg", ".aws", ".kube", ".config", ".docker", ".claude", ".codex", ".gemini", ".cursor", ".password-store",
            ".supabase", ".azure", ".gcloud",
        ]
        .map { ($0, Frase("Chaves e ajustes de ferramentas", "Tool keys and settings")) }
        return r
    }()
    static let pastasDeCasa: Set<String> = [
        "desktop", "documents", "downloads", "library", "movies", "music", "pictures", "public", "applications", "sites", ".trash",
    ]
    static let fototecas = [".photoslibrary", ".aplibrary", ".photolibrary", ".migratedphotolibrary"]

    // Onde ficam restos de apps, dentro de ~/Library.
    public static let pastasDeRestos = [
        "Application Support", "Caches", "Preferences", "Preferences/ByHost", "Containers", "Group Containers",
        "Saved Application State", "Logs", "HTTPStorages", "WebKit", "Cookies", "LaunchAgents", "Application Scripts",
    ]
    static let pastasDePlugins = [
        "Input Methods", "Internet Plug-Ins", "QuickLook", "Spotlight", "PreferencePanes", "Screen Savers", "Services",
        "Audio/Plug-Ins/Components", "Audio/Plug-Ins/VST", "Audio/Plug-Ins/VST3", "Audio/Plug-Ins/CLAP",
    ]

    /// `liberar`: só a cópia local sai, então a pasta Mesa ou Documentos inteira do iCloud também vale.
    public func avaliar(_ caminho: String, _ ctx: Contexto, liberar: Bool = false) -> Veredito {
        guard let p = Self.canonico(caminho) else { return .recusa(Frase("Caminho inválido", "Invalid path")) }
        guard Leitura.existe(p) else { return .recusa(Frase("Não existe mais", "No longer exists")) }
        var st = stat()
        if lstat(p, &st) == 0, st.st_flags & UInt32(SF_RESTRICTED | SF_IMMUTABLE) != 0 {
            return .recusa(Frase("Protegido pelo macOS", "Protected by macOS"))
        }
        for x in protegidos where Self.dentro(p, x) || Self.dentro(x, p) { return .recusa(Frase("Protegido por você", "Protected by you")) }
        if Self.dentro(p, propriaApp) || Self.dentro(p, home + "/Library/Application Support/Faxina") {
            return .recusa(Frase("É o próprio Faxina", "This is Faxina itself"))
        }
        let comps = p.split(separator: "/").map { $0.lowercased() }
        if comps.contains(where: { c in Self.fototecas.contains { c.hasSuffix($0) } }) {
            return .recusa(Frase("Biblioteca de Fotos", "Photos library"))
        }
        if let r = recusaDeVolume(p) { return .recusa(r) }
        if liberar {
            let d = Nuvem.drive(home)
            return ctx == .nuvem && Self.dentro(p, d) && p.count > d.count
                ? .pode(p) : .recusa(Frase("Fora do iCloud Drive", "Outside iCloud Drive"))
        }
        let motivo = Self.dentro(p, home) ? avaliarCasa(p, ctx) : avaliarFora(p, comps, ctx)
        return motivo.map { .recusa($0) } ?? .pode(p)
    }

    private func recusaDeVolume(_ p: String) -> Frase? {
        let vs = volumes
        if vs.contains(where: { $0.caminho == p }) { return Frase("Raiz de um disco", "Root of a disk") }
        let v = vs.filter { !$0.raiz && Self.dentro(p, $0.caminho) }.max { $0.caminho.count < $1.caminho.count }
        if let v {
            if v.timeMachine { return Frase("Disco do Time Machine", "Time Machine disk") }
            if v.rede { return Frase("Disco de rede", "Network disk") }
            if v.somenteLeitura { return Frase("Disco só de leitura", "Read-only disk") }
        } else if p.hasPrefix("/Volumes/") {
            return Frase("Disco desconhecido", "Unknown disk")
        }
        return nil
    }

    // MARK: dentro da pasta pessoal

    private func avaliarCasa(_ p: String, _ ctx: Contexto) -> Frase? {
        let naoLista = Frase("Esta seção não tem permissão para remover isto", "This section is not allowed to remove this")
        let rel = p.dropFirst(home.count).split(separator: "/").map { $0.lowercased() }
        guard let primeiro = rel.first else { return Frase("Pasta pessoal", "Home folder") }
        let r = rel.joined(separator: "/")
        if rel.count == 1 && Self.pastasDeCasa.contains(primeiro) {
            return Frase("Pasta padrão da sua conta", "Standard folder of your account")
        }

        // Exceções exatas, para seções que existem justamente para isso.
        switch ctx {
        case .correio: return Self.anexoDoMail(rel) ? nil : Frase("Dados do Mail", "Mail data")
        case .privacidade: return Privacidade.permitido(r) ? nil : naoLista
        case .lixeira:
            if rel.count == 2 && primeiro == ".trash" { return nil }
            return rel.count == 4 && r.hasPrefix("library/mobile documents/.trash/") ? nil : naoLista
        case .nuvem: return Self.recusaDaNuvem(rel)
        default: break
        }
        for (raiz, f) in Self.intocaveis where r == raiz || r.hasPrefix(raiz + "/") { return f }
        if primeiro == ".trash" { return Frase("Já está na Lixeira", "Already in the Trash") }

        switch ctx {
        case .lixo: return Self.lixoPermitido(rel) ? nil : naoLista
        case .projeto:
            guard rel.count >= 2, primeiro != "library", Projetos.artefatos[rel.last!] != nil else { return naoLista }
            return nil
        case .worktree: return primeiro != "library" && Leitura.existe(p + "/.git") && !Leitura.ehPasta(p + "/.git") ? nil : naoLista
        case .restos: return restoPermitido(rel) ? nil : naoLista
        case .app:
            if rel.last!.hasSuffix(".app") { return primeiro == "library" ? naoLista : nil }
            if restoPermitido(rel) { return nil }
            // App Support/Fabricante/App
            if rel.count == 4, rel[0] == "library", ["application support", "caches"].contains(rel[1]), !rel[2].hasPrefix("com.apple") {
                return nil
            }
            return Self.plugin(rel) ? nil : naoLista
        case .aoLigar:
            return rel.count == 3 && rel[0] == "library" && rel[1] == "launchagents" && !rel[2].hasPrefix("com.apple.") ? nil : naoLista
        case .escolha: return escolhaPermitida(p, rel)
        case .disco: return naoLista
        case .correio, .privacidade, .lixeira, .nuvem: return naoLista
        }
    }

    /// Só o que você vê no iCloud Drive: o Drive e as pastas de documentos dos apps da Apple. Dados de outros apps, nunca.
    static func recusaDaNuvem(_ rel: [String]) -> Frase? {
        let fora = Frase("Fora do iCloud Drive", "Outside iCloud Drive")
        guard rel.count >= 4, rel[0] == "library", rel[1] == "mobile documents" else { return fora }
        if rel.contains(".git") { return Frase("Histórico do git", "Git history") }
        if rel[2] == "com~apple~clouddocs" {
            if rel[3] == ".trash" { return fora }
            return rel.count == 4 && ["desktop", "documents"].contains(rel[3])
                ? Frase("Pasta padrão da sua conta", "Standard folder of your account") : nil
        }
        let apps: Set<String> = ["com~apple~pages", "com~apple~numbers", "com~apple~keynote", "com~apple~preview", "com~apple~textedit"]
        return apps.contains(rel[2]) && rel.count >= 5 && rel[3] == "documents" ? nil : fora
    }

    static func anexoDoMail(_ rel: [String]) -> Bool {
        let r = rel.joined(separator: "/")
        if r.hasPrefix("library/containers/com.apple.mail/data/library/mail downloads/") { return true }
        return rel.count >= 6 && rel[0] == "library" && rel[1] == "mail" && rel[2].hasPrefix("v") && rel.last == "attachments"
    }

    static let cachesDeIA: Set<String> = [
        "cache", "code cache", "cacheddata", "cachedextensionvsixs", "gpucache", "dawngraphitecache", "dawnwebgpucache",
    ]
    static let appsDeIA: Set<String> = [
        "claude", "cursor", "code", "antigravity", "antigravity ide", "windsurf", "codex", "com.openai.chat",
    ]

    static func lixoPermitido(_ rel: [String]) -> Bool {
        let r = rel.joined(separator: "/"), n = rel.count
        func filhoDe(_ raiz: String) -> Bool { r.hasPrefix(raiz + "/") && n == raiz.split(separator: "/").count + 1 }
        if filhoDe("library/caches") { return !Lixo.cacheDoSistema(rel[2]) }
        if filhoDe("library/logs") || filhoDe(".cache") { return rel.last != "huggingface" }
        if ["library/developer/xcode/deriveddata", "library/developer/coresimulator/caches"].contains(where: filhoDe) { return true }
        if n == 5, r.hasPrefix("library/developer/xcode/"), rel[3].hasSuffix("devicesupport") { return true }
        if [".npm/_cacache", ".npm/_npx", "library/pnpm/store", ".bun/install/cache", ".gradle/caches", ".cargo/registry/cache"].contains(r)
        {
            return true
        }
        if n == 4, rel[0] == "library", rel[1] == "application support", appsDeIA.contains(rel[2]), cachesDeIA.contains(rel[3]) {
            return true
        }
        if n == 2, rel[0] == "downloads" { return true }
        if filhoDe("library/application support/mobilesync/backup") { return true }
        if n == 4, rel[0] == "library", rel[1] == "itunes", rel[2].hasSuffix("software updates") { return rel[3].hasSuffix(".ipsw") }
        if filhoDe(".local/share/claude/versions") || filhoDe(".local/share/cursor-agent/versions") { return true }
        return false
    }

    private func restoPermitido(_ rel: [String]) -> Bool {
        guard rel.first == "library", let ultimo = rel.last else { return false }
        let pasta = rel.dropFirst().dropLast().joined(separator: "/")
        guard Self.pastasDeRestos.contains(where: { $0.lowercased() == pasta }) else { return false }
        // "Preferences/ByHost" e afins são pastas da lista, não restos.
        if Self.pastasDeRestos.contains(where: { $0.lowercased() == pasta + "/" + ultimo }) { return false }
        return !ultimo.contains("com.apple.") && ultimo != "com.apple"
    }
    static func plugin(_ rel: [String]) -> Bool {
        guard rel.first == "library", rel.count >= 3 else { return false }
        let pasta = rel.dropFirst().dropLast().joined(separator: "/")
        return pastasDePlugins.contains { $0.lowercased() == pasta }
    }

    private func escolhaPermitida(_ p: String, _ rel: [String]) -> Frase? {
        if rel.dropLast().contains(".git") || rel.last == ".git" { return Frase("Histórico do git", "Git history") }
        if rel[0] == "library" {
            if rel.count < 3 { return Frase("Pasta do macOS", "macOS folder") }
            if rel[1...].contains(where: { $0.hasPrefix("com.apple.") || $0.hasPrefix("group.com.apple.") }) || Lixo.cacheDoSistema(rel[2])
            {
                return Frase("Dados do macOS", "macOS data")
            }
        }
        if rel.count == 1 && rel[0].hasPrefix(".") && !Leitura.ehPasta(p) { return Frase("Ajuste da sua conta", "Account setting") }
        if rel.count == 1 && rel[0] == ".local" { return Frase("Ferramentas instaladas", "Installed tools") }
        return nil
    }

    // MARK: fora da pasta pessoal

    private func avaliarFora(_ p: String, _ comps: [String], _ ctx: Contexto) -> Frase? {
        let sistema = Frase("Pasta do sistema", "System folder")
        if p.hasPrefix("/Users/") { return Frase("Pasta de outro usuário", "Another user's folder") }
        if p.hasPrefix("/Volumes/"),
            let v = volumes.filter({ !$0.raiz && Self.dentro(p, $0.caminho) }).max(by: { $0.caminho.count < $1.caminho.count })
        {
            let rel = p.dropFirst(v.caminho.count).split(separator: "/").map { $0.lowercased() }
            guard let nome = rel.last else { return Frase("Raiz de um disco", "Root of a disk") }
            if ctx == .disco {
                if v.interno { return Frase("Só em discos externos", "External disks only") }
                if nome == ".ds_store" { return nil }
                if nome.hasPrefix("._") && v.semMetadados { return nil }
                return rel.count == 3 && rel[0] == ".trashes" && rel[1] == "\(getuid())"
                    ? nil : Frase("Esta seção não tem permissão para remover isto", "This section is not allowed to remove this")
            }
            guard ctx == .escolha else {
                return Frase("Esta seção não tem permissão para remover isto", "This section is not allowed to remove this")
            }
            if rel[0].hasPrefix(".") || rel.contains(".git") { return sistema }
            if Leitura.existe(v.caminho + "/System/Library/CoreServices")
                && ["system", "library", "usr", "bin", "sbin", "private", "applications", "users"].contains(rel[0])
            {
                return sistema
            }
            return nil
        }
        for pasta in amb.pastasDeApps where ctx == .app && Self.dentro(p, pasta) && p.count > pasta.count {
            // Só o app inteiro: nunca um app que mora dentro de outro.
            return comps.last!.hasSuffix(".app") && !comps.dropLast().contains { $0.hasSuffix(".app") } ? nil : sistema
        }
        // /Library: só itens de terceiros, e só pelo Desinstalador ou pelo Ao ligar.
        if Self.dentro(p, amb.libraryGlobal), p.count > amb.libraryGlobal.count {
            let rel = p.dropFirst(amb.libraryGlobal.count).split(separator: "/").map { $0.lowercased() }
            if rel.contains(where: { $0.contains("com.apple.") || $0 == "apple" }) { return sistema }
            let pasta = rel.dropLast().joined(separator: "/")
            if ctx == .aoLigar && ["launchagents", "launchdaemons"].contains(pasta) { return nil }
            let daApp =
                ["application support", "caches", "preferences", "logs", "launchagents", "launchdaemons", "privilegedhelpertools"]
                + Self.pastasDePlugins.map { $0.lowercased() }
            if ctx == .app && daApp.contains(pasta) { return nil }
        }
        return sistema
    }
}
