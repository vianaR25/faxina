import AppKit
import Foundation

public struct ItemDeInicio: Identifiable, Hashable, Sendable {
    public enum Tipo: String, Sendable { case agente, agenteGlobal, servico, itemDeInicio, registrado }
    public var id: String { tipo.rawValue + ":" + (arquivo.isEmpty ? etiqueta : arquivo) }
    public var tipo: Tipo
    public var etiqueta: String
    public var arquivo: String  // plist, ou o app no caso de item de início
    public var programa: String
    public var dono: String?  // app dono
    public var ligado: Bool
    public var orfao: Bool
    public var precisaSenha: Bool { tipo == .agenteGlobal || tipo == .servico }
    public var tipoNome: Frase {
        switch tipo {
        case .agente: Frase("Agente", "Agent")
        case .agenteGlobal: Frase("Agente de todos os usuários", "Agent for all users")
        case .servico: Frase("Serviço do sistema", "System service")
        case .itemDeInicio: Frase("Item de Início", "Login item")
        case .registrado: Frase("Registrado pelo app", "Registered by the app")
        }
    }
}

public enum AoLigar {
    static func pastaDesligados(_ amb: Ambiente) -> String { amb.suporte + "/Desligados" }

    static func programa(_ p: [String: Any]) -> String? {
        if let x = p["Program"] as? String { return x }
        if let a = p["ProgramArguments"] as? [String], let x = a.first {
            // "sh -c …" e afins: o programa de verdade é o primeiro caminho absoluto dos argumentos.
            if ["sh", "bash", "zsh", "env", "open"].contains((x as NSString).lastPathComponent),
                let y = a.dropFirst().first(where: { $0.hasPrefix("/") && !$0.contains(" ") })
            {
                return y
            }
            return x
        }
        return nil
    }
    static func dono(_ p: [String: Any], _ exe: String?, _ apps: [AppInstalado]) -> String? {
        if let e = exe, let r = e.range(of: ".app/") { return (String(e[..<r.lowerBound]) as NSString).lastPathComponent }
        let ids =
            ((p["AssociatedBundleIdentifiers"] as? [String]) ?? (p["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []) + [
                (p["Label"] as? String) ?? ""
            ]
        for i in ids.map({ $0.lowercased() }) where !i.isEmpty {
            if let a = apps.first(where: { !$0.bundleId.isEmpty && Apps.pertence(i, a: $0.bundleId.lowercased()) }) { return a.nome }
        }
        // Sem ligação direta, o fabricante ajuda a reconhecer (com.docker.vmnetd → Docker).
        let fab = Apps.fabricante((p["Label"] as? String) ?? "")
        let doFab = apps.filter { $0.fabricante == fab }
        if doFab.count == 1 { return doFab[0].nome }
        if doFab.count > 1, let n = fab.split(separator: ".").last { return n.prefix(1).uppercased() + n.dropFirst() }
        return nil
    }

    public static func varrer(_ amb: Ambiente, comItensDeInicio: Bool = true) -> [ItemDeInicio] {
        let apps = Apps.instalados(amb), uid = getuid()
        // "label" => disabled | true
        func desativados(_ alvo: String) -> Set<String> {
            Set(
                Shell.rodar("/bin/launchctl", ["print-disabled", alvo], limite: 10).out.split(separator: "\n").filter {
                    $0.contains("=> disabled") || $0.contains("=> true")
                }
                .compactMap { $0.split(separator: "\"").dropFirst().first.map(String.init) })
        }
        let offU = desativados("gui/\(uid)"), offS = desativados("system")
        var r: [ItemDeInicio] = []
        func ler(_ pasta: String, _ tipo: ItemDeInicio.Tipo, guardado: Bool) {
            for f in Leitura.filhos(pasta).itens where f.nome.hasSuffix(".plist") && !f.nome.hasPrefix("com.apple.") {
                guard let p = NSDictionary(contentsOfFile: f.caminho) as? [String: Any] else { continue }
                let et = (p["Label"] as? String) ?? (f.nome as NSString).deletingPathExtension, exe = programa(p)
                let off = guardado || (tipo == .servico ? offS : offU).contains(et)
                r.append(
                    ItemDeInicio(
                        tipo: tipo, etiqueta: et, arquivo: f.caminho, programa: exe ?? "", dono: dono(p, exe, apps), ligado: !off,
                        orfao: exe.map { $0.hasPrefix("/") && !Leitura.existe($0) } ?? false))
            }
        }
        ler(amb.library + "/LaunchAgents", .agente, guardado: false)
        ler(amb.libraryGlobal + "/LaunchAgents", .agenteGlobal, guardado: false)
        ler(amb.libraryGlobal + "/LaunchDaemons", .servico, guardado: false)
        for t in [ItemDeInicio.Tipo.agente, .agenteGlobal, .servico] { ler(pastaDesligados(amb) + "/" + t.rawValue, t, guardado: true) }

        // Apps que se registram sozinhos no macOS: só os Ajustes do Sistema desligam.
        for a in apps {
            for (sub, _) in [("LoginItems", 0), ("LaunchAgents", 0), ("LaunchDaemons", 0)] {
                for f in Leitura.filhos(a.caminho + "/Contents/Library/" + sub).itens
                where f.nome.hasSuffix(".app") || f.nome.hasSuffix(".plist") {
                    r.append(
                        ItemDeInicio(
                            tipo: .registrado, etiqueta: (f.nome as NSString).deletingPathExtension, arquivo: f.caminho, programa: sub,
                            dono: a.nome, ligado: true, orfao: false))
                }
            }
        }
        if comItensDeInicio { r += itensDeInicio(amb) }
        return r
    }

    static func arquivoDeItens(_ amb: Ambiente) -> String { amb.suporte + "/itens-de-inicio.json" }
    static func itensDeInicio(_ amb: Ambiente) -> [ItemDeInicio] {
        var r: [ItemDeInicio] = []
        let s = Shell.rodar(
            "/usr/bin/osascript",
            [
                "-e", "set r to \"\"", "-e", "tell application \"System Events\"", "-e", "repeat with i in login items", "-e",
                "set r to r & (name of i) & tab & (path of i) & linefeed", "-e", "end repeat", "-e", "end tell", "-e", "return r",
            ], limite: 60)
        for l in s.out.split(separator: "\n") {
            let p = l.split(separator: "\t").map(String.init); guard p.count == 2 else { continue }
            let c = p[1].hasSuffix("/") ? String(p[1].dropLast()) : p[1]
            r.append(
                ItemDeInicio(
                    tipo: .itemDeInicio, etiqueta: p[0], arquivo: c, programa: c, dono: p[0], ligado: true, orfao: !Leitura.existe(c)))
        }
        let guardados = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: arquivoDeItens(amb))))) ?? []
        for c in guardados where !r.contains(where: { $0.arquivo == c }) {
            let n = ((c as NSString).lastPathComponent as NSString).deletingPathExtension
            r.append(
                ItemDeInicio(tipo: .itemDeInicio, etiqueta: n, arquivo: c, programa: c, dono: n, ligado: false, orfao: !Leitura.existe(c)))
        }
        return r
    }

    /// Desligar guarda o arquivo numa pasta do Faxina; ligar devolve. Nada é apagado. Nil = deu certo.
    public static func mudar(_ i: ItemDeInicio, ligar: Bool, amb: Ambiente) -> Frase? {
        let fm = FileManager.default, uid = getuid()
        let falhou = Frase("O macOS não deixou mudar este item", "macOS did not allow changing this item")
        switch i.tipo {
        case .registrado: return Frase("Este item só muda nos Ajustes do Sistema", "This item can only be changed in System Settings")
        case .itemDeInicio:
            let arq = arquivoDeItens(amb)
            var g = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: arq)))) ?? []
            let cmd =
                ligar
                ? "tell application \"System Events\" to make new login item at end with properties {path:\(Shell.aspasAppleScript(i.arquivo)), hidden:false}"
                : "tell application \"System Events\" to delete login item \(Shell.aspasAppleScript(i.etiqueta))"
            guard Shell.rodar("/usr/bin/osascript", ["-e", cmd], limite: 60).ok else { return falhou }
            g.removeAll { $0 == i.arquivo }; if !ligar { g.append(i.arquivo) }
            try? fm.createDirectory(atPath: amb.suporte, withIntermediateDirectories: true)
            try? JSONEncoder().encode(g).write(to: URL(fileURLWithPath: arq))
            return nil
        case .agente, .agenteGlobal, .servico:
            let casa =
                i.tipo == .agente
                ? amb.library + "/LaunchAgents" : amb.libraryGlobal + (i.tipo == .servico ? "/LaunchDaemons" : "/LaunchAgents")
            let pasta = pastaDesligados(amb) + "/" + i.tipo.rawValue, nome = (i.arquivo as NSString).lastPathComponent
            let dominio = i.tipo == .servico ? "system" : "gui/\(uid)"
            let destino = (ligar ? casa : pasta) + "/" + nome
            let guardado = i.arquivo.hasPrefix(pasta + "/")
            do { try fm.createDirectory(atPath: pasta, withIntermediateDirectories: true) } catch {
                return Frase(error.localizedDescription)
            }
            if !ligar, case .recusa(let m) = Guarda(amb).avaliar(i.arquivo, .aoLigar) { return m }
            if i.tipo == .agente {
                if ligar {
                    if guardado {
                        do { try fm.moveItem(atPath: i.arquivo, toPath: destino) } catch { return Frase(error.localizedDescription) }
                    }
                    _ = Shell.rodar("/bin/launchctl", ["enable", "\(dominio)/\(i.etiqueta)"])
                    _ = Shell.rodar("/bin/launchctl", ["bootstrap", dominio, destino])
                } else {
                    _ = Shell.rodar("/bin/launchctl", ["bootout", "\(dominio)/\(i.etiqueta)"])
                    do { try fm.moveItem(atPath: i.arquivo, toPath: destino) } catch { return Frase(error.localizedDescription) }
                }
                return nil
            }
            let q = Shell.aspasSh, alvo = q("\(dominio)/\(i.etiqueta)")
            let cmd =
                ligar
                ? (guardado
                    ? "/bin/mv -n \(q(i.arquivo)) \(q(destino)) && /usr/sbin/chown root:wheel \(q(destino)) && /bin/chmod 644 \(q(destino)) && "
                    : "") + "/bin/launchctl enable \(alvo); /bin/launchctl bootstrap \(dominio) \(q(destino)) || true"
                : "/bin/launchctl bootout \(alvo) 2>/dev/null; /bin/mv -n \(q(i.arquivo)) \(q(destino))"
            let s = Shell.comoAdmin(
                cmd,
                motivo: T(
                    "O Faxina vai \(ligar ? "ligar" : "desligar") \(i.etiqueta).", "Faxina will turn \(ligar ? "on" : "off") \(i.etiqueta)."
                ))
            return s.ok && Leitura.existe(destino) ? nil : falhou
        }
    }

    /// Órfão (o programa sumiu): a etiqueta vai para a Lixeira.
    public static func itemParaRemover(_ i: ItemDeInicio) -> Item? {
        guard i.orfao, i.tipo != .registrado, i.tipo != .itemDeInicio else { return nil }
        return Item(
            nome: Frase(i.etiqueta), caminho: i.arquivo, bytes: Medidor.medir(i.arquivo).bytes, marcado: true,
            acao: i.precisaSenha ? .finder : .padrao, contexto: .aoLigar)
    }
}
