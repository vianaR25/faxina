import AppKit
import FaxinaCore
import SwiftUI

extension NSColor {
    convenience init(hex h: UInt32) {
        self.init(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
    }
}
extension Color {
    /// Claro, escuro.
    init(_ c: UInt32, _ e: UInt32) {
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: e) : NSColor(hex: c) })
    }
}
@MainActor enum Cor {
    static let fundo = Color(0xE9EEEC, 0x0D1211), placa = Color(0xFFFFFF, 0x161D1B), placa2 = Color(0xF3F6F5, 0x1C2522),
        linha = Color(0xD3DBD8, 0x28332F)
    static let texto = Color(0x15201C, 0xEAF1EE), fraco = Color(0x56655F, 0x93A49D), apagado = Color(0xDCE3E0, 0x25302C)
    static let alerta = Color(0xA35A00, 0xFFB14A), erro = Color(0xB3261E, 0xFF7A70)
    static var acento: Color { Prefs.eu.cor.cor }
    /// Texto sobre o acento.
    static let sobre = Color(0xFFFFFF, 0x08110E)
}

struct Placa: ViewModifier {
    @Environment(\.colorSchemeContrast) var contraste
    var margem: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(margem).background(Cor.placa, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(contraste == .increased ? Cor.fraco : Cor.linha))
    }
}
extension View { func placa(_ m: CGFloat = 16) -> some View { modifier(Placa(margem: m)) } }

struct Rotulo: View {
    let t: String; init(_ t: String) { self.t = t }
    var body: some View { Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Cor.fraco) }
}

struct BotaoForte: ButtonStyle {
    @Environment(\.isEnabled) var ativo
    var cheio = true; var perigo = false
    func makeBody(configuration c: Configuration) -> some View {
        let cor = perigo ? Cor.erro : Cor.acento
        c.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(cheio ? Cor.sobre : Cor.texto)
            .background(cheio ? AnyShapeStyle(cor) : AnyShapeStyle(Cor.placa2), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(cheio ? .clear : Cor.linha))
            .opacity(ativo ? (c.isPressed ? 0.75 : 1) : 0.4).contentShape(Rectangle())
    }
}

/// Barra contínua com partes empilhadas.
struct Barra: View {
    var partes: [(Double, Color)]; var altura: CGFloat = 10
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 1.5) {
                ForEach(Array(partes.enumerated()), id: \.offset) { _, p in
                    if p.0 > 0.002 { Rectangle().fill(p.1).frame(width: max(2, g.size.width * min(1, p.0))) }
                }; Spacer(minLength: 0)
            }
            .background(Cor.apagado).clipShape(Capsule())
        }.frame(height: altura).accessibilityHidden(true)
    }
}

/// Anel aberto embaixo, com o número no meio.
struct AnelDeUso: View {
    let nome: String, valor: Double, detalhe: String
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Cor.apagado, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(
                    .degrees(135))
                Circle().trim(from: 0, to: 0.75 * min(1, max(0.01, valor))).stroke(
                    valor > 0.9 ? Cor.alerta : Cor.acento, style: StrokeStyle(lineWidth: 7, lineCap: .round)
                ).rotationEffect(.degrees(135)).animation(.smooth, value: valor)
                Text("\(Int((valor * 100).rounded()))%").font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
            }.frame(width: 74, height: 74)
            Text(nome).font(.system(size: 12, weight: .semibold))
            if !detalhe.isEmpty { Text(detalhe).font(.system(size: 10.5)).foregroundStyle(Cor.fraco).lineLimit(1) }
        }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel(nome).accessibilityValue(
            "\(Int(valor * 100))%. \(detalhe)")
    }
}

