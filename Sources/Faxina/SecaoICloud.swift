import AppKit
import FaxinaCore
import SwiftUI

// MARK: 12 iCloud

@MainActor @Observable final class ModeloNuvem {
    enum Aba: CaseIterable {
        case sugestoes, pastas, liberar
        var nome: Frase {
            switch self {
            case .sugestoes: Frase("Sugestões", "Suggestions")
            case .pastas: Frase("Por pasta", "By folder")
            case .liberar: Frase("Liberar no Mac", "Free up this Mac")
            }
        }
    }
    var aba = Aba.sugestoes; var fase = Fase.nada; var existe = true
    var resta: Int64?; var uso = Nuvem.Medida(); var lixeira: [Item] = []; var esvaziando = false
    let sugestoes = Selecao(), baixados = Selecao(), mapa = ModeloLente(nuvem: true)
    var quaseCheia: Bool { (resta ?? .max) < 200_000_000 }
    var naLixeira: Int64 { lixeira.reduce(0) { $0 + $1.bytes } }

    func varrer() async {
        guard fase != .varrendo else { return }
        fase = .varrendo; let h = NSHomeDirectory(), g = Nucleo.eu.guarda
        existe = Nuvem.existe(h); guard existe else { fase = .pronto; return }
        await medir()
        let s = await fundo { Nuvem.varrer(h, guarda: g) }, b = await fundo { Nuvem.baixados(h, guarda: g) }
        sugestoes.receber(s); sugestoes.abertos = Set(s.map(\.id)); baixados.receber(b); baixados.abertos = Set(b.map(\.id)); fase = .pronto
        if mapa.fase != .nada { await mapa.mapear() }
    }
    func medir() async {
        let h = NSHomeDirectory(); let r = await fundo { (Nuvem.restante(), Nuvem.medir(Nuvem.drive(h)), Nuvem.naLixeira(h)) }
        resta = r.0; uso = r.1; lixeira = r.2
    }
    /// O que saiu some das três abas, e a cota é lida de novo depois que o iCloud registra a mudança.
    func depois(_ r: Resultado) {
        sugestoes.tirar(r.removidos); mapa.tirar(r.removidos)
        let h = NSHomeDirectory(), g = Nucleo.eu.guarda
        Task {
            await medir(); let b = await fundo { Nuvem.baixados(h, guarda: g) }; baixados.receber(b); baixados.abertos = Set(b.map(\.id))
            if mapa.fase != .nada { await mapa.mapear() }; try? await Task.sleep(for: .seconds(8)); await medir()
        }
    }
    func esvaziar() async {
        esvaziando = true; let n = Nucleo.eu, a = n.amb, g = n.guarda, x = lixeira
        let r = await fundo { Nuvem.esvaziar(a, guarda: g, itens: x) }
        esvaziando = false
        n.concluir(
            Pedido(
                secao: .nuvem, titulo: Frase("Esvaziar a Lixeira do iCloud", "Empty the iCloud Trash"), itens: x,
                resumo: Frase(
                    "Saiu do iCloud. A cota pode levar alguns minutos para atualizar.",
                    "Removed from iCloud. The quota may take a few minutes to update."), contaNoMac: false), r)
        depois(r)
    }
    func apagar(_ itens: [Item]) {
        Nucleo.eu.pedir(
            Pedido(
                secao: .nuvem, titulo: Frase("Apagar do iCloud", "Delete from iCloud"), itens: itens,
                observacao: Frase(
                    "Somem do iPhone, do iPad e de qualquer outro aparelho com a sua conta.",
                    "They disappear from your iPhone, iPad and any other device signed in to your account."),
                resumo: Prefs.eu.destino == .definitivo
                    ? Frase(
                        "Saiu do iCloud. A cota pode levar alguns minutos para atualizar.",
                        "Removed from iCloud. The quota may take a few minutes to update.")
                    : Frase(
                        "Está na Lixeira e ainda conta na sua conta. Esvazie no alto desta tela para recuperar o espaço.",
                        "It is in the Trash and still counts toward your account. Empty it at the top of this screen to get the space back."
                    ), contaNoMac: false
            ) { r in self.depois(r) })
    }
    func liberar() {
        Nucleo.eu.pedir(
            Pedido(
                secao: .nuvem, titulo: Frase("Liberar no Mac", "Free up this Mac"), itens: baixados.escolhidos,
                texto: Frase(
                    "Só a cópia deste Mac sai. Os arquivos continuam no iCloud e baixam de novo quando você abrir. Sem internet, eles não abrem.",
                    "Only the copy on this Mac is removed. The files stay in iCloud and download again when you open them. Without internet, they will not open."
                ),
                botao: Frase("Liberar", "Free up"),
                resumo: Frase(
                    "O espaço já está livre no Mac, e os arquivos continuam no iCloud.",
                    "The space is free on this Mac, and the files are still in iCloud.")
            ) { r in self.depois(r) })
    }
}

