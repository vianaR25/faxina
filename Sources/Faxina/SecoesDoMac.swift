import AppKit
import FaxinaCore
import ImageIO
import QuickLook
import ServiceManagement
import SwiftUI

// MARK: Updates

struct UpdatesView: View {
    @Bindable private var m = Nucleo.eu.updates; @State private var notas: Atualizacao?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if m.fase == .varrendo {
                Varrendo(
                    texto: m.progresso.1 == 0
                        ? T("Lendo a lista do Homebrew…", "Reading the Homebrew list…")
                        : T("\(m.progresso.0) de \(m.progresso.1) apps", "\(m.progresso.0) of \(m.progresso.1) apps"))
            } else if m.fase == .nada {
                Vazio(
                    simbolo: "arrow.triangle.2.circlepath", titulo: T("Procurar versões novas", "Look for new versions"),
                    texto: T(
                        "Pergunto direto à App Store, ao Homebrew e ao site de cada fabricante.",
                        "I ask the App Store, Homebrew and each developer's site directly."), botao: T("Procurar", "Check")
                ) { Task { await m.procurar() } }
            } else {
                HStack {
                    Text(
                        T(
                            "\(m.visiveis.count) atualizações · \(m.verificados) apps verificados",
                            "\(m.visiveis.count) updates · \(m.verificados) apps checked")
                    ).font(.system(size: 13, weight: .medium)); Spacer()
                    Button(T("Atualizar tudo", "Update all")) { Task { await m.atualizarTudo() } }.buttonStyle(BotaoForte()).disabled(
                        !m.visiveis.contains { $0.instalaSozinho && m.estados[$0.id] == nil })
                }
                if let a = avisoHomebrew { Label(a, systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(Cor.alerta) }
                if m.visiveis.isEmpty {
                    Vazio(simbolo: "checkmark.circle", titulo: T("Tudo em dia", "Everything is up to date"))
                } else {
                    List { ForEach(m.visiveis) { u in linha(u) }.listRowSeparator(.hidden).listRowBackground(Color.clear) }.listStyle(
                        .plain
                    ).scrollContentBackground(.hidden).placa(8)
                }
                if !m.semFonte.isEmpty {
                    Text(
                        T("Sem fonte pública para conferir: ", "No public source to check: ")
                            + m.semFonte.map(\.nome).joined(separator: ", ")
                    ).font(.system(size: 11.5)).foregroundStyle(Cor.fraco).lineLimit(2).help(m.semFonte.map(\.nome).joined(separator: "\n"))
                }
            }
        }.task { if m.fase == .nada { await m.procurar() } }.sheet(item: $notas) { NotasView(u: $0) }
    }
    private var avisoHomebrew: String? {
        switch m.homebrew {
        case .rede: nil
        case .copiaLocal(let d):
            T(
                "O site do Homebrew não respondeu. Usei a lista que o brew guardou neste Mac \(Fmt.relativo(d)).",
                "The Homebrew site did not respond. I used the list brew saved on this Mac \(Fmt.relativo(d)).")
        case .nenhuma:
            T(
                "O site do Homebrew não respondeu: os apps que dependem dele não foram conferidos.",
                "The Homebrew site did not respond: apps that depend on it were not checked.")
        }
    }
    private func linha(_ u: Atualizacao) -> some View {
        HStack(spacing: 12) {
            IconeDeArquivo(caminho: u.app.caminho, lado: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(u.app.nome).font(.system(size: 13, weight: .semibold))
                Text("\(u.app.versao) → \(u.nova)").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Cor.fraco).lineLimit(1)
            }; Spacer(minLength: 8); Selo(t: u.fonte.rawValue)
            if u.notas?.isEmpty == false || u.paginaDeNotas != nil {
                Button(T("Notas", "Notes")) {
                    if u.notas?.isEmpty == false { notas = u } else if let p = u.paginaDeNotas { NSWorkspace.shared.open(p) }
                }.buttonStyle(.link).font(.system(size: 12))
            }
            switch m.estados[u.id] {
            case .passo(let p):
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small); Text(p.s).font(.system(size: 12))
                }.frame(width: 130, alignment: .trailing)
            case .feito:
                Label(T("Atualizado", "Updated"), systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(
                    Cor.acento
                ).frame(width: 130, alignment: .trailing)
            case .erro(let e):
                VStack(alignment: .trailing, spacing: 2) {
                    Text(e).font(.system(size: 11)).foregroundStyle(Cor.alerta).multilineTextAlignment(.trailing).lineLimit(3)
                    if let p = u.pagina {
                        Button(T("Abrir o site", "Open website")) { NSWorkspace.shared.open(p) }.buttonStyle(.link).font(.system(size: 11))
                    }
                }.frame(width: 190, alignment: .trailing)
            case nil:
                Button(u.instalaSozinho ? T("Atualizar", "Update") : u.fonte == .appStore ? "App Store" : T("Abrir o site", "Open website"))
                { Task { await m.atualizar(u) } }.buttonStyle(BotaoForte(cheio: false)).lineLimit(1).fixedSize().frame(
                    width: 130, alignment: .trailing)
            }
        }.padding(.vertical, 5).contextMenu {
            Button(T("Ignorar a versão \(u.nova)", "Skip version \(u.nova)")) { Prefs.eu.ignoradas[u.app.bundleId] = u.nova }
            Button(T("Mostrar no Finder", "Show in Finder")) { Nucleo.eu.mostrarNoFinder(u.app.caminho) }
        }
    }
}
struct NotasView: View {
    let u: Atualizacao; @Environment(\.dismiss) var fechar
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(u.app.nome) \(u.nova)").font(.system(size: 17, weight: .bold))
            ScrollView {
                Text(u.notas ?? "").font(.system(size: 12.5)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer(); Button(T("Fechar", "Close")) { fechar() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 480, height: 380)
    }
}

// MARK: Cópias

struct CopiasView: View {
    @Bindable private var m = Nucleo.eu.copias; @Bindable private var p = Prefs.eu; private let n = Nucleo.eu
    @State private var onde = false; @State private var previa: URL?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Picker("", selection: $m.parecidas) {
                    Text(T("Idênticos", "Identical")).tag(false); Text(T("Fotos parecidas", "Similar photos")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Button {
                    onde.toggle()
                } label: {
                    Label(
                        T("Onde procurar (\(p.pastasDeCopias.count))", "Where to look (\(p.pastasDeCopias.count))"), systemImage: "folder")
                }.buttonStyle(BotaoForte(cheio: false)).popover(isPresented: $onde) { pastas }
                if !m.parecidas {
                    Picker("", selection: $m.tipo) {
                        Text(T("Todos os tipos", "All types")).tag(TipoDeArquivo?.none)
                        ForEach([TipoDeArquivo.video, .imagem, .disco, .documento, .compactado, .audio]) {
                            Text($0.nome.s).tag(TipoDeArquivo?.some($0))
                        }
                    }.labelsHidden().fixedSize()
                }
                Spacer()
                if m.fase == .pronto {
                    Text(T("\(m.visiveis.count) grupos", "\(m.visiveis.count) groups")).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
                }
            }
            Text(
                m.parecidas
                    ? T(
                        "As fotos não saem do computador para comparar. Marque as que quer remover; o grupo inteiro não dá.",
                        "Photos never leave the computer to be compared. Select the ones to remove; a whole group cannot go.")
                    : T(
                        "O Faxina lê os arquivos até o fim antes de dizer que são iguais, e guarda um de cada.",
                        "Faxina reads files to the end before calling them identical, and keeps one of each.")
            ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
            if m.fase == .varrendo {
                Varrendo(texto: m.passo.s) {
                    m.cancelar.cancelar(); m.fase = .nada
                }
            } else if m.fase == .nada {
                Vazio(
                    simbolo: "doc.on.doc",
                    titulo: T("Procurar em \(p.pastasDeCopias.count) pastas", "Look in \(p.pastasDeCopias.count) folders"),
                    texto: p.pastasDeCopias.map { $0.replacingOccurrences(of: NSHomeDirectory(), with: "~") }.joined(separator: "  ·  "),
                    botao: T("Procurar", "Search")
                ) { Task { await m.varrer() } }
            } else if m.visiveis.isEmpty {
                Vazio(simbolo: "checkmark.circle", titulo: T("Nenhuma cópia encontrada", "No copies found"))
            } else {
                ScrollView { LazyVStack(spacing: 10) { ForEach(m.visiveis) { c in if m.parecidas { fotos(c) } else { iguais(c) } } } }
                    .quickLookPreview($previa)
            }
            Rodape(itens: m.escolhidos, botao: T("Remover", "Remove")) {
                n.pedir(Pedido(secao: .copias, titulo: Secao.copias.titulo, itens: m.escolhidos) { r in m.tirar(r.removidos) })
            }
        }
    }
    private var pastas: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(p.pastasDeCopias, id: \.self) { c in
                HStack {
                    Image(systemName: "folder")
                    Text(c.replacingOccurrences(of: NSHomeDirectory(), with: "~")).lineLimit(1).truncationMode(.middle); Spacer()
                    Button {
                        p.pastasDeCopias.removeAll { $0 == c }
                    } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.plain).accessibilityLabel(T("Tirar", "Remove"))
                }.font(.system(size: 12.5))
            }
            Button(T("Adicionar pasta…", "Add folder…")) {
                let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.allowsMultipleSelection = true
                if o.runModal() == .OK { for u in o.urls where !p.pastasDeCopias.contains(u.path) { p.pastasDeCopias.append(u.path) } }
            }
            Divider()
            Toggle(
                T("Incluir dependências de projetos (node_modules, Pods…)", "Include project dependencies (node_modules, Pods…)"),
                isOn: $p.copiasComDependencias
            ).font(.system(size: 12.5))
        }.padding(16).frame(width: 380)
    }
    private func iguais(_ c: Conjunto) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Cor.acento).frame(width: 22)
                IconeDeArquivo(caminho: c.fica.caminho)
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.fica.nome.s).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(c.fica.detalhe.s).font(.system(size: 11)).foregroundStyle(Cor.fraco).lineLimit(1).truncationMode(.middle)
                }; Spacer(); Selo(t: T("Fica", "Stays"), cor: Cor.acento)
                Text(Fmt.bytes(c.fica.bytes)).font(.system(size: 12.5, weight: .semibold, design: .rounded)).frame(
                    width: 78, alignment: .trailing)
            }.padding(.vertical, 4).onTapGesture(count: 2) { previa = URL(fileURLWithPath: c.fica.caminho) }
            ForEach(c.copias) { i in
                LinhaItem(item: i, marcado: m.marcados.contains(i.id), icone: true) { m.alternar(i) }.onTapGesture(count: 2) {
                    previa = URL(fileURLWithPath: i.caminho)
                }
            }
        }.placa(10)
    }
    private func fotos(_ c: Conjunto) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach([c.fica] + c.copias) { i in
                    let fica = i.id == c.fica.id
                    VStack(alignment: .leading, spacing: 5) {
                        Miniatura(caminho: i.caminho).frame(width: 150, height: 112).clipShape(RoundedRectangle(cornerRadius: 8)).overlay(
                            RoundedRectangle(cornerRadius: 8).strokeBorder(
                                fica ? Cor.acento : m.marcados.contains(i.id) ? Cor.erro : Cor.linha, lineWidth: fica ? 2 : 1)
                        ).onTapGesture { previa = URL(fileURLWithPath: i.caminho) }
                        HStack(spacing: 4) {
                            if fica {
                                Selo(t: T("Fica", "Stays"), cor: Cor.acento)
                            } else {
                                Caixa(estado: m.marcados.contains(i.id)) { m.alternar(i) }
                                Text(T("Remover", "Remove")).font(.system(size: 11)); Spacer(minLength: 4)
                                Button(T("Ficar", "Keep")) { m.ficarCom(i, em: c) }.buttonStyle(.link).font(.system(size: 11)).help(
                                    T("Ficar com esta e poder remover a outra", "Keep this one and allow removing the other"))
                            }
                        }
                        Text(i.nome.s).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Text(Fmt.bytes(i.bytes) + " · " + (i.detalhe.s.components(separatedBy: " · ").last ?? "")).font(.system(size: 10.5))
                            .foregroundStyle(Cor.fraco)
                    }.frame(width: 150).help(i.detalhe.s).contextMenu {
                        Button(T("Mostrar no Finder", "Show in Finder")) { n.mostrarNoFinder(i.caminho) }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).placa(12)
    }
}
struct Miniatura: View {
    let caminho: String; @State private var img: CGImage?
    var body: some View {
        ZStack {
            Cor.placa2; if let img { Image(decorative: img, scale: 1).resizable().scaledToFill() }
        }.task(id: caminho) {
            let c = caminho
            img = await fundo {
                CGImageSourceCreateWithURL(URL(fileURLWithPath: c) as CFURL, nil).flatMap {
                    CGImageSourceCreateThumbnailAtIndex(
                        $0, 0,
                        [
                            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 320,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                        ] as CFDictionary)
                }
            }
        }
    }
}