struct NumeroGrande: View {
    let bytes: Int64; var tamanho: CGFloat = 76
    var body: some View {
        let p = Fmt.partes(bytes)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(p.0).font(.system(size: tamanho, weight: .heavy, design: .rounded)).monospacedDigit().foregroundStyle(Cor.acento)
                .contentTransition(.numericText())
            Text(p.1).font(.system(size: tamanho * 0.34, weight: .bold, design: .rounded)).foregroundStyle(Cor.fraco)
        }.lineLimit(1).minimumScaleFactor(0.5).accessibilityElement(children: .ignore).accessibilityLabel(Fmt.bytes(bytes))
    }
}

struct Caixa: View {
    let estado: Bool?; let acao: () -> Void
    var body: some View {
        Button(action: acao) {
            Image(systemName: estado == true ? "checkmark.square.fill" : estado == nil ? "minus.square.fill" : "square").font(
                .system(size: 16)
            )
            .foregroundStyle(estado == false ? Cor.fraco : Cor.acento).frame(width: 22, height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(T("Marcar", "Select")).accessibilityValue(
            estado == true ? T("marcado", "selected") : estado == nil ? T("em parte", "partly") : T("desmarcado", "not selected"))
    }
}
struct Selo: View {
    let t: String; var cor: Color = Cor.fraco
    var body: some View {
        Text(t).font(.system(size: 10.5, weight: .medium)).foregroundStyle(cor).padding(.horizontal, 7).padding(.vertical, 2.5).background(
            cor.opacity(0.13), in: Capsule()
        ).lineLimit(1)
    }
}

/// Segure (mouse, Espaço ou Return) até encher. Um clique sem querer não apaga nada.
struct BotaoSegurar: View {
    let titulo: String; var duracao = 1.3; let acao: () -> Void
    @State private var nivel = 0.0; @State private var tarefa: Task<Void, Never>?; @State private var soltou = false
    @State private var confirmar = false
    @FocusState private var foco: Bool
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Cor.placa2)
            GeometryReader { g in Rectangle().fill(Cor.erro.opacity(0.85)).frame(width: g.size.width * nivel) }.clipShape(
                RoundedRectangle(cornerRadius: 10, style: .continuous))
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(
                foco ? Cor.acento : Cor.erro.opacity(0.7), lineWidth: foco ? 2 : 1)
            Text(soltou && nivel == 0 ? T("Segure até encher", "Hold until full") : titulo).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(nivel > 0.55 ? Cor.sobre : Cor.texto).padding(.horizontal, 18)
        }
        .frame(height: 38).fixedSize(horizontal: true, vertical: false).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in comecar() }.onEnded { _ in parar() })
        .focusable().focused($foco).focusEffectDisabled()
        .onKeyPress(keys: [.space, .return], phases: [.down, .repeat, .up]) { k in
            k.phase == .up ? parar() : comecar(); return .handled
        }
        .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel(titulo).accessibilityAction { confirmar = true }
        .confirmationDialog(T("Apagar de vez? Não dá para desfazer.", "Delete for good? This cannot be undone."), isPresented: $confirmar) {
            Button(titulo, role: .destructive, action: acao)
        }
        .onDisappear { tarefa?.cancel() }
    }
    private func comecar() {
        guard tarefa == nil else { return }
        soltou = false; let t0 = Date()
        tarefa = Task { @MainActor in
            while !Task.isCancelled {
                nivel = min(1, Date().timeIntervalSince(t0) / duracao)
                if nivel >= 1 { tarefa = nil; nivel = 0; Som.clique(); acao(); return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
    private func parar() {
        if tarefa != nil { tarefa?.cancel(); tarefa = nil; soltou = true; withAnimation(.easeOut(duration: 0.2)) { nivel = 0 } }
    }
}

struct IconeDeArquivo: View {
    let caminho: String; var lado: CGFloat = 20
    @State private var img: NSImage?
    var body: some View {
        Group { if let img { Image(nsImage: img).resizable() } else { Color.clear } }.frame(width: lado, height: lado).accessibilityHidden(
            true
        )
        .task(id: caminho) { img = NSWorkspace.shared.icon(forFile: caminho) }
    }
}

struct LinhaItem: View {
    let item: Item; let marcado: Bool; var recuo: CGFloat = 0; var icone = false; let alternar: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            if let r = item.retido {
                Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Cor.fraco).frame(width: 22).help(r.s)
            } else {
                Caixa(estado: marcado, acao: alternar)
            }
            if icone { IconeDeArquivo(caminho: item.caminho) }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.nome.s).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if !item.detalhe.s.isEmpty {
                    Text(item.detalhe.s).font(.system(size: 11)).foregroundStyle(Cor.fraco).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            if let r = item.retido { Selo(t: r.s) } else if let a = item.aviso { Selo(t: a.s, cor: Cor.alerta) }
            if let d = item.data {
                Text(Fmt.relativo(d)).font(.system(size: 11)).foregroundStyle(Cor.fraco).frame(width: 96, alignment: .trailing).lineLimit(1)
            }
            Text(Fmt.bytes(item.bytes)).font(.system(size: 12.5, weight: .semibold, design: .rounded)).monospacedDigit().frame(
                width: 78, alignment: .trailing)
        }
        .opacity(item.retido == nil ? 1 : 0.7).padding(.leading, recuo).padding(.vertical, 4).contentShape(Rectangle())
        .contextMenu {
            Button(T("Mostrar no Finder", "Show in Finder")) { Nucleo.eu.mostrarNoFinder(item.caminho) }
            Button(T("Copiar o caminho", "Copy path")) {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.caminho, forType: .string)
            }
            Divider(); Button(T("Proteger (P)", "Protect (P)")) { Nucleo.eu.proteger(item) }
        }
        .accessibilityElement(children: .combine).accessibilityAction(named: T("Marcar ou desmarcar", "Toggle")) {
            if item.retido == nil { alternar() }
        }
    }
}

