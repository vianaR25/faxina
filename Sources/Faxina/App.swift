import AppKit
import FaxinaCore
import SwiftUI
import UserNotifications

@main struct App: SwiftUI.App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    static let versao = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    init() {
        let a = CommandLine.arguments
        // Para ligar "Abrir ao iniciar sessão" pela linha de comando, depois de instalar.
        if a.contains("--abrir-no-login") {
            Prefs.eu.abreNoLogin = true; print(Prefs.eu.abreNoLogin ? "ligado" : "o macOS pediu confirmação em Itens de Início"); exit(0)
        }
        if Avisos.disponivel { Unico.garantir() }
    }
    var body: some Scene {
        Settings { EmptyView() }.commands {
            CommandGroup(replacing: .appSettings) { Button(T("Ajustes…", "Settings…")) { JanelaAjustes.abrir() }.keyboardShortcut(",") }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appTermination) {
                Button(T("Fechar e deixar na barra de menus", "Close and keep in menu bar")) { Janela.eu.fechar() }.keyboardShortcut("q")
                Button(T("Encerrar o Faxina", "Quit Faxina")) { NSApp.terminate(nil) }.keyboardShortcut(
                    "q", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .help) {
                Button(T("Rever as boas-vindas", "Replay the welcome tour")) {
                    Janela.eu.mostrar(); Nucleo.eu.boasVindas = true
                }
            }
            CommandMenu(T("Ir", "Go")) {
                ForEach(Secao.emOrdem) { c in
                    Button(c.titulo.s) {
                        Janela.eu.mostrar(); Nucleo.eu.secao = c
                    }.keyboardShortcut(c.tecla, modifiers: c.teclas)
                }
                Divider(); Button(T("Varrer de novo", "Scan again")) { Task { await Nucleo.eu.varrerAtual() } }.keyboardShortcut("r")
            }
        }
    }
}

@MainActor final class Janela: NSObject, NSWindowDelegate {
    static let eu = Janela()
    private(set) var w: NSWindow?
    func mostrar() {
        if w == nil {
            let j = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            j.title = "Faxina"; j.titleVisibility = .hidden; j.titlebarAppearsTransparent = true; j.isReleasedWhenClosed = false
            j.minSize = NSSize(width: 980, height: 600)
            j.contentView = NSHostingView(rootView: Principal()); j.delegate = self; j.center(); j.setFrameAutosaveName("principal"); w = j
        }
        NSApp.setActivationPolicy(.regular); Icone.aplicarNoDock(Prefs.eu.cor); NSApp.activate(ignoringOtherApps: true)
        w?.makeKeyAndOrderFront(nil)
    }
    /// Fechar a janela deixa o Faxina só na barra de menus.
    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    func fechar() { NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.closable) }.forEach { $0.performClose(nil) } }
}

@MainActor final class Delegado: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Leitura.preparar()
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--iconset"), a.count > i + 1 { Icone.gravarIconset(a[i + 1]); exit(0) }
        let p = Prefs.eu; p.aplicarTema()
        #if DEBUG
            if let i = a.firstIndex(of: "--demo"), a.count > i + 1 { Captura.demo(a[i + 1]); return }
            if a.contains("--casca") { Captura.casca(); return }
        #endif
        if Avisos.disponivel { UNUserNotificationCenter.current().delegate = Avisos.eu }
        Unico.escutar(); BarraDeMenus.eu.atualizar(); Agendador.eu.comecar(); Nucleo.eu.atualizarDisco()
        let e = NSAppleEventManager.shared().currentAppleEvent
        let noLogin =
            e?.eventID == AEEventID(kAEOpenApplication)
            && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if noLogin { NSApp.setActivationPolicy(.accessory); return }
        Janela.eu.mostrar()
        if p.viuBoasVindas { Task { await Nucleo.eu.varrerInicio() } } else { Nucleo.eu.boasVindas = true }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { Janela.eu.mostrar(); return false }
    func applicationWillTerminate(_ n: Notification) { Acordado.eu.desligar() }
}
