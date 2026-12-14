import FaxinaCore
import Foundation

// Só lê e mede: este comando não remove nada.
Leitura.preparar(); Idioma.atual = .pt
setvbuf(stdout, nil, _IOLBF, 0)
let amb = Ambiente.real, guarda = Guarda(amb), args = CommandLine.arguments, qual = args.dropFirst().first ?? "tudo"
func tempo<T>(_ n: String, _ f: () -> T) -> T {
    let t = Date(); let r = f(); print(String(format: "\n== %@ (%.1f s)", n, Date().timeIntervalSince(t))); return r
}
func mostrar(_ i: Item, _ m: String = " ") {
    print(
        "   \(m) \(Fmt.bytes(i.bytes).padding(toLength: 10, withPad: " ", startingAt: 0)) \(i.nome.s)  \(i.detalhe.s)\(i.aviso.map { "  ⚠ " + $0.s } ?? "")\(i.retido.map { "  ✋ " + $0.s } ?? "")"
    )
}
let maximo = args.count > 2 ? Int(args[2]) ?? 12 : 12

print(
    "Acesso Total ao Disco: \(Ambiente.acessoTotal ? "sim" : "não")  ·  Livre: \(Fmt.bytes(Volume.disco.livre)) de \(Fmt.bytes(Volume.disco.total))"
)
if ["tudo", "lixo"].contains(qual) {
    let gs = tempo("Lixo do Sistema") { Lixo.varrer(amb, guarda: guarda) }
    for g in gs where !g.itens.isEmpty || !g.retidos.isEmpty || g.acessoParcial {
        print(
            "\n  \(g.titulo.s): \(Fmt.bytes(g.bytes)) em \(g.itens.count)\(g.contaNoTotal ? "" : "  (para você decidir)")\(g.acessoParcial ? "  [acesso parcial]" : "")"
        )
        g.itens.prefix(maximo).forEach { mostrar($0, $0.marcado ? "✓" : "·") }
        if !g.retidos.isEmpty { print("    retidos: \(g.retidos.count)"); g.retidos.prefix(maximo).forEach { mostrar($0, "×") } }
    }
    let t = gs.filter(\.contaNoTotal)
    print(
        "\n  TOTAL de lixo: \(Fmt.bytes(t.reduce(0) { $0 + $1.bytes })) · marcado: \(Fmt.bytes(t.flatMap(\.itens).filter(\.marcado).reduce(0) { $0 + $1.bytes })) · para decidir: \(Fmt.bytes(gs.filter { !$0.contaNoTotal }.reduce(0) { $0 + $1.bytes }))"
    )
}
if ["tudo", "restos"].contains(qual) {
    let (gs, p) = tempo("Restos de apps") { Restos.varrer(amb, guarda: guarda) }
    print("  \(gs.count) grupos, \(Fmt.bytes(gs.reduce(0) { $0 + $1.bytes }))\(p ? " [acesso parcial]" : "")")
    gs.prefix(maximo).forEach {
        print("   \(Fmt.bytes($0.bytes))  \($0.titulo.s)  (\($0.id)) \($0.itens.count) itens \($0.itens[0].aviso?.s ?? "")")
    }
}
if ["tudo", "lente"].contains(qual) {
    let r = tempo("mapa do disco") { Lente().mapear(args.count > 3 ? args[3] : amb.home) }
    print("  \(Fmt.bytes(r.bytes)) em \(Fmt.numero(r.itens)) itens")
    r.filhos.prefix(maximo).forEach { print("   \(Fmt.bytes($0.bytes))  \($0.nome)") }
}
if ["tudo", "grandes"].contains(qual) {
    let g = tempo("Grandes e Antigos") { Grandes.varrer(amb.home, guarda: guarda) }
    print("  \(g.count) arquivos, \(Fmt.bytes(g.reduce(0) { $0 + $1.bytes }))")
    g.prefix(maximo).forEach { mostrar($0, Fmt.relativo($0.data)) }
}
if ["tudo", "copias"].contains(qual) {
    let c = tempo("Cópias") { Copias.identicos(Copias.pastasPadrao(amb.home), guarda: guarda) }
    print("  \(c.count) grupos, \(Fmt.bytes(c.reduce(0) { $0 + $1.bytes })) repetidos")
    for g in c.prefix(maximo) { mostrar(g.fica, "FICA"); g.copias.forEach { mostrar($0, $0.marcado ? "✓" : "·") } }
}
if ["fotos"].contains(qual) {
    let c = tempo("Fotos parecidas") { Copias.parecidas(Copias.pastasPadrao(amb.home), guarda: guarda) }
    print("  \(c.count) grupos"); for g in c.prefix(maximo) { mostrar(g.fica, "FICA"); g.copias.forEach { mostrar($0) } }
}
if ["tudo", "lixeira"].contains(qual) {
    let l = tempo("Lixeira") { Lixeira.ler(amb) }; print(l.negado ? "  sem acesso" : "  \(Fmt.bytes(l.bytes)) em \(l.itens.count) itens")
}
if ["tudo", "iniciar"].contains(qual) {
    let i = tempo("Ao ligar") { AoLigar.varrer(amb, comItensDeInicio: false) }
    i.forEach {
        print(
            "   \($0.ligado ? "●" : "○") \($0.etiqueta)  [\($0.tipoNome.s)] \($0.dono ?? "?")\($0.orfao ? "  ÓRFÃO → " + $0.programa : "")")
    }
}
if ["apps"].contains(qual) {
    let todos = Apps.instalados(amb)
    for a in todos.filter({ !$0.doSistema && (args.count < 4 || $0.nome.lowercased().contains(args[3].lowercased())) }) {
        let f = Desinstalador.ficha(a, amb: amb, guarda: guarda, todos: todos)
        print(
            "\n  \(a.nome) \(a.versao) \(a.bundleId) \(Fmt.bytes(f.itens.reduce(0) { $0 + $1.bytes }))\(f.aberto ? " ABERTO" : "")\(a.daAppStore ? " MAS" : "")"
        ); f.itens.prefix(maximo).forEach { mostrar($0, $0.marcado ? "✓" : "·") }
    }
}
if ["discos"].contains(qual) {
    for v in Volume.montados() {
        print(
            "  \(v.nome) \(v.caminho) \(v.formato) \(Fmt.bytes(v.livre)) livres de \(Fmt.bytes(v.total)) soOlhar=\(v.soOlhar) interno=\(v.interno)"
        ); Discos.lixo(v).forEach { print("     \($0.titulo.s) \(Fmt.bytes($0.bytes)) \($0.itens.count)") }
    }
}
if ["privacidade"].contains(qual) {
    for g in Privacidade.varrer(amb) {
        print("\n  \(g.titulo.s)\(g.acessoParcial ? " [acesso parcial]" : "")"); (g.itens + g.retidos).forEach { mostrar($0) }
    }
}
if ["sensores"].contains(qual) {
    let s = Sensores(); _ = s.ler(detalhado: true); Thread.sleep(forTimeInterval: 1.5); print(s.ler(detalhado: true))
    Sensores.appsPorMemoria().forEach { print("   \(Fmt.bytes($0.bytes))  \($0.nome)") }
}
if ["updates"].contains(qual) {
    let sem = DispatchSemaphore(value: 0)
    Task {
        let r = await Atualizador.procurar(amb)
        print(
            "  \(r.lista.count) atualizações · \(r.verificados) verificados · Homebrew: \(r.homebrew) · sem fonte: \(r.semFonte.map(\.nome).joined(separator: ", "))"
        )
        r.lista.forEach {
            print(
                "   \($0.app.nome)  \($0.app.versao) → \($0.nova)  \($0.fonte.rawValue)  \($0.instalaSozinho ? "instala" : "abre página")  \($0.pacote?.absoluteString ?? $0.pagina?.absoluteString ?? "")"
            )
        }
        sem.signal()
    }
    sem.wait()
}
if ["nuvem"].contains(qual) {
    let h = NSHomeDirectory(), g = Guarda(Ambiente.real), m = Nuvem.medir(Nuvem.drive(h))
    print(
        "== iCloud: restam \(Nuvem.restante().map(Fmt.bytes) ?? "?") | Drive \(Fmt.bytes(m.nuvem)), no Mac \(Fmt.bytes(m.local)), \(m.arquivos) arquivos, \(m.soLa) só na nuvem | lixeira \(Nuvem.naLixeira(h).count)"
    )
    for x in Nuvem.varrer(h, guarda: g) + Nuvem.baixados(h, guarda: g) {
        print("  \(x.titulo.s) \(Fmt.bytes(x.bytes)) \(x.itens.count) itens, retidos \(x.retidos.count)")
        x.itens.prefix(12).forEach { print("      \(Fmt.bytes($0.bytes))  \($0.nome.s)  [\($0.detalhe.s)] \($0.aviso?.s ?? "")") }
    }
    let no = Nuvem.mapear(Nuvem.drive(h))
    print("  mapa \(Fmt.bytes(no.bytes)):", no.filhos.prefix(6).map { "\($0.nome) \(Fmt.bytes($0.bytes))" })
}