/// Lista de grupos com teclado: setas andam, Espaço marca, → abre, P protege.
struct ListaDeGrupos: View {
    @Bindable var sel: Selecao
    @State private var foco: String?; @State private var retidosAbertos: Set<String> = []
    private func item(_ id: String?) -> Item? { sel.itens.first { $0.id == id } }
    var body: some View {
        List(selection: $foco) {
            ForEach(sel.grupos) { g in
                cabeca(g).tag("g:" + g.id)
                if sel.abertos.contains(g.id) {
                    ForEach(g.itens) { i in
                        LinhaItem(item: i, marcado: sel.marcados.contains(i.id), recuo: 30) { sel.alternar(i) }.tag(i.id)
                    }
                    if !g.retidos.isEmpty {
                        Button {
                            if retidosAbertos.remove(g.id) == nil { retidosAbertos.insert(g.id) }
                        } label: {
                            Label(
                                T(
                                    "Retidos: \(g.retidos.count) · \(Fmt.bytes(g.retidos.reduce(0) { $0 + $1.bytes }))",
                                    "Kept: \(g.retidos.count) · \(Fmt.bytes(g.retidos.reduce(0) { $0 + $1.bytes }))"),
                                systemImage: retidosAbertos.contains(g.id) ? "chevron.down" : "chevron.right"
                            )
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Cor.fraco)
                        }.buttonStyle(.plain).padding(.leading, 34)
                        if retidosAbertos.contains(g.id) { ForEach(g.retidos) { i in LinhaItem(item: i, marcado: false, recuo: 30) {} } }
                    }
                }
            }.listRowSeparator(.hidden).listRowBackground(Color.clear)
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 30)
        .onKeyPress(.space) {
            agir { i in
                sel.alternar(i)
            } grupo: {
                sel.alternar($0)
            }
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "pP")) { _ in
            agir {
                Nucleo.eu.proteger($0)
            } grupo: { _ in
            }
        }
        .onKeyPress(.rightArrow) {
            agir { _ in
            } grupo: {
                sel.abertos.insert($0.id)
            }
        }
        .onKeyPress(.leftArrow) {
            agir { _ in
            } grupo: {
                sel.abertos.remove($0.id)
            }
        }
    }
    private func agir(_ f: (Item) -> Void, grupo: (Grupo) -> Void) -> KeyPress.Result {
        if let i = item(foco) { f(i); return .handled }
        if let g = sel.grupos.first(where: { "g:" + $0.id == foco }) { grupo(g); return .handled }
        return .ignored
    }
    private func cabeca(_ g: Grupo) -> some View {
        HStack(spacing: 10) {
            if g.itens.isEmpty {
                Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Cor.fraco).frame(width: 22)
            } else {
                Caixa(estado: sel.estado(g)) { sel.alternar(g) }
            }
            Button {
                sel.abrir(g)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(
                        .degrees(sel.abertos.contains(g.id) ? 90 : 0)
                    ).foregroundStyle(Cor.fraco).frame(width: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.titulo.s).font(.system(size: 14, weight: .semibold))
                        if !g.descricao.s.isEmpty { Text(g.descricao.s).font(.system(size: 11.5)).foregroundStyle(Cor.fraco).lineLimit(1) }
                    }
                    Spacer(minLength: 8)
                    if g.acessoParcial {
                        Selo(t: T("Acesso parcial", "Partial access"), cor: Cor.alerta).help(
                            T("Incompleto: falta o Acesso Total ao Disco", "Incomplete: Full Disk Access is missing"))
                    }
                    if !g.contaNoTotal && !g.itens.isEmpty { Selo(t: T("Você decide", "Your call")) }
                    Text(Fmt.itens(g.itens.count)).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
                    Text(Fmt.bytes(g.bytes)).font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit().frame(
                        width: 84, alignment: .trailing)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.vertical, 7)
    }
}