// MARK: Ao ligar

struct AoLigarView: View {
    private let m = Nucleo.eu.aoLigar, n = Nucleo.eu
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                T(
                    "Pode desligar sem medo: para voltar, é só ligar de novo aqui.",
                    "Safe to turn off: to bring an item back, turn it on again here.")
            ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
            if m.fase == .varrendo && m.itens.isEmpty {
                Varrendo(texto: T("Lendo o que liga junto…", "Reading what starts with the Mac…"))
            } else {
                List {
                    ForEach([ItemDeInicio.Tipo.itemDeInicio, .agente, .agenteGlobal, .servico, .registrado], id: \.self) { t in
                        let xs = m.itens.filter { $0.tipo == t }
                        if !xs.isEmpty { Section(xs[0].tipoNome.s) { ForEach(xs) { linha($0) } } }
                    }.listRowSeparator(.hidden).listRowBackground(Color.clear)
                }.listStyle(.plain).scrollContentBackground(.hidden).placa(8)
            }
        }.task { if m.fase == .nada { await m.varrer() } }
    }
    private func linha(_ i: ItemDeInicio) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(i.dono ?? i.etiqueta).font(.system(size: 13, weight: .medium))
                Text(i.dono == nil || i.dono == i.etiqueta ? (i.tipo == .registrado ? "" : i.programa) : i.etiqueta).font(
                    .system(size: 11, design: .monospaced)
                ).foregroundStyle(Cor.fraco).lineLimit(1).truncationMode(.middle)
                if let e = m.erros[i.etiqueta] { Text(e.s).font(.system(size: 11)).foregroundStyle(Cor.alerta) }
            }; Spacer()
            if i.orfao {
                Button {
                    if let x = AoLigar.itemParaRemover(i) {
                        n.pedir(
                            Pedido(secao: .aoLigar, titulo: Frase("Remover item órfão", "Remove orphan item"), itens: [x]) { _ in
                                Task { await m.varrer() }
                            })
                    } else {
                        n.secao = .restos
                    }
                } label: {
                    Selo(t: T("Órfão · remover", "Orphan · remove"), cor: Cor.alerta)
                }.buttonStyle(.plain).help(T("O programa não existe mais: ", "The program is gone: ") + i.programa)
            }
            if i.precisaSenha { Selo(t: T("Pede senha", "Needs password")) }
            if m.ocupado == i.id {
                ProgressView().controlSize(.small)
            } else if i.tipo == .registrado {
                Button(T("Abrir Ajustes", "Open Settings")) { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(.link).font(
                    .system(size: 12))
            } else {
                Toggle("", isOn: Binding(get: { i.ligado }, set: { v in Task { await m.mudar(i, v) } })).toggleStyle(.switch).labelsHidden()
                    .controlSize(.small).disabled(m.ocupado != nil).accessibilityLabel(i.etiqueta)
            }
        }.padding(.vertical, 5).contextMenu { Button(T("Mostrar no Finder", "Show in Finder")) { n.mostrarNoFinder(i.arquivo) } }
    }
}

