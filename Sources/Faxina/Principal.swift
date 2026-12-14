import AppKit
import FaxinaCore
import SwiftUI

struct Principal: View {
    @Bindable var n = Nucleo.eu; @Bindable var p = Prefs.eu
    var body: some View {
        HStack(spacing: 0) {
            Coluna()
            VStack(alignment: .leading, spacing: 14) {
                cabecalho; secao.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.padding(.horizontal, 22).padding(.bottom, 20).padding(.top, 12)
        }
        .background(Cor.fundo).foregroundStyle(Cor.texto).tint(Cor.acento)
        .overlay { if let x = n.painel { PainelDeLimpeza(painel: x) } }
        .overlay(alignment: .bottom) { if let a = n.aviso { Faixa(texto: a.s) } }
        .sheet(isPresented: $n.boasVindas) { BoasVindas() }
        .id("\(p.idioma)\(p.cor)")
        .ignoresSafeArea(.container, edges: .top)
    }
    private var cabecalho: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(n.secao.titulo.s).font(.system(size: 24, weight: .bold)); Spacer()
            if !n.temAcesso && [.inicio, .lixo, .restos, .lixeira].contains(n.secao) {
                Button {
                    Permissoes.abrirAcessoTotal()
                } label: {
                    Label(T("Dar Acesso Total ao Disco", "Grant Full Disk Access"), systemImage: "lock.open")
                }.buttonStyle(BotaoForte(cheio: false))
                    .help(T("Há pastas que o Faxina ainda não consegue ver", "There are folders Faxina cannot see yet"))
            }
            if n.secao != .revisao || n.revisao.modoPrivacidade {
                Button {
                    Task { await n.varrerAtual() }
                } label: {
                    Label(T("Varrer de novo", "Scan again"), systemImage: "arrow.clockwise")
                }.buttonStyle(BotaoForte(cheio: false)).help("⌘R")
            }
        }.padding(.top, 18)
    }
    @ViewBuilder private var secao: some View {
        switch n.secao {
        case .inicio: InicioView()
        case .lixo: LixoView()
        case .lente: LenteView(m: n.lente)
        case .grandes: GrandesView()
        case .apps: AppsView()
        case .restos: RestosView()
        case .lixeira: LixeiraView()
        case .updates: UpdatesView()
        case .copias: CopiasView()
        case .aoLigar: AoLigarView()
        case .revisao: RevisaoView()
        case .discos: DiscosView()
        case .nuvem: NuvemView()
        }
    }
}

struct Coluna: View {
    @Bindable var n = Nucleo.eu
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Icone.Marca(cor: Prefs.eu.cor.cor).frame(width: 22, height: 22); Text("Faxina").font(.system(size: 15, weight: .bold))
            }.padding(.horizontal, 10).padding(.top, 44).padding(.bottom, 10).accessibilityHidden(true)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Secao.grupos, id: \.secoes) { g in
                        if let t = g.nome {
                            Text(t.s).font(.system(size: 11, weight: .medium)).foregroundStyle(Cor.fraco).padding(.horizontal, 10).padding(
                                .top, 12
                            ).padding(.bottom, 2)
                        }
                        ForEach(g.secoes) { c in linha(c) }
                    }
                }
            }
            Spacer(minLength: 6)
            Button {
                n.secao = .discos
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Rotulo(T("Livre no disco", "Free on disk"))
                    Text(Fmt.bytes(n.discoLivre)).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                    Barra(
                        partes: [(n.discoTotal == 0 ? 0 : Double(n.discoTotal - n.discoLivre) / Double(n.discoTotal), Cor.acento)],
                        altura: 6)
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Cor.placa, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button {
                JanelaAjustes.abrir()
            } label: {
                Label(T("Ajustes", "Settings"), systemImage: "gearshape").font(.system(size: 12.5)).foregroundStyle(Cor.fraco).padding(
                    .horizontal, 10
                ).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("⌘,")
        }.padding(.horizontal, 10).padding(.bottom, 12).frame(width: 190).background(Cor.placa2).overlay(alignment: .trailing) {
            Rectangle().fill(Cor.linha).frame(width: 1)
        }
    }
    private func linha(_ c: Secao) -> some View {
        let ativo = n.secao == c
        return Button {
            Som.clique(); n.secao = c
        } label: {
            HStack(spacing: 9) {
                Image(systemName: c.simbolo).font(.system(size: 13, weight: .medium)).frame(width: 18).foregroundStyle(
                    ativo ? Cor.sobre : Cor.acento)
                Text(c.nome.s).font(.system(size: 13, weight: ativo ? .semibold : .regular)).foregroundStyle(ativo ? Cor.sobre : Cor.texto)
                Spacer()
                if ocupado(c) { ProgressView().controlSize(.mini) }
            }.padding(.horizontal, 10).frame(height: 31).background(
                ativo ? AnyShapeStyle(Cor.acento) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            ).contentShape(Rectangle())
        }.buttonStyle(.plain).help(c.titulo.s + "  " + c.atalho).accessibilityLabel(c.titulo.s).accessibilityAddTraits(
            ativo ? .isSelected : [])
    }
    private func ocupado(_ c: Secao) -> Bool {
        switch c {
        case .inicio: n.varrendoInicio
        case .lixo: n.lixo.fase == .varrendo
        case .lente: n.lente.fase == .varrendo
        case .grandes: n.grandes.fase == .varrendo
        case .restos: n.restos.fase == .varrendo
        case .updates: n.updates.fase == .varrendo
        case .copias: n.copias.fase == .varrendo
        case .revisao: n.revisao.rodando
        case .lixeira: n.lixeira.esvaziando
        case .nuvem: n.nuvem.fase == .varrendo || n.nuvem.esvaziando
        default: false
        }
    }
}

