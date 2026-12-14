import AppKit
import FaxinaCore
import QuickLook
import SwiftUI

// MARK: Início

struct InicioView: View {
    private let n = Nucleo.eu; @State private var leituras = Leituras(); @State private var sensores = Sensores()
    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Rotulo(n.varrendoInicio ? T("Varrendo…", "Scanning…") : T("Dá para limpar", "Can be cleaned")); Spacer()
                        if let q = n.lixo.quando, !n.varrendoInicio {
                            Text(Fmt.relativo(q)).font(.system(size: 11)).foregroundStyle(Cor.fraco)
                        }
                    }
                    NumeroGrande(bytes: n.totalDeLixo).animation(.snappy, value: n.totalDeLixo)
                    Text(sub).font(.system(size: 13)).foregroundStyle(Cor.fraco).lineLimit(2).frame(minHeight: 34, alignment: .top)
                    HStack(spacing: 12) {
                        Button(T("Limpar \(Fmt.bytes(marcado))", "Clean \(Fmt.bytes(marcado))")) { limpar() }.buttonStyle(BotaoForte())
                            .disabled(n.lixo.escolhidos.isEmpty || n.varrendoInicio).keyboardShortcut(.return, modifiers: .command)
                        Button(T("Conferir item por item", "Review each item")) { n.secao = .lixo }.buttonStyle(BotaoForte(cheio: false))
                            .disabled(n.lixo.grupos.isEmpty)
                        if n.varrendoInicio {
                            Button(T("Parar", "Stop")) {
                                n.lixo.cancelar.cancelar(); n.restos.cancelar.cancelar()
                            }.buttonStyle(BotaoForte(cheio: false))
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).placa(20)
                HStack(spacing: 4) {
                    AnelDeUso(nome: "CPU", valor: leituras.cpu, detalhe: T("\(leituras.nucleos) núcleos", "\(leituras.nucleos) cores"))
                    AnelDeUso(nome: T("Memória", "Memory"), valor: leituras.mem, detalhe: Fmt.bytes(leituras.memUsada))
                    AnelDeUso(
                        nome: T("Disco", "Disk"), valor: leituras.disco, detalhe: Fmt.bytes(leituras.discoLivre) + T(" livres", " free"))
                }.frame(width: 290).placa(16)
            }
            disco
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10)], spacing: 10) {
                    ForEach(n.lixo.grupos.filter { !$0.itens.isEmpty }.sorted { $0.bytes > $1.bytes }) { g in cartao(g) }
                    if !n.restos.grupos.isEmpty { cartaoRestos }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                let s = sensores; leituras = await fundo { s.ler(detalhado: false) }; n.atualizarDisco()
                if n.demonstracao { leituras.discoLivre = n.discoLivre; leituras.discoTotal = n.discoTotal }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
    private var marcado: Int64 { n.lixo.escolhidos.reduce(0) { $0 + $1.bytes } }
    private var sub: String {
        if n.varrendoInicio { return T("Procurando. Seus arquivos continuam como estão.", "Looking. Your files stay as they are.") }
        var p: [String] = []
        let fora = n.totalDeLixo - marcado
        if fora > 1_000_000 && marcado > 0 {
            p.append(
                T(
                    "\(Fmt.bytes(fora)) ficaram desmarcados: app aberto ou demorado de baixar de novo",
                    "\(Fmt.bytes(fora)) left unselected: app is open or slow to download again"))
        }
        if n.totalParaDecidir > 0 {
            p.append(
                T(
                    "Também achei \(Fmt.bytes(n.totalParaDecidir)) para você decidir",
                    "Also found \(Fmt.bytes(n.totalParaDecidir)) for you to decide"))
        }
        if Prefs.eu.totalLimpo > 0 {
            p.append(T("já limpo neste Mac: \(Fmt.bytes(Prefs.eu.totalLimpo))", "cleaned on this Mac: \(Fmt.bytes(Prefs.eu.totalLimpo))"))
        }
        return p.isEmpty
            ? (n.lixo.fase == .nada ? T("Aperte Varrer de novo para começar.", "Press Scan again to start.") : "")
            : p.joined(separator: " · ")
    }
    private func limpar() {
        n.pedir(Pedido(secao: .lixo, titulo: Secao.lixo.titulo, itens: n.lixo.escolhidos) { r in n.lixo.tirar(r.removidos) })
    }
    private var disco: some View {
        let t = Double(max(1, n.discoTotal)), lixo = Double(marcado) / t, apps = Double(n.tamanhoDosApps) / t,
            usado = Double(n.discoTotal - n.discoLivre) / t, resto = max(0, usado - lixo - apps)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Rotulo(T("Seu disco", "Your disk")); Spacer()
                if marcado > 0 {
                    Text(
                        T(
                            "Depois da limpeza: \(Fmt.bytes(n.discoLivre + marcado)) livres",
                            "After cleaning: \(Fmt.bytes(n.discoLivre + marcado)) free")
                    ).font(.system(size: 12, weight: .medium)).foregroundStyle(Cor.acento)
                }
            }
            Barra(partes: [(resto, Cor.fraco), (apps, Cor.fraco.opacity(0.5)), (lixo, Cor.acento)], altura: 14)
            HStack(spacing: 16) {
                legenda(Cor.fraco, T("Arquivos e sistema", "Files and system"), resto * t)
                legenda(Cor.fraco.opacity(0.5), "Apps", apps * t)
                legenda(Cor.acento, T("Vai sair", "To be removed"), lixo * t)
                legenda(Cor.apagado, T("Livre", "Free"), Double(n.discoLivre))
            }
        }.placa()
    }
    private func legenda(_ c: Color, _ t: String, _ b: Double) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10); Text(t).foregroundStyle(Cor.fraco)
            Text(Fmt.bytes(Int64(b))).monospacedDigit().fontWeight(.medium)
        }.font(.system(size: 11.5)).accessibilityElement(children: .combine)
    }
    private func cartao(_ g: Grupo) -> some View {
        bloco(g.titulo.s, g.bytes, g.contaNoTotal ? Fmt.itens(g.itens.count) : T("Você decide", "Your call")) {
            n.lixo.abertos.insert(g.id); n.secao = .lixo
        }
    }
    private var cartaoRestos: some View {
        bloco(
            Secao.restos.titulo.s, n.restos.grupos.reduce(0) { $0 + $1.bytes },
            T("\(n.restos.grupos.count) apps · você decide", "\(n.restos.grupos.count) apps · your call")
        ) { n.secao = .restos }
    }
    private func bloco(_ t: String, _ b: Int64, _ d: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            VStack(alignment: .leading, spacing: 4) {
                Text(t).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(Fmt.bytes(b)).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                Text(d).font(.system(size: 11)).foregroundStyle(Cor.fraco)
            }.frame(maxWidth: .infinity, alignment: .leading).placa(13).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: Lixo e 05 Restos

struct LixoView: View {
    private let n = Nucleo.eu
    var body: some View {
        VStack(spacing: 14) {
            if n.lixo.fase == .nada && n.lixo.grupos.isEmpty {
                Vazio(
                    simbolo: "wind", titulo: T("Ainda não varri", "Not scanned yet"),
                    texto: T("Procurar não muda nada no seu Mac.", "Looking changes nothing on your Mac."), botao: T("Varrer", "Scan")
                ) { Task { await n.varrerLixo() } }
            } else if n.lixo.fase == .pronto && n.lixo.grupos.isEmpty {
                Vazio(simbolo: "checkmark.circle", titulo: T("Nada para limpar", "Nothing to clean"))
            } else {
                ListaDeGrupos(sel: n.lixo).placa(8)
            }
            Rodape(itens: n.lixo.escolhidos) {
                n.pedir(Pedido(secao: .lixo, titulo: Secao.lixo.titulo, itens: n.lixo.escolhidos) { r in n.lixo.tirar(r.removidos) })
            }.disabled(n.lixo.fase == .varrendo)
        }.task { if n.lixo.fase == .nada { await n.varrerLixo() } }
    }
}
struct RestosView: View {
    private let n = Nucleo.eu
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                T(
                    "Sobras de programas que você já removeu. O Faxina se guia pelo nome, então confira antes de marcar.",
                    "What programs you removed left behind. Faxina goes by name, so check before selecting.")
            ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
            if n.restos.fase == .varrendo && n.restos.grupos.isEmpty {
                Varrendo(texto: T("Comparando com os apps instalados…", "Comparing with installed apps…"))
            } else if n.restos.grupos.isEmpty {
                Vazio(simbolo: "checkmark.circle", titulo: T("Nenhum resto encontrado", "No leftovers found"))
            } else {
                ListaDeGrupos(sel: n.restos).placa(8)
            }
            Rodape(itens: n.restos.escolhidos, botao: T("Remover", "Remove")) {
                n.pedir(
                    Pedido(secao: .restos, titulo: Secao.restos.titulo, itens: n.restos.escolhidos) { r in n.restos.tirar(r.removidos) })
            }
        }.task { if n.restos.fase == .nada { await n.varrerRestos() } }
    }
}