struct Vazio: View {
    let simbolo: String, titulo: String; var texto = ""; var botao: String?; var acao: () -> Void = {}
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: simbolo).font(.system(size: 34, weight: .light)).foregroundStyle(Cor.acento)
            Text(titulo).font(.system(size: 17, weight: .semibold))
            if !texto.isEmpty {
                Text(texto).font(.system(size: 12.5)).foregroundStyle(Cor.fraco).multilineTextAlignment(.center).frame(maxWidth: 420)
            }
            if let botao { Button(botao, action: acao).buttonStyle(BotaoForte()).padding(.top, 6) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct Varrendo: View {
    let texto: String; var parar: (() -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large); Text(texto).font(.system(size: 13)).foregroundStyle(Cor.fraco).monospacedDigit()
            if let parar { Button(T("Parar", "Stop"), action: parar).buttonStyle(BotaoForte(cheio: false)) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Rodapé das seções que limpam: o que está marcado, para onde vai, e o botão.
struct Rodape: View {
    let itens: [Item]; var botao = T("Limpar", "Clean"); var nota: String?; let acao: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Fmt.bytes(itens.reduce(0) { $0 + $1.bytes })).font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("· " + Fmt.itens(itens.count)).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
                }
                Text(destino).font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
            }
            Spacer()
            Button(botao, action: acao).buttonStyle(BotaoForte()).disabled(itens.isEmpty).keyboardShortcut(.return, modifiers: .command)
        }.placa(14)
    }
    private var destino: String {
        if itens.isEmpty { return T("Nada marcado", "Nothing selected") }
        if let nota { return nota }
        if Prefs.eu.destino == .definitivo || itens.allSatisfy(\.saiDeVez) { return T("Sai de vez", "Deleted for good") }
        return itens.contains(where: \.saiDeVez)
            ? T("Vai para a Lixeira; uma parte sai de vez", "Goes to the Trash; part is deleted for good")
            : T("Vai para a Lixeira", "Goes to the Trash")
    }
}
