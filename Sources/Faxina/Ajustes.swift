import AppKit
import FaxinaCore
import ServiceManagement
import SwiftUI
import UserNotifications

@MainActor enum JanelaAjustes {
    private static var j: NSWindow?
    static func abrir() {
        if j == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered,
                defer: false)
            w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: AjustesView()); w.center(); j = w
        }
        j?.title = T("Ajustes do Faxina", "Faxina Settings"); NSApp.activate(ignoringOtherApps: true); j?.makeKeyAndOrderFront(nil)
    }
}

struct AjustesView: View {
    @Bindable private var p = Prefs.eu; private let n = Nucleo.eu
    @State private var login = Prefs.eu.abreNoLogin; @State private var acesso = Ambiente.acessoTotal; @State private var finder: Bool?
    @State private var avisos = UNAuthorizationStatus.notDetermined; @State private var pedirAceite = false
    @State private var diagnostico = false
    var body: some View {
        Form {
            Section(T("Aparência", "Appearance")) {
                Picker(T("Idioma", "Language"), selection: $p.idioma) {
                    Text("Português").tag(Idioma.pt); Text("English").tag(Idioma.en)
                }
                Picker(T("Tema", "Theme"), selection: $p.tema) { ForEach(Tema.allCases, id: \.self) { Text($0.nome.s).tag($0) } }
                Picker(T("Cor de destaque", "Accent color"), selection: $p.cor) {
                    ForEach(CorDeDestaque.allCases, id: \.self) { Text($0.nome.s).tag($0) }
                }
                Toggle(T("Sons", "Sounds"), isOn: $p.sons)
            }
            Section(T("Limpeza", "Cleaning")) {
                Picker(T("O que eu limpo", "What I clean"), selection: $p.destino) {
                    Text(T("Vai para a Lixeira", "Goes to the Trash")).tag(Destino.lixeira)
                    Text(T("Sai de vez (segurando o botão)", "Is deleted for good (hold the button)")).tag(Destino.definitivo)
                }
                Toggle(T("Ao desinstalar, tirar o ícone do Dock", "Remove the Dock icon when uninstalling"), isOn: $p.tirarDoDock)
            }
            Section(T("Varredura agendada", "Scheduled scan")) {
                Toggle(T("Varrer em dia marcado", "Scan on a schedule"), isOn: $p.agenda.ligada)
                if p.agenda.ligada {
                    Picker(T("Frequência", "Frequency"), selection: $p.agenda.mensal) {
                        Text(T("Toda semana", "Every week")).tag(false); Text(T("Todo mês", "Every month")).tag(true)
                    }
                    if p.agenda.mensal {
                        Picker(T("Dia do mês", "Day of month"), selection: $p.agenda.diaDoMes) {
                            ForEach(1...28, id: \.self) { Text("\($0)").tag($0) }
                        }
                    } else {
                        Picker(T("Dia da semana", "Weekday"), selection: $p.agenda.diaDaSemana) {
                            ForEach(1...7, id: \.self) { d in Text(dia(d)).tag(d) }
                        }
                    }
                    Picker(T("Período", "Time of day"), selection: $p.agenda.periodo) {
                        ForEach(Agenda.Periodo.allCases, id: \.self) { Text($0.nome.s).tag($0) }
                    }
                    Picker(T("Avisar a partir de", "Notify from"), selection: $p.agenda.minimo) {
                        ForEach([500_000_000, 1_000_000_000, 2_000_000_000, 5_000_000_000, 10_000_000_000] as [Int64], id: \.self) {
                            Text(Fmt.bytes($0)).tag($0)
                        }
                    }
                    Toggle(
                        T("Limpar sozinho o que os apps refazem", "Clean on its own what apps can rebuild"),
                        isOn: Binding(
                            get: { p.agenda.automatica },
                            set: { v in if v && !p.aceitouAutomatica { pedirAceite = true } else { p.agenda.automatica = v } }))
                    if let x = p.agenda.proximo(apos: Date()) { LabeledContent(T("Próxima", "Next"), value: Fmt.data(x)) }
                    if !login {
                        Text(
                            T(
                                "Depende de o Faxina estar aberto. Ligue “Abrir ao iniciar sessão” para garantir.",
                                "Needs Faxina to be open. Turn on “Open at login” to be sure.")
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section(T("Barra de menus e avisos", "Menu bar and notifications")) {
                Toggle(
                    T("Abrir ao iniciar sessão", "Open at login"),
                    isOn: Binding(
                        get: { login },
                        set: {
                            p.abreNoLogin = $0; login = p.abreNoLogin
                        }))
                Toggle(
                    T(
                        "Avisar quando houver apps desatualizados (no máximo 1 vez por dia)",
                        "Notify about outdated apps (at most once a day)"), isOn: $p.avisarApps)
                Toggle(T("Avisar quando um disco com lixo for plugado", "Notify when a disk with junk is plugged in"), isOn: $p.avisarDisco)
            }
            Section(T("Permissões", "Permissions")) {
                permissao(T("Acesso Total ao Disco", "Full Disk Access"), acesso) { Permissoes.abrirAcessoTotal() }
                permissao(T("Automação do Finder", "Finder automation"), finder) { Permissoes.abrirAutomacao() }
                permissao(T("Notificações", "Notifications"), avisos == .notDetermined ? nil : avisos == .authorized) {
                    if avisos == .notDetermined { Avisos.pedirPermissao() } else { Permissoes.abrirNotificacoes() }
                }
                permissao(T("Itens de Início", "Login items"), login) { SMAppService.openSystemSettingsLoginItems() }
            }
            Section(T("Protegidos", "Protected")) {
                if p.protegidos.isEmpty {
                    Text(
                        T(
                            "Nada protegido. Em qualquer lista, aperte P ou use o menu da linha.",
                            "Nothing protected. In any list, press P or use the row menu.")
                    ).foregroundStyle(.secondary)
                }
                ForEach(p.protegidos, id: \.self) { c in
                    HStack {
                        Text(c.replacingOccurrences(of: NSHomeDirectory(), with: "~")).lineLimit(1).truncationMode(.middle); Spacer()
                        Button(T("Soltar", "Release")) { p.protegidos.removeAll { $0 == c } }
                    }
                }
            }
            Section(T("Já limpo neste Mac", "Cleaned on this Mac")) {
                LabeledContent("Total", value: Fmt.bytes(p.totalLimpo))
                ForEach(Secao.allCases.filter { (p.limpos[$0.chave] ?? 0) > 0 }) { c in
                    LabeledContent(c.titulo.s, value: Fmt.bytes(p.limpos[c.chave] ?? 0))
                }
                if let m = Prefs.marcos.first(where: { $0 > p.totalLimpo }) {
                    LabeledContent(T("Próximo marco", "Next milestone"), value: Fmt.bytes(m))
                }
            }
            Section(T("Ajuda", "Help")) {
                Button(T("Ver o diagnóstico", "View diagnostics")) { diagnostico = true }
                Button(T("Rever as boas-vindas", "Replay the welcome tour")) {
                    Janela.eu.mostrar(); n.boasVindas = true
                }
                LabeledContent(T("Versão", "Version"), value: App.versao)
            }
        }
        .formStyle(.grouped).id("\(p.idioma)").frame(minWidth: 560, minHeight: 480).tint(Cor.acento)
        .task {
            while !Task.isCancelled {
                acesso = Ambiente.acessoTotal; n.temAcesso = acesso; finder = Permissoes.automacaoDoFinder(); login = p.abreNoLogin
                if Avisos.disponivel { avisos = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .confirmationDialog(T("Ligar a limpeza automática?", "Turn on automatic cleanup?"), isPresented: $pedirAceite) {
            Button(T("Ligar", "Turn on")) {
                p.aceitouAutomatica = true; p.agenda.automatica = true
            }
        } message: {
            Text(
                T(
                    "Quando a varredura agendada terminar, o que os apps refazem sai sem perguntar, menos o que estiver aberto. Vai para o destino escolhido acima, e você recebe um aviso com o total.",
                    "When the scheduled scan ends, what apps can rebuild is removed without asking, except for anything open. It goes to the destination chosen above, and you get a notification with the total."
                ))
        }
        .sheet(isPresented: $diagnostico) { DiagnosticoView() }
    }
    private func dia(_ d: Int) -> String { var c = Calendar.current; c.locale = p.idioma.locale; return c.weekdaySymbols[d - 1] }
    private func permissao(_ t: String, _ v: Bool?, _ f: @escaping () -> Void) -> some View {
        HStack {
            Circle().fill(v == true ? Cor.acento : v == false ? Cor.alerta : Cor.fraco).frame(width: 8, height: 8); Text(t); Spacer()
            Text(v == true ? T("Liberado", "Granted") : v == false ? T("Desligado", "Off") : T("Ainda não pedido", "Not asked yet"))
                .foregroundStyle(.secondary)
            Button(T("Abrir", "Open"), action: f)
        }.accessibilityElement(children: .combine)
    }
}

struct DiagnosticoView: View {
    @Environment(\.dismiss) private var fechar
    private var texto: String {
        let n = Nucleo.eu, p = Prefs.eu
        var l = [
            "Faxina \(App.versao)", "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Disco: \(Fmt.bytes(n.discoLivre)) livres de \(Fmt.bytes(n.discoTotal))", "Acesso Total ao Disco: \(n.temAcesso)",
            "Git: \(Shell.temGit)", "Destino: \(p.destino.rawValue)", "Agenda: \(p.agenda.ligada), automática: \(p.agenda.automatica)",
            "Protegidos: \(p.protegidos.count)", "Já limpo: \(Fmt.bytes(p.totalLimpo))", "Homebrew: \(n.updates.homebrew)", "",
        ]
        l += n.lixo.grupos.map {
            "\($0.id): \($0.itens.count) itens, \(Fmt.bytes($0.bytes)), retidos \($0.retidos.count)\($0.acessoParcial ? ", acesso parcial" : "")"
        }; return l.joined(separator: "\n")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Diagnóstico", "Diagnostics")).font(.system(size: 17, weight: .bold))
            Text(T("Sem nomes de arquivos nem dados pessoais. Nada é enviado.", "No file names or personal data. Nothing is sent.")).font(
                .system(size: 12)
            ).foregroundStyle(.secondary)
            ScrollView {
                Text(texto).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button(T("Copiar", "Copy")) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(texto, forType: .string)
                }; Spacer(); Button(T("Fechar", "Close")) { fechar() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 480, height: 420)
    }
}

struct BoasVindas: View {
    @State private var passo = 0; @State private var acesso = Ambiente.acessoTotal; @State private var login = Prefs.eu.abreNoLogin
    @Bindable private var p = Prefs.eu; @Environment(\.dismiss) private var fechar
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { i in Capsule().fill(i <= passo ? Cor.acento : Cor.apagado).frame(height: 5) }
            }.accessibilityHidden(true)
            Group {
                switch passo {
                case 0:
                    pagina(
                        T("Faxina no seu Mac", "Clean up your Mac"),
                        T(
                            "Encontre o que ocupa espaço, do cache dos apps ao iCloud. Sem cadastro, e nada sai do computador.",
                            "Find what takes up space, from app caches to iCloud. No sign-up, and nothing leaves your computer.")
                    ) {
                        Picker(T("Idioma", "Language"), selection: $p.idioma) {
                            Text("Português").tag(Idioma.pt); Text("English").tag(Idioma.en)
                        }.fixedSize()
                    }
                case 1:
                    pagina(
                        T("Você decide o que sai", "You decide what goes"),
                        T(
                            "Procurar não altera nada. O que você escolhe vai para a Lixeira, e só é apagado direto se você pedir e segurar o botão. Pastas do macOS, senhas, e-mails, mensagens e fotos são bloqueadas no código.",
                            "Looking changes nothing. What you pick goes to the Trash, and is only deleted directly if you ask for it and hold the button. macOS folders, passwords, email, messages and photos are blocked in the code."
                        )
                    ) { BotaoSegurar(titulo: T("Experimente segurar", "Try holding")) {} }
                case 2:
                    pagina(
                        T("Acesso Total ao Disco", "Full Disk Access"),
                        T(
                            "Sem esta permissão, nenhum app consegue olhar a Lixeira e algumas pastas. Dá para usar sem, mas o resultado fica incompleto. Ligue a chave do Faxina na lista; o sistema vai sugerir reabrir o app.",
                            "Without this permission, no app can look inside the Trash and some folders. You can skip it, but results will be incomplete. Turn on Faxina in the list; the system will suggest reopening the app."
                        )
                    ) {
                        HStack {
                            if acesso {
                                Label(T("Liberado", "Granted"), systemImage: "checkmark.circle.fill").foregroundStyle(Cor.acento)
                            } else {
                                Button(T("Abrir os Ajustes do Sistema", "Open System Settings")) { Permissoes.abrirAcessoTotal() }
                                    .buttonStyle(BotaoForte())
                            }
                        }
                    }
                default:
                    pagina(
                        T("Sempre à mão", "Always at hand"),
                        T(
                            "Um ícone fica sempre lá em cima, com o estado do Mac e atalhos para as tarefas mais comuns.",
                            "An icon always stays up there, with your Mac's status and shortcuts for common tasks.")
                    ) {
                        VStack(alignment: .leading) {
                            Toggle(
                                T("Abrir ao iniciar sessão", "Open at login"),
                                isOn: Binding(
                                    get: { login },
                                    set: {
                                        p.abreNoLogin = $0; login = p.abreNoLogin
                                    }))
                        }
                    }
                }
            }.frame(height: 210, alignment: .top)
            HStack {
                if passo > 0 { Button(T("Voltar", "Back")) { passo -= 1 }.buttonStyle(BotaoForte(cheio: false)) }; Spacer()
                Button(passo < 3 ? T("Continuar", "Continue") : T("Começar", "Start")) {
                    if passo < 3 { passo += 1 } else { p.viuBoasVindas = true; fechar(); Task { await Nucleo.eu.varrerInicio() } }
                }.buttonStyle(BotaoForte()).keyboardShortcut(.defaultAction)
            }
        }.padding(28).frame(width: 520).background(Cor.placa).foregroundStyle(Cor.texto).task {
            while !Task.isCancelled { acesso = Ambiente.acessoTotal; try? await Task.sleep(for: .seconds(1)) }
        }
    }
    private func pagina<V: View>(_ t: String, _ d: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(t).font(.system(size: 24, weight: .bold))
            Text(d).font(.system(size: 13.5)).foregroundStyle(Cor.fraco).fixedSize(horizontal: false, vertical: true); v().padding(.top, 4)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