struct SeletorDeDisco: View {
    @Binding var caminho: String; let mudou: () -> Void
    @State private var vs: [Volume] = []
    var body: some View {
        Menu {
            Button(T("Pasta pessoal", "Home folder")) { ir(NSHomeDirectory()) }
            ForEach(vs.filter { !$0.raiz }) { v in Button(v.nome) { ir(v.caminho) } }
            Divider()
            Button(T("Escolher pasta…", "Choose folder…")) {
                let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false
                if o.runModal() == .OK, let u = o.url { ir(u.path) }
            }
        } label: {
            Label(
                caminho == NSHomeDirectory() ? T("Pasta pessoal", "Home folder") : (caminho as NSString).lastPathComponent,
                systemImage: "externaldrive")
        }.menuStyle(.button).fixedSize().task { vs = await fundo { Volume.montados() } }
    }
    private func ir(_ c: String) { caminho = c; mudou() }
}

// MARK: Mapa do disco

struct LenteView: View {
    @Bindable var m: ModeloLente; private let n = Nucleo.eu
    @State private var sobre: No?; @State private var foco: ObjectIdentifier?
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                if !m.nuvem { SeletorDeDisco(caminho: $m.caminho) { Task { await m.mapear() } } }
                if let a = m.atual {
                    Button {
                        m.voltar()
                    } label: {
                        Image(systemName: "chevron.left")
                    }.buttonStyle(BotaoForte(cheio: false)).disabled(a.pai == nil).help(T("Voltar (⌘↑)", "Back (⌘↑)")).keyboardShortcut(
                        .upArrow, modifiers: .command)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(a.trilha) { x in
                                Button(x.nome) { m.atual = x }.buttonStyle(.plain).font(
                                    .system(size: 12.5, weight: x === a ? .semibold : .regular)
                                ).foregroundStyle(x === a ? Cor.texto : Cor.fraco)
                                if x !== a { Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(Cor.fraco) }
                            }
                        }
                    }
                }
                Spacer()
                if m.fase == .pronto, let r = m.raiz {
                    Text(
                        "\(Fmt.numero(r.itens)) " + T("itens em", "items in")
                            + String(format: " %.1f s", locale: Idioma.atual.locale, m.duracao)
                    ).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
                }
            }
            if let a = m.atual, m.fase == .pronto {
                HStack(spacing: 14) {
                    Aneis(no: a, versao: m.versao, sobre: $sobre, marcados: Set(m.marcados.keys)) {
                        m.entrar($0)
                    } voltar: {
                        m.voltar()
                    }.placa(12)
                    lista(a).frame(width: 370).placa(8)
                }
            } else if m.fase == .varrendo {
                VStack(spacing: 16) {
                    NumeroGrande(bytes: m.parcial?.bytes ?? 0, tamanho: 60)
                    Text(T("\(Fmt.numero(m.parcial?.itens ?? 0)) itens contados", "\(Fmt.numero(m.parcial?.itens ?? 0)) items counted"))
                        .foregroundStyle(Cor.fraco).monospacedDigit()
                    VStack(spacing: 5) {
                        ForEach(Array((m.parcial?.topo ?? []).prefix(7).enumerated()), id: \.offset) { _, t in
                            HStack {
                                Text(t.nome); Spacer(); Text(Fmt.bytes(t.bytes)).monospacedDigit()
                            }.font(.system(size: 12.5))
                        }
                    }.frame(width: 300)
                    Button(T("Parar", "Stop")) { m.cancelar.cancelar() }.buttonStyle(BotaoForte(cheio: false))
                }.frame(maxWidth: .infinity, maxHeight: .infinity).placa()
            } else {
                Vazio(
                    simbolo: "circle.hexagongrid",
                    titulo: T("Descubra quais pastas enchem o disco", "Find out which folders fill your disk"),
                    texto: T(
                        "O centro é a pasta aberta; para fora, o que há dentro dela. Arco largo é pasta pesada.",
                        "The center is the open folder; outward is what it contains. A wide arc is a heavy folder."),
                    botao: T("Mapear", "Map")
                ) { Task { await m.mapear() } }
            }
            Rodape(itens: m.itens, botao: m.nuvem ? T("Apagar do iCloud", "Delete from iCloud") : T("Remover", "Remove")) {
                if m.nuvem {
                    n.nuvem.apagar(m.itens)
                } else {
                    n.pedir(Pedido(secao: .lente, titulo: Secao.lente.titulo, itens: m.itens) { r in m.tirar(r.removidos) })
                }
            }
        }.task { if m.fase == .nada { await m.mapear() } }
    }
    private func lista(_ a: No) -> some View {
        List(selection: $foco) {
            ForEach(a.filhos.prefix(200)) { f in
                HStack(spacing: 8) {
                    Caixa(estado: m.marcados[f.id] != nil) { m.alternar(f) }
                    Image(systemName: f.negado ? "lock" : f.pasta ? "folder.fill" : "doc").font(.system(size: 12)).foregroundStyle(
                        f.pasta ? Cor.acento : Cor.fraco
                    ).frame(width: 16)
                    Text(f.nome).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle); Spacer(minLength: 4)
                    Text(String(format: "%.0f%%", Double(f.bytes) / Double(max(1, a.bytes)) * 100)).font(.system(size: 11)).foregroundStyle(
                        Cor.fraco
                    ).monospacedDigit()
                    Text(Fmt.bytes(f.bytes)).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().frame(
                        width: 66, alignment: .trailing)
                    if f.pasta {
                        Button {
                            m.entrar(f)
                        } label: {
                            Image(systemName: "chevron.right").font(.system(size: 10)).frame(width: 16, height: 20).contentShape(
                                Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(T("Entrar", "Open"))
                    } else {
                        Color.clear.frame(width: 16)
                    }
                }.contentShape(Rectangle()).onTapGesture(count: 2) { m.entrar(f) }.onHover { if $0 { sobre = f } }.tag(f.id)
                    .contextMenu {
                        Button(T("Mostrar no Finder", "Show in Finder")) { n.mostrarNoFinder(f.caminho) }
                        Button(T("Proteger", "Protect")) {
                            Prefs.eu.proteger(f.caminho); m.marcados[f.id] = nil
                        }
                    }
            }
            if a.soltos > 0 {
                HStack {
                    Text(T("\(Fmt.numero(a.nSoltos)) arquivos pequenos", "\(Fmt.numero(a.nSoltos)) small files")).foregroundStyle(
                        Cor.fraco)
                    Spacer(); Text(Fmt.bytes(a.soltos)).monospacedDigit()
                }.font(.system(size: 12)).padding(.leading, 30)
            }
        }.listStyle(.plain).scrollContentBackground(.hidden).id(m.versao)
            .onKeyPress(.rightArrow) {
                if let f = focado(a) { m.entrar(f); return .handled }; return .ignored
            }.onKeyPress(.return) {
                if let f = focado(a) { m.entrar(f); return .handled }; return .ignored
            }
            .onKeyPress(.leftArrow) {
                m.voltar(); return .handled
            }.onKeyPress(.space) {
                if let f = focado(a) { m.alternar(f); return .handled }; return .ignored
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "pP")) { _ in
                if let f = focado(a) {
                    Prefs.eu.proteger(f.caminho); m.marcados[f.id] = nil; n.aviso = Frase("Protegido: \(f.nome)", "Protected: \(f.nome)")
                    return .handled
                }; return .ignored
            }
    }
    private func focado(_ a: No) -> No? { a.filhos.first { $0.id == foco } }
}