// MARK: Revisão

struct RevisaoView: View {
    @Bindable private var m = Nucleo.eu.revisao; private let n = Nucleo.eu
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $m.modoPrivacidade) {
                Text(T("Manutenção", "Maintenance")).tag(false); Text(T("Privacidade", "Privacy")).tag(true)
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            if m.modoPrivacidade { privacidade } else { manutencao }
        }
    }
    private var manutencao: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                T(
                    "Use quando notar um problema. As tarefas com a chave pedem a sua senha, uma vez para todas.",
                    "Use when you notice a problem. Tasks with the key icon ask for your password, once for all of them.")
            ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Revisao.tarefas) { t in
                        tarefa(t); if t.id != Revisao.tarefas.last?.id { Divider().overlay(Cor.linha) }
                    }
                }
            }.placa(10)
            HStack {
                Text(resumo).font(.system(size: 12.5)).foregroundStyle(Cor.fraco); Spacer()
                Button(T("Rodar a revisão", "Run tune-up")) { Task { await m.rodar() } }.buttonStyle(BotaoForte()).disabled(
                    m.marcadas.isEmpty || m.rodando)
            }.placa(14)
        }
    }
    private var resumo: String {
        let x = Revisao.tarefas.filter { m.marcadas.contains($0.id) }
        if x.isEmpty { return T("Nenhuma tarefa marcada", "No tasks selected") }
        return T("\(x.count) marcadas", "\(x.count) selected")
            + (x.contains(where: \.admin) ? T(" · vai pedir a senha", " · will ask for the password") : "")
    }
    private func tarefa(_ t: Tarefa) -> some View {
        let bloq = Revisao.bloqueio(t)
        return HStack(spacing: 12) {
            Caixa(estado: m.marcadas.contains(t.id)) { if m.marcadas.remove(t.id) == nil { m.marcadas.insert(t.id) } }.disabled(
                bloq != nil || m.rodando)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(t.nome.s).font(.system(size: 13, weight: .semibold))
                    if t.admin {
                        Image(systemName: "key.fill").font(.system(size: 9)).foregroundStyle(Cor.fraco).help(
                            T("Pede senha", "Needs password"))
                    }; if t.semVolta { Selo(t: T("Não tem volta", "Cannot be undone"), cor: Cor.alerta) }
                }; Text(t.descricao.s).font(.system(size: 11.5)).foregroundStyle(Cor.fraco).fixedSize(horizontal: false, vertical: true)
            }; Spacer()
            if let bloq { Selo(t: bloq.s, cor: Cor.alerta) } else { estado(t) }
        }.padding(.vertical, 9)
    }
    @ViewBuilder private func estado(_ t: Tarefa) -> some View {
        switch m.estados[t.id] {
        case nil: Text(t.duracao.s).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
        case .esperando: Text(T("Na fila", "Queued")).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
        case .rodando:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small); Text(T("Rodando", "Running")).font(.system(size: 11.5))
            }
        case .pronta(let x):
            Label(x.isEmpty || t.id != "disco" ? T("Pronto", "Done") : x, systemImage: "checkmark").font(
                .system(size: 12, weight: .semibold)
            ).foregroundStyle(Cor.acento)
        case .falhou(let x):
            VStack(alignment: .trailing, spacing: 2) {
                Text(x.isEmpty ? T("Falhou", "Failed") : x).font(.system(size: 11)).foregroundStyle(Cor.alerta).lineLimit(3)
                    .multilineTextAlignment(.trailing)
                Button(T("Rodar só esta", "Run only this")) { Task { await m.rodar([t.id]) } }.buttonStyle(.link).font(.system(size: 11))
                    .disabled(m.rodando)
            }.frame(maxWidth: 260, alignment: .trailing)
        }
    }
    private var privacidade: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                T(
                    "Escolha o que apagar em cada perfil de navegador. Senhas e favoritos não aparecem aqui porque não podem ser apagados.",
                    "Choose what to clear in each browser profile. Passwords and bookmarks are not listed because they cannot be deleted.")
            ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
            if n.privacidade.fase == .varrendo {
                Varrendo(texto: T("Lendo os navegadores…", "Reading browsers…"))
            } else {
                ListaDeGrupos(sel: n.privacidade).placa(8)
            }
            Rodape(itens: n.privacidade.escolhidos) {
                n.pedir(
                    Pedido(
                        secao: .revisao, titulo: Frase("Privacidade", "Privacy"), itens: n.privacidade.escolhidos,
                        observacao: n.privacidade.escolhidos.contains { $0.id.hasSuffix("#c") }
                            ? Frase(
                                "Sem os cookies, você precisará entrar de novo nos sites.",
                                "Without cookies, you will need to sign in to websites again.") : nil
                    ) { r in n.privacidade.tirar(r.removidos) })
            }
        }.task { if n.privacidade.fase == .nada { await m.varrerPrivacidade() } }
    }
}

