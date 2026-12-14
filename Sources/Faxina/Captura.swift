#if DEBUG
    import AppKit
    import FaxinaCore
    import SwiftUI

    /// Só no build de desenvolvimento: passa por todos as seções e grava uma imagem de cada. Não limpa nada.
    /// Só no build de desenvolvimento. `--demo PASTA` grava as imagens do README; `--casca` confere janela, barra de menus e tela limpa.
    @MainActor enum Captura {
        static func foto(_ w: NSWindow?, _ arq: String) {
            guard let w, let v = w.contentView else { return }
            // Da tela de verdade (só a nossa janela); sem isso o Canvas sai vazio.
            typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            if let s = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                let i = unsafeBitCast(s, to: F.self)(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue(), i.width > 10
            {
                try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arq)); return
            }
            print("sem imagem da tela:", arq)
            guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arq))
        }
        /// Tela limpa sai com Esc segurado; fechar a janela deixa só a barra de menus; o painel dela abre.
        static func casca() {
            BarraDeMenus.eu.atualizar(); Janela.eu.mostrar()
            Task {
                @MainActor func esc(_ t: NSEvent.EventType) {
                    NSApp.postEvent(
                        NSEvent.keyEvent(
                            with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil, characters: "\u{1b}",
                            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!, atStart: false)
                }
                @MainActor func telas() -> Int { NSApp.windows.filter { $0 is TelaLimpa.Janela && $0.isVisible }.count }
                Task {
                    try? await Task.sleep(for: .seconds(25)); print("TRAVOU"); exit(1)
                }
                try? await Task.sleep(for: .seconds(1)); TelaLimpa.eu.abrir(branca: false)
                print("telas abertas:", telas(), "de", NSScreen.screens.count)
                esc(.keyDown); try? await Task.sleep(for: .seconds(1)); esc(.keyUp); try? await Task.sleep(for: .milliseconds(300))
                print("Esc curto, ainda aberta:", telas() > 0, "nível:", TelaLimpa.eu.nivel.v)
                esc(.keyDown); try? await Task.sleep(for: .seconds(3.4))
                print("Esc por 3 s, fechou:", telas() == 0, "opções:", NSApp.presentationOptions.rawValue)
                Janela.eu.w?.performClose(nil); try? await Task.sleep(for: .seconds(1))
                print("janela fechada, ícone na barra:", NSApp.activationPolicy() == .accessory && BarraDeMenus.eu.visivel)
                Janela.eu.mostrar(); try? await Task.sleep(for: .seconds(1))
                print("reabriu:", Janela.eu.w?.isVisible == true, NSApp.activationPolicy() == .regular)
                Acordado.eu.ligar(minutos: 1)
                let s = await fundo { Shell.rodar("/usr/bin/pmset", ["-g", "assertions"]).out.contains("Faxina: manter a tela acordada") }
                Acordado.eu.desligar()
                let d = await fundo { Shell.rodar("/usr/bin/pmset", ["-g", "assertions"]).out.contains("Faxina: manter a tela acordada") }
                print("tela acordada liga:", s, "desliga:", !d); exit(0)
            }
        }
        /// Telas do README, com dados inventados. Não lê os seus arquivos.
        static func demo(_ pasta: String) {
            try? FileManager.default.createDirectory(atPath: pasta, withIntermediateDirectories: true)
            let n = Nucleo.eu, gb: (Double) -> Int64 = { Int64($0 * 1e9) }
            func item(_ nome: String, _ onde: String, _ g: Double, _ dias: Double, marcado: Bool = true, aviso: Frase? = nil) -> Item {
                Item(
                    nome: Frase(nome), detalhe: Frase(onde), caminho: "/demo/" + onde + "/" + nome, bytes: gb(g),
                    data: Date().addingTimeInterval(-dias * 86400), marcado: marcado, aviso: aviso, contexto: .lixo)
            }
            let aberto = Frase("App aberto agora", "App is open")
            n.demonstracao = true
            n.lixo.receber([
                Grupo(
                    id: "caches", titulo: Frase("Caches de apps", "App caches"),
                    descricao: Frase("Arquivos de apoio; cada app refaz os seus", "Support files; each app rebuilds its own"),
                    itens: [
                        item("Navegador", "~/Library/Caches", 2.31, 2), item("Editor de vídeo", "~/Library/Caches", 1.87, 20),
                        item("Música", "~/Library/Caches", 1.12, 1, marcado: false, aviso: aberto),
                        item("Mensageiro", "~/Library/Caches", 0.64, 4), item("Editor de fotos", "~/Library/Caches", 0.41, 33),
                        item("Jogos", "~/Library/Caches", 0.22, 60),
                    ]),
                Grupo(
                    id: "dev", titulo: "Dev",
                    descricao: Frase(
                        "Pacotes que npm, pnpm, bun, Gradle e Cargo guardam para não baixar outra vez",
                        "Packages npm, pnpm, bun, Gradle and Cargo keep to avoid downloading twice"),
                    itens: [item("npm", "~/.npm", 3.4, 5), item("gradle", "~/.gradle", 1.1, 40)]),
                Grupo(id: "logs", titulo: "Logs", descricao: "", itens: [item("app.log", "~/Library/Logs", 0.09, 9)]),
                Grupo(
                    id: "projetos", titulo: Frase("Artefatos de projeto", "Project artifacts"), descricao: "",
                    itens: [item("node_modules", "~/loja", 1.6, 30, marcado: false)], contaNoTotal: false),
                Grupo(
                    id: "instaladores", titulo: Frase("Instaladores", "Installers"), descricao: "",
                    itens: [item("app.dmg", "~/Downloads", 0.74, 90, marcado: false)], contaNoTotal: false),
            ])
            n.discoTotal = gb(494); n.discoLivre = gb(61); n.tamanhoDosApps = gb(48)
            // Arquivos vazios com tamanho declarado: pesam no mapa e não ocupam o disco.
            let raiz = NSTemporaryDirectory() + "faxina-demo-\(getpid())/mapa"
            for (c, g) in [
                ("Vídeos/Viagem/dia1.mov", 8.2), ("Vídeos/Viagem/dia2.mov", 6.1), ("Vídeos/Aulas/01.mp4", 3.3),
                ("Vídeos/Aulas/02.mp4", 2.9), ("Fotos/2025/a.raw", 4.2), ("Fotos/2025/b.raw", 3.1), ("Fotos/2024/c.raw", 2.6),
                ("Projetos/loja/fotos.zip", 2.4), ("Projetos/site/video.mp4", 1.9), ("Projetos/app/base.db", 1.2),
                ("Música/ensaio.wav", 2.2), ("Música/show.wav", 1.4), ("Documentos/Livro/livro.pdf", 0.9), ("Documentos/aulas.key", 0.7),
            ] as [(String, Double)] {
                let p = raiz + "/" + c
                try? FileManager.default.createDirectory(
                    atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: p, contents: nil); truncate(p, gb(g))
            }
            let mapa = Nuvem.mapear(raiz, nome: T("Pasta pessoal", "Home folder")); n.lente.raiz = mapa; n.lente.atual = mapa
            n.lente.fase = .pronto; n.lente.duracao = 1.4
            Janela.eu.mostrar(); Janela.eu.w?.setContentSize(NSSize(width: 1120, height: 740))
            Task {
                func pausa(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
                for (nome, aparencia) in [("", NSAppearance.Name.darkAqua), ("-claro", .aqua)] {
                    NSApp.appearance = NSAppearance(named: aparencia)
                    n.secao = .inicio; await pausa(2.5); foto(Janela.eu.w, pasta + "/visao-geral\(nome).png")
                    n.secao = .lixo; n.lixo.abertos = ["caches"]; await pausa(1); foto(Janela.eu.w, pasta + "/arquivos-inuteis\(nome).png")
                    n.secao = .lente; await pausa(1); foto(Janela.eu.w, pasta + "/mapa-do-disco\(nome).png")
                }
                try? FileManager.default.removeItem(atPath: (raiz as NSString).deletingLastPathComponent); exit(0)
            }
        }
    }
#endif
