import Foundation

public enum Projetos {
    /// O que um build ou install refaz (minúsculas).
    static let artefatos: [String: String] = [
        "node_modules": "Node", "dist": "Build", "build": "Build", ".build": "Swift", "target": "Rust/Java", ".next": "Next.js",
        ".nuxt": "Nuxt",
        ".output": "Nuxt", ".svelte-kit": "SvelteKit", ".turbo": "Turborepo", ".parcel-cache": "Parcel", ".expo": "Expo", ".astro": "Astro",
        ".dart_tool": "Flutter", "pods": "CocoaPods", "deriveddata": "Xcode", ".angular": "Angular", "coverage": "Testes",
    ]
    static let diasParado = 7.0

    public struct Achados: Sendable {
        public var repositorios: [String] = []
        /// (pasta do artefato, repositório dono se houver)
        public var artefatos: [(caminho: String, repo: String?)] = []

        /// Dois grupos usam a mesma busca; ela roda uma vez só.
        final class Preguicoso: @unchecked Sendable {
            private let trava = NSLock(); private var v: Achados?; private let f: () -> Achados
            init(_ f: @escaping () -> Achados) { self.f = f }
            var valor: Achados { trava.lock(); defer { trava.unlock() }; if v == nil { v = f() }; return v! }
        }
    }

    static func procurar(_ amb: Ambiente, cancelar: Cancelamento?) -> Achados {
        var r = Achados()
        var pilha: [(String, Int, String?)] = [(amb.home, 0, nil)]
        while let (p, nivel, repoPai) = pilha.popLast() {
            if cancelar?.cancelado == true { break }
            let fs = Leitura.filhos(p).itens
            var repo = repoPai
            if let g = fs.first(where: { $0.nome == ".git" && !$0.link }) {
                repo = p
                if g.pasta { r.repositorios.append(p) }
            }
            for f in fs where f.pasta && !f.montagem && !f.soNaNuvem {
                let n = f.nome.lowercased()
                if nivel == 0
                    && (Guarda.pastasDeCasa.contains(n) && !["documents", "desktop", "downloads", "sites"].contains(n) || n.hasPrefix("."))
                {
                    continue
                }
                if artefatos[n] != nil {
                    // "build", "dist"… só contam dentro de um projeto; node_modules conta sempre.
                    if repo != nil || n == "node_modules" { r.artefatos.append((f.caminho, repo)); continue }
                }
                if n.hasPrefix(".") && n != ".claude" && n != ".worktrees" { continue }
                if n.hasSuffix(".app") || n.hasSuffix("library") || n == "venv" || n == "site-packages" { continue }
                if nivel < 7 { pilha.append((f.caminho, nivel + 1, repo)) }
            }
        }
        return r
    }

    /// Nil = pode sair. Conferido na varredura e de novo na hora de remover.
    static func motivoParaManter(_ caminho: String, repo: String? = nil, processos: Processos) -> Frase? {
        guard let repo = repo ?? repositorio(de: caminho) else {
            return Frase("Sem git: não dá para conferir se volta", "No git: cannot verify it can be rebuilt")
        }
        guard Shell.temGit else { return Frase("Git não instalado", "Git not installed") }
        if processos.rodandoDentro(repo) { return Frase("Projeto em uso agora", "Project in use now") }
        let rel = String(caminho.dropFirst(repo.count + 1))
        // 0 = ignorado, 1 = não ignorado, outro = erro
        if Shell.git(repo, ["check-ignore", "-q", "--", rel]).status != 0 {
            return Frase("O git não ignora esta pasta", "Not ignored by git")
        }
        let rastreados = Shell.git(repo, ["ls-files", "--", rel])
        if !rastreados.ok || !rastreados.out.isEmpty { return Frase("Tem arquivos guardados no git", "Contains files tracked by git") }
        if let u = ultimoUso(repo, rel), Date().timeIntervalSince(u) < diasParado * 86400 {
            return Frase("Projeto mexido há pouco", "Project changed recently")
        }
        return nil
    }
    static func repositorio(de caminho: String) -> String? {
        var p = (caminho as NSString).deletingLastPathComponent
        while p.count > 1 { if Leitura.existe(p + "/.git") { return p }; p = (p as NSString).deletingLastPathComponent }
        return nil
    }
    /// Último sinal de trabalho: git e arquivos do projeto, sem contar o que é artefato.
    static func ultimoUso(_ repo: String, _ rel: String) -> Date? {
        var ds = ["HEAD", "index", "logs/HEAD", "FETCH_HEAD"].compactMap { Leitura.mtime(repo + "/.git/" + $0) }
        var pastas = [repo, (repo + "/" + rel as NSString).deletingLastPathComponent]
        for _ in 0..<2 {
            var prox: [String] = []
            for p in Set(pastas) {
                for f in Leitura.filhos(p).itens where artefatos[f.nome.lowercased()] == nil && f.nome != ".git" && f.nome != ".DS_Store" {
                    if f.pasta {
                        if !f.nome.hasPrefix(".") { prox.append(f.caminho) }
                    } else {
                        ds.append(Date(timeIntervalSince1970: Double(f.mtime)))
                    }
                }
            }
            pastas = prox
        }
        return ds.max()
    }

