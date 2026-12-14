import AppKit
import FaxinaCore
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI
import UserNotifications

@MainActor enum Permissoes {
    static func abrirAcessoTotal() { abrir("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }
    static func abrirICloud() { abrir("x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings:icloud") }
    static func abrirAutomacao() { abrir("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") }
    static func abrirNotificacoes() { abrir("x-apple.systempreferences:com.apple.Notifications-Settings.extension") }
    private static func abrir(_ s: String) { NSWorkspace.shared.open(URL(string: s)!) }
    /// Nil = o macOS ainda não perguntou.
    static func automacaoDoFinder() -> Bool? {
        var d = AEAddressDesc(); let id = "com.apple.finder"
        guard id.withCString({ AECreateDesc(typeApplicationBundleID, $0, id.utf8.count, &d) }) == noErr else { return nil }
        defer { AEDisposeDesc(&d) }
        switch AEDeterminePermissionToAutomateTarget(&d, typeWildCard, typeWildCard, false) {
        case noErr: return true
        case OSStatus(errAEEventNotPermitted): return false
        default: return nil
        }
    }
}

/// Avisos do macOS. Só funcionam com o app montado (.app), não rodando solto do terminal.
@MainActor final class Avisos: NSObject, UNUserNotificationCenterDelegate {
    static let eu = Avisos()
    static var disponivel: Bool { Bundle.main.bundlePath.hasSuffix(".app") }
    static func pedirPermissao() {
        if disponivel { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }
    static func mandar(_ titulo: String, _ texto: String, secao: Secao) {
        guard disponivel else { return }
        let c = UNMutableNotificationContent(); c.title = titulo; c.body = texto; c.sound = .default; c.userInfo = ["secao": secao.rawValue]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: secao.chave, content: c, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let n = r.notification.request.content.userInfo["secao"] as? Int ?? 0
        await MainActor.run {
            Nucleo.eu.secao = Secao(rawValue: n) ?? .inicio; Janela.eu.mostrar()
        }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async
        -> UNNotificationPresentationOptions
    { [.banner, .sound] }
}

/// Varredura agendada, aviso diário de apps e aviso de disco. Só rodam com o Faxina aberto ou na barra de menus.
@MainActor final class Agendador {
    static let eu = Agendador()
    private var relogio: Timer?; private var ocupado = false
    private var ultimoAvisoDeApps: Date? {
        get { UserDefaults.standard.object(forKey: "avisoApps") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "avisoApps") }
    }
    func comecar() {
        relogio = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in Task { @MainActor in await Agendador.eu.conferir() } }
        relogio?.tolerance = 120
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(60)); await Agendador.eu.conferir()
            }
        }
        c.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { n in
            let p = (n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path
            Task { @MainActor in if let p { await Agendador.eu.discoPlugado(p) } }
        }
        Task {
            try? await Task.sleep(for: .seconds(90)); await conferir()
        }
    }
    func conferir() async {
        guard !ocupado else { return }; ocupado = true; defer { ocupado = false }
        let p = Prefs.eu
        if p.agenda.deveRodar(agora: Date(), ultima: p.ultimaAgendada, ligadaEm: p.agendaLigadaEm), Sensores.bateria().1,
            !ProcessInfo.processInfo.isLowPowerModeEnabled
        {
            p.ultimaAgendada = Date(); await varrer()
        }
        if p.avisarApps, Date().timeIntervalSince(ultimoAvisoDeApps ?? .distantPast) > 86400 {
            ultimoAvisoDeApps = Date(); let u = Nucleo.eu.updates; await u.procurar(); let n = u.visiveis.count
            if n > 0 {
                Avisos.mandar(
                    T("\(n) apps desatualizados", "\(n) outdated apps"), u.visiveis.prefix(4).map(\.app.nome).joined(separator: ", "),
                    secao: .updates)
            }
        }
    }
    func varrer() async {
        let n = Nucleo.eu, p = Prefs.eu
        await n.varrerLixo(); guard n.lixo.fase == .pronto else { return }
        var texto = ""
        if p.agenda.automatica && p.aceitouAutomatica {
            // Só caches que os apps recriam, marcados e fora de uso.
            let itens = n.lixo.grupos.filter(\.automatico).flatMap(\.itens).filter { $0.marcado && !$0.emUso }
            if !itens.isEmpty {
                let f = Faxineiro(n.amb, guarda: n.guarda), d = p.destino, r = await fundo { f.remover(itens, destino: d) }
                _ = p.somar(r, secao: .lixo); n.lixo.tirar(r.removidos); n.atualizarDisco()
                if r.total > 0 {
                    texto =
                        r.naLixeira > 0
                        ? T(
                            "\(Fmt.bytes(r.naLixeira)) de cache foram para a Lixeira. ",
                            "\(Fmt.bytes(r.naLixeira)) of cache went to the Trash. ")
                        : T("\(Fmt.bytes(r.liberados)) de cache saíram. ", "\(Fmt.bytes(r.liberados)) of cache removed. ")
                }
            }
        }
        let t = n.totalDeLixo
        if !texto.isEmpty || t >= p.agenda.minimo {
            Avisos.mandar(
                T("Dá para limpar \(Fmt.bytes(t))", "\(Fmt.bytes(t)) can be cleaned"),
                texto + T("Clique para conferir.", "Click to review."), secao: .inicio)
        }
    }
    private func discoPlugado(_ c: String) async {
        guard Prefs.eu.avisarDisco else { return }
        let b = await fundo { () -> (String, Int64) in
            guard let v = Volume.montados().first(where: { $0.caminho == c }) else { return ("", 0) }
            return (v.nome, Discos.lixo(v).reduce(0) { $0 + $1.bytes })
        }
        if b.1 > 1_000_000 {
            Avisos.mandar(
                T("\(b.0) tem \(Fmt.bytes(b.1)) de lixo", "\(b.0) has \(Fmt.bytes(b.1)) of junk"),
                T("Clique para ver o disco.", "Click to see the disk."), secao: .discos)
        }
    }
}