struct Aneis: View {
    struct Arco { let no: No, nivel: Int, de: Double, ate: Double, ramo: Int }
    let no: No, versao: Int; @Binding var sobre: No?; let marcados: Set<ObjectIdentifier>; let entrar: (No) -> Void; let voltar: () -> Void
    static let niveis = 5
    @State private var arcos: [Arco] = []
    private static let cores: [Color] = [
        Color(0x0B8A5F, 0x3FE0A0), Color(0x1767C9, 0x62B0FF), Color(0xA86500, 0xFFB938), Color(0x6D46C8, 0xB79BFF),
        Color(0xC23B2A, 0xFF7B66), Color(0x0E7C8C, 0x52D5E6), Color(0x8A6D00, 0xE3D04B), Color(0xA83579, 0xFF8CC8),
    ]

    var body: some View {
        GeometryReader { g in
            let lado = min(g.size.width, g.size.height), c = CGPoint(x: g.size.width / 2, y: g.size.height / 2), furo = lado * 0.17,
                passo = (lado / 2 - furo) / CGFloat(Self.niveis)
            let arcos = arcos  // lido aqui, e não só dentro do Canvas, para o SwiftUI redesenhar quando mudar
            ZStack {
                Canvas { ctx, _ in
                    for a in arcos {
                        let r0 = furo + passo * CGFloat(a.nivel) + 1.5, r1 = r0 + passo - 3, folga = min(0.006, (a.ate - a.de) * 0.15)
                        var p = Path(); let i = Angle(radians: a.de + folga - .pi / 2), f = Angle(radians: a.ate - folga - .pi / 2)
                        p.addArc(center: c, radius: r1, startAngle: i, endAngle: f, clockwise: false)
                        p.addArc(center: c, radius: r0, startAngle: f, endAngle: i, clockwise: true); p.closeSubpath()
                        let aceso = sobre === a.no, marcado = marcados.contains(a.no.id)
                        ctx.fill(
                            p,
                            with: .color(
                                marcado
                                    ? Cor.erro : Self.cores[a.ramo % Self.cores.count].opacity(aceso ? 1 : 0.82 - Double(a.nivel) * 0.13)))
                        if aceso { ctx.stroke(p, with: .color(Cor.texto), lineWidth: 1.5) }
                    }
                }
                VStack(spacing: 2) {
                    let x = sobre ?? no
                    Text(x.nome).font(.system(size: 12.5, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                    Text(Fmt.bytes(x.bytes)).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(Cor.acento)
                    if no.pai != nil && sobre == nil {
                        Text(T("clique para voltar", "click to go back")).font(.system(size: 9.5)).foregroundStyle(Cor.fraco)
                    }
                }.frame(width: furo * 1.7).position(c).allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onContinuousHover { f in if case .active(let p) = f { sobre = achar(p, c, furo, passo) } else { sobre = nil } }
            .onTapGesture { p in
                if hypot(p.x - c.x, p.y - c.y) < furo { voltar() } else if let a = achar(p, c, furo, passo) { entrar(a); sobre = nil }
            }
        }
        .onAppear(perform: montar).onChange(of: no.id) { montar() }.onChange(of: versao) { montar() }
        .accessibilityElement(children: .ignore).accessibilityLabel(
            T(
                "Mapa em anéis de \(no.nome). A lista ao lado traz os mesmos dados.",
                "Ring map of \(no.nome). The list beside it has the same data."))
    }
    private func montar() {
        var r: [Arco] = []
        func descer(_ n: No, _ nivel: Int, _ de: Double, _ ate: Double, _ ramo: Int?) {
            guard nivel < Self.niveis, n.bytes > 0 else { return }
            var a = de
            for (i, f) in n.filhos.enumerated() {
                let l = (ate - de) * Double(f.bytes) / Double(n.bytes); guard l > 0.012 else { break }
                r.append(Arco(no: f, nivel: nivel, de: a, ate: a + l, ramo: ramo ?? i)); descer(f, nivel + 1, a, a + l, ramo ?? i); a += l
            }
        }
        descer(no, 0, 0, 2 * .pi, nil); arcos = r
    }
    private func achar(_ p: CGPoint, _ c: CGPoint, _ furo: CGFloat, _ passo: CGFloat) -> No? {
        let d = hypot(p.x - c.x, p.y - c.y); guard d >= furo else { return nil }
        let nivel = Int((d - furo) / passo); var a = atan2(p.y - c.y, p.x - c.x) + .pi / 2; if a < 0 { a += 2 * .pi }
        return arcos.first { $0.nivel == nivel && a >= $0.de && a < $0.ate }?.no
    }
}

// MARK: Grandes

struct GrandesView: View {
    @Bindable private var m = Nucleo.eu.grandes; private let n = Nucleo.eu; @State private var foco: String?
    @State private var previa: URL?
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                SeletorDeDisco(caminho: $m.raiz) { Task { await m.varrer() } }
                Picker("", selection: $m.tipo) {
                    Text(T("Todos os tipos", "All types")).tag(TipoDeArquivo?.none)
                    ForEach(TipoDeArquivo.allCases) { Text($0.nome.s).tag(TipoDeArquivo?.some($0)) }
                }.labelsHidden().fixedSize()
                Picker("", selection: $m.idade) { ForEach(ModeloGrandes.Idade.allCases, id: \.self) { Text($0.nome.s).tag($0) } }
                    .labelsHidden().fixedSize()
                Picker("", selection: $m.ordem) { ForEach(ModeloGrandes.Ordem.allCases, id: \.self) { Text($0.nome.s).tag($0) } }
                    .labelsHidden().fixedSize()
                Spacer()
                Text(T("A partir de 100 MB", "100 MB and up") + " · " + Fmt.itens(m.visiveis.count)).font(.system(size: 11.5))
                    .foregroundStyle(Cor.fraco).monospacedDigit()
            }
            if m.fase == .varrendo {
                Varrendo(texto: T("\(Fmt.numero(m.vistos)) arquivos vistos", "\(Fmt.numero(m.vistos)) files seen")) {
                    m.cancelar.cancelar(); m.fase = .nada
                }
            } else if m.visiveis.isEmpty {
                Vazio(
                    simbolo: "shippingbox",
                    titulo: m.fase == .nada
                        ? T("Ainda não varri", "Not scanned yet") : T("Nada com esses filtros", "Nothing matches these filters"))
            } else {
                List(selection: $foco) {
                    ForEach(m.visiveis) { i in
                        LinhaItem(item: i, marcado: m.marcados.contains(i.id), icone: true) { m.alternar(i) }.tag(i.id)
                    }.listRowSeparator(.hidden).listRowBackground(Color.clear)
                }
                .listStyle(.plain).scrollContentBackground(.hidden).placa(8)
                .onKeyPress(.space) {
                    if let i = focado, i.retido == nil { m.alternar(i); return .handled }; return .ignored
                }
                .onKeyPress(characters: CharacterSet(charactersIn: "pP")) { _ in
                    if let i = focado { n.proteger(i); return .handled }; return .ignored
                }
                .onKeyPress(characters: CharacterSet(charactersIn: "yY")) { _ in
                    if let i = focado { previa = URL(fileURLWithPath: i.caminho); return .handled }; return .ignored
                }
                .quickLookPreview($previa)
            }
            Rodape(itens: m.escolhidos, botao: T("Remover", "Remove")) {
                n.pedir(Pedido(secao: .grandes, titulo: Secao.grandes.titulo, itens: m.escolhidos) { r in m.tirar(r.removidos) })
            }
        }.task { if m.fase == .nada { await m.varrer() } }
    }
    private var focado: Item? { m.visiveis.first { $0.id == foco } }
}