// MARK: Discos

struct DiscosView: View {
    private let m = Nucleo.eu.discos, n = Nucleo.eu
    var body: some View {
        ScrollView { VStack(spacing: 14) { ForEach(m.volumes) { cartao($0) } } }.task { await m.varrer() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
                Task { await m.varrer() }
            }.onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
                Task { await m.listar() }
            }
    }
    private func cartao(_ v: Volume) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconeDeArquivo(caminho: v.caminho, lado: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.nome).font(.system(size: 16, weight: .bold))
                    Text("\(v.formato.uppercased()) · \(Fmt.bytes(v.total)), \(Fmt.bytes(v.livre)) " + T("livres", "free")).font(
                        .system(size: 12)
                    ).foregroundStyle(Cor.fraco)
                }; Spacer()
                if v.soOlhar {
                    Selo(t: v.timeMachine ? "Time Machine" : v.rede ? T("Disco de rede", "Network disk") : T("Só leitura", "Read-only"))
                }
                if !v.interno && !v.soOlhar {
                    Button(T("Varrer", "Scan")) { Task { await m.varrer(v) } }.buttonStyle(BotaoForte(cheio: false))
                }
                Button(T("Ver no mapa", "Open in map")) {
                    n.lente.caminho = v.raiz ? NSHomeDirectory() : v.caminho; n.secao = .lente; Task { await n.lente.mapear() }
                }.buttonStyle(BotaoForte(cheio: false))
                if v.ejetavel { Button(T("Ejetar", "Eject")) { Task { await m.ejetar(v) } }.buttonStyle(BotaoForte(cheio: false)) }
            }
            Barra(partes: [(v.total == 0 ? 0 : Double(v.total - v.livre) / Double(v.total), Cor.acento)], altura: 10).accessibilityHidden(
                false
            ).accessibilityLabel(T("Uso do disco", "Disk usage"))
            if let a = m.avisos[v.id] {
                HStack {
                    Label(a.s, systemImage: "exclamationmark.triangle").font(.system(size: 12.5)).foregroundStyle(Cor.alerta)
                    Button(T("Encerrar e ejetar", "Quit and eject")) { Task { await m.encerrarEEjetar(v) } }.buttonStyle(.link)
                }
            }
            if v.interno {
                Text(T("Para limpar o disco interno, use as outras seções.", "To clean the internal disk, use the other sections.")).font(
                    .system(size: 12)
                ).foregroundStyle(Cor.fraco)
            } else if let s = m.selecoes[v.id], !v.soOlhar {
                if s.fase == .varrendo {
                    ProgressView().controlSize(.small)
                } else if s.grupos.isEmpty {
                    Text(T("Sem lixo do Mac neste disco.", "No Mac junk on this disk.")).font(.system(size: 12.5)).foregroundStyle(
                        Cor.fraco)
                } else {
                    ForEach(s.grupos) { g in
                        HStack(spacing: 10) {
                            Caixa(estado: s.estado(g)) { s.alternar(g) }
                            VStack(alignment: .leading) {
                                Text(g.titulo.s).font(.system(size: 13, weight: .medium))
                                Text(g.descricao.s).font(.system(size: 11)).foregroundStyle(Cor.fraco)
                            }; Spacer(); Text(Fmt.itens(g.itens.count)).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
                            Text(Fmt.bytes(g.bytes)).font(.system(size: 13, weight: .bold, design: .rounded)).frame(
                                width: 80, alignment: .trailing)
                        }
                    }
                    HStack {
                        Text(
                            T(
                                "Apaga direto, porque a Lixeira de um disco ocupa o próprio disco.",
                                "Deletes directly, because a disk's Trash takes space on that same disk.")
                        ).font(.system(size: 11.5)).foregroundStyle(Cor.fraco); Spacer()
                        Button(T("Limpar", "Clean")) {
                            n.pedir(
                                Pedido(secao: .discos, titulo: Frase("Limpar \(v.nome)", "Clean \(v.nome)"), itens: s.escolhidos) { r in
                                    s.tirar(r.removidos); Task { await m.listar() }
                                })
                        }.buttonStyle(BotaoForte()).disabled(s.escolhidos.isEmpty)
                    }
                }
            }
        }.placa()
    }
}