struct NuvemView: View {
    @Bindable private var m = Nucleo.eu.nuvem; private let n = Nucleo.eu
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !m.existe {
                Vazio(
                    simbolo: "icloud.slash", titulo: T("O iCloud Drive está desligado neste Mac", "iCloud Drive is off on this Mac"),
                    botao: T("Abrir os Ajustes do iCloud", "Open iCloud Settings")
                ) { Permissoes.abrirICloud() }
            } else {
                topo
                Picker("", selection: $m.aba) { ForEach(ModeloNuvem.Aba.allCases, id: \.self) { Text($0.nome.s).tag($0) } }.pickerStyle(
                    .segmented
                ).labelsHidden().fixedSize()
                switch m.aba {
                case .sugestoes: sugestoes
                case .pastas: LenteView(m: m.mapa)
                case .liberar: liberar
                }
            }
        }.task { if m.fase == .nada { await m.varrer() } }
    }
    private var topo: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Rotulo(T("Resta na sua conta", "Left in your account"))
                Text(m.resta.map(Fmt.bytes) ?? "–").font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(m.quaseCheia && m.resta != nil ? Cor.alerta : Cor.acento)
                Text(
                    T(
                        "iCloud Drive: \(Fmt.bytes(m.uso.nuvem)) na nuvem, \(Fmt.bytes(m.uso.local)) neste Mac",
                        "iCloud Drive: \(Fmt.bytes(m.uso.nuvem)) in the cloud, \(Fmt.bytes(m.uso.local)) on this Mac")
                ).font(.system(size: 12)).foregroundStyle(Cor.fraco).fixedSize(horizontal: false, vertical: true)
                if !m.lixeira.isEmpty {
                    HStack(spacing: 10) {
                        if m.esvaziando {
                            ProgressView().controlSize(.small)
                        } else {
                            BotaoSegurar(
                                titulo: T(
                                    "Esvaziar Lixeira do iCloud · \(Fmt.bytes(m.naLixeira))",
                                    "Empty iCloud Trash · \(Fmt.bytes(m.naLixeira))")
                            ) { Task { await m.esvaziar() } }
                        }
                    }.padding(.top, 4)
                }
            }.frame(width: 300, alignment: .leading)
            Rectangle().fill(Cor.linha).frame(width: 1)
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    T(
                        "O resto da conta está fora do alcance de qualquer limpador",
                        "The rest of your account is out of reach for any cleaner")
                ).font(.system(size: 13, weight: .semibold))
                Text(
                    T(
                        "Fotos, backups do iPhone, Mensagens e Mail também gastam o iCloud, e só saem pelos Ajustes da Apple. Em geral, é lá que está o grosso.",
                        "Photos, iPhone backups, Messages and Mail also use iCloud, and can only be removed in Apple's Settings. That is usually where most of it is."
                    )
                ).font(.system(size: 12)).foregroundStyle(Cor.fraco).fixedSize(horizontal: false, vertical: true)
                if m.quaseCheia && m.resta != nil {
                    Label(
                        T(
                            "Com a conta cheia, foto apagada some na hora, sem os 30 dias para recuperar. Guarde uma cópia antes.",
                            "When the account is full, deleted photos are gone immediately, without the 30-day recovery. Keep a copy first."
                        ), systemImage: "exclamationmark.triangle"
                    ).font(.system(size: 12)).foregroundStyle(Cor.alerta).fixedSize(horizontal: false, vertical: true)
                }
                Button(T("Gerenciar armazenamento", "Manage storage")) { Permissoes.abrirICloud() }.buttonStyle(BotaoForte(cheio: false))
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.fixedSize(horizontal: false, vertical: true).placa(16)
    }
    @ViewBuilder private var sugestoes: some View {
        if m.fase == .varrendo && m.sugestoes.grupos.isEmpty {
            Varrendo(texto: T("Lendo o iCloud Drive, sem baixar nada…", "Reading iCloud Drive, downloading nothing…"))
        } else if m.sugestoes.grupos.isEmpty {
            Vazio(
                simbolo: "checkmark.icloud", titulo: T("Nenhuma sugestão no iCloud Drive", "No suggestions in iCloud Drive"),
                texto: T("Em “Por pasta” dá para escolher qualquer arquivo.", "Use “By folder” to pick any file."))
        } else {
            ListaDeGrupos(sel: m.sugestoes).placa(8)
        }
        Rodape(itens: m.sugestoes.escolhidos, botao: T("Apagar do iCloud", "Delete from iCloud")) { m.apagar(m.sugestoes.escolhidos) }
    }
    @ViewBuilder private var liberar: some View {
        Text(
            T(
                "Para ganhar espaço no Mac sem apagar nada da nuvem. Isto não libera a sua conta do iCloud.",
                "To gain space on this Mac without deleting anything from the cloud. This does not free up your iCloud account.")
        ).font(.system(size: 12.5)).foregroundStyle(Cor.fraco)
        if m.fase == .varrendo && m.baixados.grupos.isEmpty {
            Varrendo(texto: T("Medindo o que está baixado…", "Measuring what is downloaded…"))
        } else if m.baixados.grupos.isEmpty {
            Vazio(
                simbolo: "checkmark.icloud",
                titulo: T("Nada do iCloud está ocupando o Mac", "Nothing from iCloud is taking space on this Mac"))
        } else {
            ListaDeGrupos(sel: m.baixados).placa(8)
        }
        Rodape(
            itens: m.baixados.escolhidos, botao: T("Liberar no Mac", "Free up this Mac"), nota: T("Continua no iCloud", "Stays in iCloud")
        ) { m.liberar() }
    }
}