// MARK: Apps

struct AppsView: View {
    @Bindable private var m = Nucleo.eu.apps; private let n = Nucleo.eu
    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 8) {
                TextField(T("Buscar app", "Search apps"), text: $m.busca).textFieldStyle(.roundedBorder).padding([.horizontal, .top], 6)
                List(selection: $m.escolhido) {
                    ForEach(m.visiveis) { a in
                        HStack(spacing: 9) {
                            IconeDeArquivo(caminho: a.caminho, lado: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(a.nome).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                Text(a.versao).font(.system(size: 10.5)).foregroundStyle(Cor.fraco).lineLimit(1)
                            }; Spacer()
                            Text(m.tamanhos[a.caminho].map(Fmt.bytes) ?? "…").font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }.padding(.vertical, 2).tag(a.caminho)
                    }.listRowSeparator(.hidden)
                }.listStyle(.plain).scrollContentBackground(.hidden)
            }.frame(width: 290).placa(6)
            if let f = m.ficha {
                ficha(f)
            } else if m.carregando {
                Varrendo(texto: T("Procurando o que ele espalhou…", "Looking for what it spread…"))
            } else {
                Vazio(
                    simbolo: "square.grid.2x2", titulo: T("Escolha um app", "Choose an app"),
                    texto: T(
                        "Escolha um app para ver os arquivos dele e remover tudo de uma vez.",
                        "Pick an app to see its files and remove everything at once."))
            }
        }.task { if m.fase == .nada { await m.listar() } }
    }
    private func ficha(_ f: Desinstalador.Ficha) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconeDeArquivo(caminho: f.app.caminho, lado: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.app.nome).font(.system(size: 18, weight: .bold))
                    Text(f.app.bundleId).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Cor.fraco).textSelection(.enabled)
                }; Spacer()
                if f.aberto {
                    Selo(t: T("Aberto agora", "Open now"), cor: Cor.alerta)
                    Button(T("Encerrar", "Quit")) { Task { await m.encerrar() } }.buttonStyle(BotaoForte(cheio: false))
                }
            }
            if let u = f.fabricante {
                Vazio(
                    simbolo: "shield.lefthalf.filled", titulo: T("App de segurança", "Security app"),
                    texto: T(
                        "Estes apps instalam partes protegidas. Só o desinstalador do fabricante tira tudo do jeito certo.",
                        "These apps install protected parts. Only the developer's uninstaller removes everything properly."),
                    botao: T("Abrir a página do fabricante", "Open the developer's page")
                ) { NSWorkspace.shared.open(u) }
            } else {
                List {
                    ForEach(f.itens) { i in LinhaItem(item: i, marcado: m.marcados.contains(i.id)) { m.alternar(i) } }.listRowSeparator(
                        .hidden
                    ).listRowBackground(Color.clear)
                }.listStyle(.plain).scrollContentBackground(.hidden).placa(8)
                Toggle(T("Tirar também o ícone do Dock", "Also remove the Dock icon"), isOn: Bindable(Prefs.eu).tirarDoDock).font(
                    .system(size: 12.5))
                Rodape(itens: m.escolhidos, botao: T("Desinstalar", "Uninstall")) { pedir(f) }.disabled(f.aberto)
            }
        }
    }
    private func pedir(_ f: Desinstalador.Ficha) {
        let obs =
            m.escolhidos.contains { $0.acao == .finder }
            ? Frase(
                "O Finder vai pedir a senha de administrador para uma parte.",
                "Finder will ask for the administrator password for part of it.") : nil
        n.pedir(
            Pedido(
                secao: .apps, titulo: Frase("Desinstalar \(f.app.nome)", "Uninstall \(f.app.nome)"), itens: m.escolhidos, observacao: obs
            ) { r in
                if r.removidos.contains(f.app.caminho) {
                    if Prefs.eu.tirarDoDock { let a = n.amb; Task.detached { _ = Desinstalador.tirarDoDock(f.app.caminho, amb: a) } }
                    m.escolhido = nil; Task { await m.listar() }
                } else {
                    Task { await m.abrir() }
                }
            })
    }
}