    static func avaliar(_ a: Achados, processos: Processos, cancelar: Cancelamento?) -> ([Item], [Item]) {
        let todos = mapaParalelo(a.artefatos) { x -> Item? in
            let m = Medidor.medir(x.caminho, cancelar: cancelar)
            guard m.bytes >= 1_000_000 else { return nil }
            let motivo = motivoParaManter(x.caminho, repo: x.repo, processos: processos)
            let base = x.repo ?? (x.caminho as NSString).deletingLastPathComponent
            let rel = x.repo.map { String(x.caminho.dropFirst($0.count + 1)) } ?? (x.caminho as NSString).lastPathComponent
            let uso = x.repo.flatMap { ultimoUso($0, rel) }
            return Item(
                nome: Frase((base as NSString).lastPathComponent + " · " + rel),
                detalhe: Frase(artefatos[(x.caminho as NSString).lastPathComponent.lowercased()] ?? ""), caminho: x.caminho, bytes: m.bytes,
                data: uso,
                marcado: false, retido: motivo, contexto: .projeto)
        }.compactMap { $0 }
        return (todos.filter { $0.retido == nil }, todos.filter { $0.retido != nil })
    }
}

public enum Worktrees {
    static func varrer(_ repos: [String], processos: Processos, cancelar: Cancelamento?) -> ([Item], [Item]) {
        guard Shell.temGit else { return ([], []) }
        var alvos: [(repo: String, wt: String)] = []
        for r in repos where !Leitura.filhos(r + "/.git/worktrees").itens.isEmpty {
            for l in Shell.git(r, ["worktree", "list", "--porcelain"]).out.components(separatedBy: "\n\n") {
                guard let p = l.split(separator: "\n").first(where: { $0.hasPrefix("worktree ") })?.dropFirst(9) else { continue }
                if Guarda.real(String(p)) != Guarda.real(r), Leitura.existe(String(p)) { alvos.append((r, String(p))) }
            }
        }
        let itens = mapaParalelo(alvos) { a -> Item in
            let motivo = motivoParaManter(a.wt, repo: a.repo, processos: processos)
            let ignorados = Shell.git(a.wt, ["status", "--porcelain", "--ignored"]).out.split(separator: "\n").filter { $0.hasPrefix("!!") }
                .map { String($0.dropFirst(3)) }
            let sensiveis = ignorados.filter { $0.contains(".env") }
            let aviso: Frase =
                !sensiveis.isEmpty
                ? Frase("Sai junto: \(sensiveis.joined(separator: ", "))", "Also goes: \(sensiveis.joined(separator: ", "))")
                : Frase("Sai de vez, pelo git. A branch fica", "Removed for good, via git. The branch stays")
            return Item(
                nome: Frase("worktree · " + (a.wt as NSString).lastPathComponent), detalhe: Frase((a.repo as NSString).lastPathComponent),
                caminho: a.wt, bytes: Medidor.medir(a.wt, cancelar: cancelar).bytes,
                data: Leitura.mtime(a.wt), marcado: false, aviso: aviso, retido: motivo, acao: .worktree(repo: a.repo), contexto: .worktree)
        }
        return (itens.filter { $0.retido == nil }, itens.filter { $0.retido != nil })
    }

    static func branchPadrao(_ repo: String) -> String? {
        let s = Shell.git(repo, ["symbolic-ref", "--short", "refs/remotes/origin/HEAD"])
        if s.ok { return s.out.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ["main", "master"].first { Shell.git(repo, ["show-ref", "--verify", "--quiet", "refs/heads/" + $0]).ok }
    }

    static func motivoParaManter(_ wt: String, repo: String, processos: Processos) -> Frase? {
        let duvida = Frase("Sem como verificar", "Cannot verify")
        let dir = Shell.git(wt, ["rev-parse", "--absolute-git-dir"])
        guard dir.ok else { return duvida }
        let g = dir.out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard g.contains("/worktrees/") else { return duvida }
        if Leitura.existe(g + "/locked") { return Frase("Travado", "Locked") }
        if Leitura.existe(wt + "/.gitmodules") { return Frase("Tem submódulos", "Has submodules") }
        if processos.rodandoDentro(Guarda.real(wt) ?? wt) { return Frase("Em uso agora", "In use now") }
        let st = Shell.git(wt, ["status", "--porcelain", "--untracked-files=normal"])
        guard st.ok else { return duvida }
        if !st.out.isEmpty { return Frase("Alterações sem commit", "Uncommitted changes") }
        guard let padrao = branchPadrao(repo) else { return duvida }
        let anc = Shell.git(wt, ["merge-base", "--is-ancestor", "HEAD", padrao]).status
        if anc == 1 { return Frase("Trabalho fora da branch padrão", "Work not in the default branch") }
        if anc != 0 { return duvida }
        let ds = [g + "/HEAD", g + "/index", g + "/logs/HEAD", wt].compactMap { Leitura.mtime($0) }
        if let u = ds.max(), Date().timeIntervalSince(u) < 86400 { return Frase("Usado nas últimas 24 horas", "Used in the last 24 hours") }
        return nil
    }
}