struct Faixa: View {
    let texto: String
    var body: some View {
        Text(texto).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 10).background(
            Cor.placa, in: Capsule()
        ).overlay(Capsule().strokeBorder(Cor.acento)).padding(.bottom, 26)
            .task(id: texto) {
                try? await Task.sleep(for: .seconds(4)); Nucleo.eu.aviso = nil
            }
    }
}

struct PainelDeLimpeza: View {
    let painel: Painel; private let n = Nucleo.eu
    var body: some View {
        ZStack {
            Color.black.opacity(0.5).contentShape(Rectangle()).onTapGesture { fechar() }.accessibilityHidden(true)
            conteudo.frame(width: 480).placa(26).shadow(color: .black.opacity(0.35), radius: 30, y: 12)
        }.onExitCommand { fechar() }
    }
    private func fechar() { if case .limpando = painel { return }; n.painel = nil }
    @ViewBuilder private var conteudo: some View {
        switch painel {
        case .confirmar(let p):
            let deVez = n.deVez(p), vez = p.itens.filter { n.saiDeVez($0) }
            VStack(alignment: .leading, spacing: 14) {
                Rotulo(p.titulo.s); NumeroGrande(bytes: p.bytes, tamanho: 54)
                Text(
                    p.texto?.s
                        ?? (deVez && vez.count == p.itens.count
                            ? T(
                                "\(Fmt.itens(p.itens.count)) saem de vez. Não dá para desfazer.",
                                "\(Fmt.itens(p.itens.count)) will be deleted for good. This cannot be undone.")
                            : deVez
                                ? T(
                                    "\(Fmt.itens(p.itens.count)). A maior parte vai para a Lixeira, mas \(vez.count) saem de vez.",
                                    "\(Fmt.itens(p.itens.count)). Most go to the Trash, but \(vez.count) are deleted for good.")
                                : T(
                                    "\(Fmt.itens(p.itens.count)) vão para a Lixeira. O espaço volta quando você esvaziar.",
                                    "\(Fmt.itens(p.itens.count)) go to the Trash. Space comes back when you empty it."))
                ).font(.system(size: 13)).foregroundStyle(Cor.fraco).fixedSize(horizontal: false, vertical: true)
                if let o = p.observacao {
                    Label(o.s, systemImage: "exclamationmark.triangle").font(.system(size: 12.5)).foregroundStyle(Cor.alerta).fixedSize(
                        horizontal: false, vertical: true)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(p.itens.sorted { $0.bytes > $1.bytes }) { i in
                            HStack {
                                Text(i.nome.s).lineLimit(1).truncationMode(.middle)
                                if i.saiDeVez { Selo(t: T("de vez", "for good"), cor: Cor.erro) }; Spacer()
                                Text(Fmt.bytes(i.bytes)).monospacedDigit().foregroundStyle(Cor.fraco)
                            }.font(.system(size: 12))
                        }
                    }
                }.frame(maxHeight: 170).fixedSize(horizontal: false, vertical: p.itens.count < 8).padding(10).background(
                    Cor.placa2, in: RoundedRectangle(cornerRadius: 10))
                HStack {
                    Button(T("Cancelar", "Cancel")) { fechar() }.buttonStyle(BotaoForte(cheio: false)).keyboardShortcut(.cancelAction)
                    Spacer()
                    if deVez {
                        BotaoSegurar(titulo: T("Segure para apagar de vez", "Hold to delete for good")) { Task { await n.executar(p) } }
                    } else {
                        Button(p.botao?.s ?? T("Mandar para a Lixeira", "Move to Trash")) { Task { await n.executar(p) } }.buttonStyle(
                            BotaoForte()
                        ).keyboardShortcut(.defaultAction)
                    }
                }
            }
        case .limpando(let p, let i, let nome):
            VStack(alignment: .leading, spacing: 14) {
                Rotulo(T("Limpando", "Cleaning"))
                Text(T("\(i + 1) de \(p.itens.count)", "\(i + 1) of \(p.itens.count)")).font(
                    .system(size: 34, weight: .heavy, design: .rounded)
                ).monospacedDigit().foregroundStyle(Cor.acento)
                Barra(partes: [(Double(i) / Double(max(1, p.itens.count)), Cor.acento)], altura: 8)
                Text(nome.s).font(.system(size: 12)).foregroundStyle(Cor.fraco).lineLimit(1).truncationMode(.middle)
            }
        case .pronto(let p, let r, let marco):
            VStack(alignment: .leading, spacing: 14) {
                Rotulo(
                    r.removidos.isEmpty && r.total == 0 ? T("Nada saiu", "Nothing was removed") : T("Limpeza concluída", "Cleanup complete")
                ); NumeroGrande(bytes: r.total, tamanho: 54)
                Text(r.total > 0 ? p.resumo?.s ?? resumo(r) : resumo(r)).font(.system(size: 13)).foregroundStyle(Cor.fraco).fixedSize(
                    horizontal: false, vertical: true)
                if let marco {
                    Label(
                        T(
                            "Marco: o Faxina já limpou \(Fmt.bytes(marco)) neste Mac",
                            "Milestone: Faxina has cleaned \(Fmt.bytes(marco)) on this Mac"), systemImage: "trophy"
                    ).font(.system(size: 13, weight: .semibold)).foregroundStyle(Cor.acento)
                }
                if !r.falhas.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(T("Ficaram \(r.falhas.count):", "\(r.falhas.count) stayed:")).font(.system(size: 12, weight: .semibold))
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(r.falhas.enumerated()), id: \.offset) { _, f in
                                    HStack {
                                        Text(f.nome.s).lineLimit(1).truncationMode(.middle); Spacer()
                                        Text(f.motivo.s).foregroundStyle(Cor.alerta).lineLimit(2)
                                    }.font(.system(size: 11.5))
                                }
                            }
                        }.frame(maxHeight: 120)
                    }.padding(10).background(Cor.placa2, in: RoundedRectangle(cornerRadius: 10))
                }
                HStack {
                    Text(T("Já limpo neste Mac: ", "Cleaned on this Mac: ") + Fmt.bytes(Prefs.eu.totalLimpo)).font(.system(size: 11.5))
                        .foregroundStyle(Cor.fraco)
                    Spacer()
                    if r.naLixeira > 0 && ![.lixeira, .nuvem].contains(p.secao) {
                        Button(T("Ver a Lixeira", "Open Trash")) {
                            n.painel = nil; n.secao = .lixeira
                        }.buttonStyle(BotaoForte(cheio: false))
                    }
                    Button(T("Concluir", "Done")) { fechar() }.buttonStyle(BotaoForte()).keyboardShortcut(.defaultAction)
                }
            }
        }
    }
    private func resumo(_ r: Resultado) -> String {
        if r.total == 0 { return T("Nenhum item pôde sair. Veja o motivo de cada um.", "No item could be removed. See why below.") }
        if r.liberados == 0 {
            return T("Está na Lixeira. Esvazie para recuperar o espaço.", "It is in the Trash. Empty it to get the space back.")
        }
        if r.naLixeira == 0 { return T("Saiu de vez: o espaço já está livre.", "Deleted for good: the space is already free.") }
        return T(
            "\(Fmt.bytes(r.liberados)) saíram de vez e \(Fmt.bytes(r.naLixeira)) estão na Lixeira.",
            "\(Fmt.bytes(r.liberados)) deleted for good and \(Fmt.bytes(r.naLixeira)) are in the Trash.")
    }
}