// MARK: Lixeira

struct LixeiraView: View {
    private let m = Nucleo.eu.lixeira
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Rotulo(T("Ainda ocupando o disco", "Still taking space")); NumeroGrande(bytes: m.estado.bytes, tamanho: 60)
                    Text(
                        m.estado.negado
                            ? T(
                                "O macOS só mostra o conteúdo com Acesso Total ao Disco. Esvaziar funciona mesmo assim, pelo Finder.",
                                "macOS only shows the contents with Full Disk Access. Emptying still works, via Finder.")
                            : Fmt.itens(m.estado.itens.count)
                    ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
                }; Spacer()
                VStack(spacing: 8) {
                    if m.esvaziando {
                        ProgressView()
                    } else {
                        BotaoSegurar(titulo: T("Segure para esvaziar", "Hold to empty")) { Task { await m.esvaziar() } }.disabled(
                            !m.estado.negado && m.estado.itens.isEmpty
                        ).opacity(!m.estado.negado && m.estado.itens.isEmpty ? 0.4 : 1)
                    }
                    Button(T("Abrir no Finder", "Open in Finder")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
                    }.buttonStyle(.link)
                }
            }.placa(20)
            if m.fase == .varrendo && m.estado.itens.isEmpty {
                Varrendo(texto: T("Medindo a Lixeira…", "Measuring the Trash…"))
            } else if m.estado.negado {
                Vazio(
                    simbolo: "lock", titulo: T("Sem acesso à Lixeira", "No access to the Trash"),
                    botao: T("Dar Acesso Total ao Disco", "Grant Full Disk Access")
                ) { Permissoes.abrirAcessoTotal() }
            } else if m.estado.itens.isEmpty {
                Vazio(simbolo: "trash", titulo: T("A Lixeira está vazia", "The Trash is empty"))
            } else {
                List {
                    ForEach(m.estado.itens.prefix(300)) { i in
                        HStack(spacing: 10) {
                            IconeDeArquivo(caminho: i.caminho)
                            Text(i.nome.s).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle); Spacer()
                            Text(Fmt.relativo(i.data)).font(.system(size: 11)).foregroundStyle(Cor.fraco)
                            Text(Fmt.bytes(i.bytes)).font(.system(size: 12.5, weight: .semibold, design: .rounded)).monospacedDigit().frame(
                                width: 80, alignment: .trailing)
                        }.padding(.vertical, 3)
                    }.listRowSeparator(.hidden).listRowBackground(Color.clear)
                }.listStyle(.plain).scrollContentBackground(.hidden).placa(8)
            }
        }.task { await m.ler() }
    }
}