@MainActor @Observable final class Acordado {
    static let eu = Acordado()
    var ate: Date?; var ligado = false
    @ObservationIgnored private var id: IOPMAssertionID = 0; @ObservationIgnored private var fim: Task<Void, Never>?
    func ligar(minutos: Int?) {
        desligar()
        guard
            IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Faxina: manter a tela acordada" as CFString, &id) == kIOReturnSuccess
        else { return }
        ligado = true
        if let m = minutos {
            ate = Date().addingTimeInterval(Double(m) * 60)
            fim = Task {
                try? await Task.sleep(for: .seconds(m * 60)); if !Task.isCancelled { desligar() }
            }
        }
        BarraDeMenus.eu.atualizar()
    }
    func desligar() {
        if ligado { IOPMAssertionRelease(id) }; fim?.cancel(); fim = nil; ligado = false; ate = nil; BarraDeMenus.eu.atualizar()
    }
}

/// Tela preta ou branca para passar um pano. Segure Esc por 3 segundos para sair.
@MainActor final class TelaLimpa {
    static let eu = TelaLimpa()
    final class Janela: NSWindow { override var canBecomeKey: Bool { true }; override var canBecomeMain: Bool { true } }
    @Observable final class Nivel { var v = 0.0; var dica = true }
    private var janelas: [NSWindow] = [], monitor: Any?, tarefa: Task<Void, Never>?, opcoes: NSApplication.PresentationOptions = [],
        trava: Task<Void, Never>?
    let nivel = Nivel()
    func abrir(branca: Bool) {
        guard janelas.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true); opcoes = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableHideApplication, .disableAppleMenu]
        nivel.v = 0; nivel.dica = true
        for s in NSScreen.screens {
            let j = Janela(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            j.level = .screenSaver; j.isReleasedWhenClosed = false; j.backgroundColor = branca ? .white : .black
            j.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            j.contentView = NSHostingView(rootView: Conteudo(n: nivel, branca: branca)); j.setFrame(s.frame, display: true)
            j.makeKeyAndOrderFront(nil); janelas.append(j)
        }
        NSCursor.hide()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .scrollWheel]) {
            [weak self] e in
            if e.type == .keyDown && e.keyCode == 53 {
                self?.segurar()
            } else if e.type == .keyUp && e.keyCode == 53 {
                self?.soltar()
            } else if e.type == .keyDown {
                self?.nivel.dica = true; self?.sumirDica()
            }
            return nil  // engole tudo: o pano não digita nada
        }
        sumirDica()
        trava = Task {
            try? await Task.sleep(for: .seconds(600)); if !Task.isCancelled { fechar() }
        }  // rede de segurança: nunca fica presa
    }
    private func sumirDica() {
        Task {
            try? await Task.sleep(for: .seconds(5)); if nivel.v == 0 { nivel.dica = false }
        }
    }
    private func segurar() {
        guard tarefa == nil else { return }; nivel.dica = true; let t = Date()
        tarefa = Task {
            while !Task.isCancelled {
                nivel.v = Date().timeIntervalSince(t) / 3; if nivel.v >= 1 { fechar(); return }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }
    private func soltar() { tarefa?.cancel(); tarefa = nil; nivel.v = 0 }
    func fechar() {
        tarefa?.cancel(); tarefa = nil; trava?.cancel(); if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        janelas.forEach { $0.close() }; janelas = []; NSApp.presentationOptions = opcoes; NSCursor.unhide()
    }
    struct Conteudo: View {
        let n: Nivel; let branca: Bool
        var body: some View {
            let c: Color = branca ? .black : .white
            VStack(spacing: 14) {
                if n.dica {
                    Text(T("Para sair, mantenha Esc apertado por 3 segundos", "To leave, keep Esc pressed for 3 seconds")).font(
                        .system(size: 17, weight: .medium))
                    Capsule().fill(c.opacity(0.2)).frame(width: 220, height: 6).overlay(alignment: .leading) {
                        Capsule().fill(c).frame(width: 220 * min(1, n.v))
                    }
                }
            }.foregroundStyle(c.opacity(0.7)).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: barra de menus

@MainActor final class BarraDeMenus: NSObject, NSPopoverDelegate {
    static let eu = BarraDeMenus()
    /// Fica sempre na barra enquanto o Faxina roda. O macOS não deixa arrastar para fora.
    private var item: NSStatusItem?; private let pop = NSPopover()
    var visivel: Bool { item?.isVisible == true }
    func atualizar() {
        guard NSApp != nil else { return }
        if item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            i.autosaveName = "faxina"; i.button?.target = self; i.button?.action = #selector(alternar)
            i.button?.setAccessibilityLabel("Faxina")
            pop.behavior = .transient; pop.delegate = self; item = i
        }
        item?.button?.image = Icone.daBarra(aceso: Acordado.eu.ligado)
        item?.button?.toolTip = Acordado.eu.ligado ? T("Faxina · tela acordada", "Faxina · screen awake") : "Faxina"
    }
    @objc private func alternar() {
        if pop.isShown { pop.performClose(nil); return }
        guard let b = item?.button else { return }
        let h = NSHostingController(rootView: PainelDaBarra()); h.sizingOptions = .preferredContentSize; pop.contentViewController = h  // os números só são medidos com o painel aberto
        pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY); pop.contentViewController?.view.window?.makeKey()
    }
    func fechar() { pop.performClose(nil) }
    func popoverDidClose(_ n: Notification) { pop.contentViewController = nil }
}

struct PainelDaBarra: View {
    private let n = Nucleo.eu, a = Acordado.eu, p = Prefs.eu
    @State private var l = Leituras(); @State private var apps: [UsoDeApp] = []; @State private var s = Sensores()
    @State private var encerrar: UsoDeApp?; @State private var confirmarLimpeza = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Icone.Marca(cor: Cor.acento).frame(width: 18, height: 18); Text("Faxina").font(.system(size: 13, weight: .bold)); Spacer()
                if p.totalLimpo > 0 {
                    Text(T("Já limpo: ", "Cleaned: ") + Fmt.bytes(p.totalLimpo)).font(.system(size: 11)).foregroundStyle(Cor.fraco)
                }
            }
            HStack(spacing: 0) {
                AnelDeUso(nome: "CPU", valor: l.cpu, detalhe: T("\(l.nucleos) núcleos", "\(l.nucleos) cores"))
                AnelDeUso(nome: T("Memória", "Memory"), valor: l.mem, detalhe: Fmt.bytes(l.memUsada))
                AnelDeUso(nome: T("Disco", "Disk"), valor: l.disco, detalhe: Fmt.bytes(l.discoLivre))
            }
            HStack(spacing: 10) {
                info("arrow.down", taxa(l.baixando)); info("arrow.up", taxa(l.subindo)); Spacer()
                if let g = l.gpu { info("cpu", "GPU \(g)%") }
                info("thermometer.medium", l.calorNome.s, l.calorNivel > 2 ? Cor.alerta : Cor.fraco)
                if let b = l.bateria { info(l.carregando ? "battery.100percent.bolt" : "battery.75percent", "\(b)%") }
            }
            Divider()
            Rotulo(T("Usando mais memória", "Using the most memory"))
            VStack(spacing: 5) { ForEach(apps) { x in linhaApp(x) } }
            Divider()
            if confirmarLimpeza {
                HStack {
                    Text(T("Mandar \(Fmt.bytes(marcado)) para a Lixeira?", "Move \(Fmt.bytes(marcado)) to the Trash?")).font(
                        .system(size: 12))
                    Spacer(); Button(T("Não", "No")) { confirmarLimpeza = false }
                    Button(T("Mandar", "Move")) {
                        confirmarLimpeza = false; limpar()
                    }.keyboardShortcut(.defaultAction)
                }
            } else {
                Button {
                    if n.lixo.fase == .pronto && !n.lixo.escolhidos.isEmpty {
                        if p.destino == .definitivo { abrir(.lixo) } else { confirmarLimpeza = true }
                    } else {
                        Task { await n.varrerLixo() }
                    }
                } label: {
                    HStack {
                        if n.lixo.fase == .varrendo { ProgressView().controlSize(.small) }
                        Text(
                            n.lixo.fase == .varrendo
                                ? T("Varrendo…", "Scanning…")
                                : n.lixo.fase == .pronto
                                    ? T("Limpar lixo · \(Fmt.bytes(marcado))", "Clean junk · \(Fmt.bytes(marcado))")
                                    : T("Varrer o lixo", "Scan for junk"))
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(BotaoForte()).disabled(n.lixo.fase == .varrendo)
            }
            HStack(spacing: 8) {
                BotaoSegurar(titulo: T("Esvaziar Lixeira", "Empty Trash")) {
                    Task {
                        if n.lixeira.fase != .pronto { await n.lixeira.ler() }; await n.lixeira.esvaziar(); n.painel = nil
                    }
                }; Spacer(); Button(T("Abrir Faxina", "Open Faxina")) { abrir(nil) }.buttonStyle(BotaoForte(cheio: false))
            }
            HStack(spacing: 8) {
                Menu {
                    if a.ligado { Button(T("Desligar", "Turn off")) { a.desligar() } }
                    ForEach([15, 30, 60, 120, 300], id: \.self) { m in Button(m < 60 ? "\(m) min" : "\(m / 60) h") { a.ligar(minutos: m) }
                    }; Button(T("Até eu desligar", "Until I turn it off")) { a.ligar(minutos: nil) }
                } label: {
                    Label(
                        a.ligado
                            ? (a.ate.map { T("Acordada até ", "Awake until ") + $0.formatted(date: .omitted, time: .shortened) }
                                ?? T("Tela acordada", "Screen awake")) : T("Manter acordada", "Keep awake"),
                        systemImage: a.ligado ? "cup.and.saucer.fill" : "cup.and.saucer")
                }.menuStyle(.button).controlSize(.small)
                Menu {
                    Button(T("Tela preta", "Black screen")) {
                        BarraDeMenus.eu.fechar(); TelaLimpa.eu.abrir(branca: false)
                    }
                    Button(T("Tela branca", "White screen")) {
                        BarraDeMenus.eu.fechar(); TelaLimpa.eu.abrir(branca: true)
                    }
                } label: {
                    Label(T("Limpar a tela", "Clean screen"), systemImage: "display")
                }.menuStyle(.button).controlSize(.small)
            }
            HStack {
                Text(T("Versão ", "Version ") + App.versao).font(.system(size: 10.5)).foregroundStyle(Cor.fraco); Spacer()
                Button(T("Ajustes", "Settings")) {
                    BarraDeMenus.eu.fechar(); JanelaAjustes.abrir()
                }.buttonStyle(.link).font(.system(size: 11))
                Button(T("Encerrar", "Quit")) { NSApp.terminate(nil) }.buttonStyle(.link).font(.system(size: 11))
            }
        }.padding(16).frame(width: 340).background(Cor.placa).foregroundStyle(Cor.texto).tint(Cor.acento)
            .task {
                while !Task.isCancelled {
                    let x = s; let r = await fundo { (x.ler(detalhado: true), Sensores.appsPorMemoria()) }; l = r.0; apps = r.1
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }
    private var marcado: Int64 { n.lixo.escolhidos.filter { !$0.saiDeVez }.reduce(0) { $0 + $1.bytes } }
    private func taxa(_ b: Double) -> String { Fmt.bytes(Int64(b)) + "/s" }
    private func info(_ i: String, _ t: String, _ cor: Color? = nil) -> some View {
        let c = cor ?? Cor.fraco
        return HStack(spacing: 3) {
            Image(systemName: i).font(.system(size: 9)); Text(t).monospacedDigit()
        }.font(.system(size: 11)).foregroundStyle(c).lineLimit(1).fixedSize()
    }
    @ViewBuilder private func linhaApp(_ x: UsoDeApp) -> some View {
        HStack(spacing: 8) {
            if let i = NSRunningApplication(processIdentifier: x.id)?.icon { Image(nsImage: i).resizable().frame(width: 18, height: 18) }
            Text(x.nome).font(.system(size: 12.5)).lineLimit(1); Spacer()
            Text(Fmt.bytes(x.bytes)).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Cor.fraco)
            if encerrar?.id == x.id {
                Button(T("Encerrar mesmo", "Quit now")) {
                    NSRunningApplication(processIdentifier: x.id)?.terminate(); encerrar = nil
                }.controlSize(.small).tint(Cor.erro)
            } else {
                Button(T("Encerrar", "Quit")) { encerrar = x }.controlSize(.small)
            }
        }
    }
    private func abrir(_ c: Secao?) { if let c { n.secao = c }; BarraDeMenus.eu.fechar(); Janela.eu.mostrar() }
    private func limpar() {
        let itens = n.lixo.escolhidos.filter { !$0.saiDeVez }
        Task {
            let f = Faxineiro(n.amb, guarda: n.guarda); let r = await fundo { f.remover(itens, destino: .lixeira) }
            _ = p.somar(r, secao: .lixo); n.lixo.tirar(r.removidos); n.atualizarDisco(); n.lixeira.sujar(); Som.pronto()
        }
    }
}
