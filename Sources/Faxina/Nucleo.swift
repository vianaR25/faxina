import AppKit
import FaxinaCore
import SwiftUI

enum Secao: Int, CaseIterable, Identifiable {
    case inicio, lixo, lente, grandes, apps, restos, lixeira, updates, copias, aoLigar, revisao, discos, nuvem
    var id: Int { rawValue }
    var chave: String { "\(self)" }
    /// Nome no menu e título da tela.
    var nome: Frase {
        switch self {
        case .inicio: Frase("Visão geral", "Overview")
        case .lixo: Frase("Arquivos inúteis", "Useless files")
        case .lente: Frase("Mapa do disco", "Disk map")
        case .grandes: Frase("Arquivos grandes", "Large files")
        case .apps: Frase("Desinstalar", "Uninstall")
        case .restos: Frase("Sobras de apps", "App remains")
        case .lixeira: Frase("Lixeira", "Trash")
        case .updates: Frase("Atualizações", "Updates")
        case .copias: Frase("Duplicados", "Duplicates")
        case .aoLigar: Frase("Início automático", "Auto start")
        case .revisao: Frase("Manutenção", "Maintenance")
        case .discos: Frase("Discos externos", "External disks")
        case .nuvem: "iCloud"
        }
    }
    var titulo: Frase { nome }
    static let grupos: [(nome: Frase?, secoes: [Secao])] = [
        (nil, [.inicio]),
        (Frase("Limpar", "Clean"), [.lixo, .restos, .nuvem, .discos, .lixeira]),
        (Frase("Explorar", "Explore"), [.lente, .grandes, .copias]),
        (Frase("Apps", "Apps"), [.apps, .updates, .aoLigar]),
        (Frase("Mac", "Mac"), [.revisao]),
    ]
    /// Na ordem em que aparecem no menu; os atalhos seguem a mesma ordem.
    static let emOrdem = grupos.flatMap(\.secoes)
    var posicao: Int { Self.emOrdem.firstIndex(of: self)! }
    var simbolo: String {
        switch self {
        case .inicio: "gauge.with.dots.needle.33percent"
        case .lixo: "bubbles.and.sparkles"
        case .lente: "chart.pie"
        case .grandes: "doc.zipper"
        case .apps: "xmark.app"
        case .restos: "app.dashed"
        case .lixeira: "trash"
        case .updates: "arrow.down.app"
        case .copias: "square.on.square"
        case .aoLigar: "sunrise"
        case .revisao: "stethoscope"
        case .discos: "externaldrive"
        case .nuvem: "icloud"
        }
    }
    var atalho: String { (posicao < 10 ? "⌘" : "⌥⌘") + "\((posicao + 1) % 10)" }
    var tecla: KeyEquivalent { KeyEquivalent(Character("\((posicao + 1) % 10)")) }
    var teclas: EventModifiers { posicao < 10 ? .command : [.command, .option] }
}

/// Roda fora da thread da tela e fora do conjunto de threads do Swift, porque a varredura bloqueia.
func fundo<T>(_ f: @escaping () -> T) async -> T {
    await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: f()) } }
}

enum Fase: Equatable { case nada, varrendo, pronto }

/// Seção que mostra grupos com itens para marcar (Lixo, Restos, Privacidade, Discos).
@MainActor @Observable final class Selecao {
    var grupos: [Grupo] = []
    var marcados: Set<String> = []
    var abertos: Set<String> = []
    var fase = Fase.nada
    var quando: Date?
    var parcial = false
    @ObservationIgnored var cancelar = Cancelamento()

    func receber(_ gs: [Grupo]) {
        grupos = gs; marcados = Set(gs.flatMap(\.itens).filter(\.marcado).map(\.id)); fase = .pronto; quando = Date()
    }
    func juntar(_ g: Grupo) {
        grupos.removeAll { $0.id == g.id }; grupos.append(g); marcados.formUnion(g.itens.filter(\.marcado).map(\.id))
    }
    var itens: [Item] { grupos.flatMap(\.itens) }
    var escolhidos: [Item] { itens.filter { marcados.contains($0.id) } }
    func alternar(_ i: Item) { if marcados.remove(i.id) == nil { marcados.insert(i.id) } }
    func estado(_ g: Grupo) -> Bool? {
        let n = g.itens.filter { marcados.contains($0.id) }.count; return n == 0 ? false : n == g.itens.count ? true : nil
    }
    func alternar(_ g: Grupo) {
        let ids = g.itens.map(\.id); if estado(g) == true { marcados.subtract(ids) } else { marcados.formUnion(ids) }
    }
    func abrir(_ g: Grupo) { if abertos.remove(g.id) == nil { abertos.insert(g.id) } }
    func tirar(_ ids: [String]) {
        let s = Set(ids); marcados.subtract(s)
        grupos = grupos.map {
            var g = $0; g.itens.removeAll { s.contains($0.id) }; return g
        }.filter { !$0.itens.isEmpty || !$0.retidos.isEmpty || $0.acessoParcial }
    }
}

struct Pedido {
    var secao: Secao
    var titulo: Frase
    var itens: [Item]
    var observacao: Frase?
    /// Textos próprios da seção; sem eles, valem os de Lixeira e disco.
    var texto: Frase?; var botao: Frase?; var resumo: Frase?
    /// Falso quando o que saiu foi da nuvem: não entra no "já limpo neste Mac".
    var contaNoMac = true
    var depois: (Resultado) -> Void = { _ in }
    var bytes: Int64 { itens.reduce(0) { $0 + $1.bytes } }
}
enum Painel {
    case confirmar(Pedido)
    case limpando(Pedido, Int, Frase)
    case pronto(Pedido, Resultado, marco: Int64?)
}

@MainActor @Observable final class Nucleo {
    static let eu = Nucleo()
    let amb = Ambiente.real
    var secao = Secao.inicio
    var painel: Painel?
    var boasVindas = false
    var aviso: Frase?

    let lixo = Selecao(), restos = Selecao(), privacidade = Selecao()
    var discoLivre: Int64 = 0; var discoTotal: Int64 = 0; var tamanhoDosApps: Int64 = 0
    var temAcesso = Ambiente.acessoTotal

    let lente = ModeloLente(), grandes = ModeloGrandes(), apps = ModeloApps(), lixeira = ModeloLixeira(), updates = ModeloUpdates(),
        copias = ModeloCopias(), aoLigar = ModeloAoLigar(), revisao = ModeloRevisao(), discos = ModeloDiscos(), nuvem = ModeloNuvem()

    var guarda: Guarda { Guarda(amb, protegidos: Prefs.eu.protegidos) }
    /// Telas de exemplo: os números não vêm deste Mac.
    var demonstracao = false
    func atualizarDisco() { if !demonstracao { (discoTotal, discoLivre) = Volume.disco } }

    // MARK: varreduras

    var varrendoInicio: Bool { lixo.fase == .varrendo || restos.fase == .varrendo }
    func varrerInicio() async {
        async let a: () = varrerLixo(); async let b: () = varrerRestos()
        _ = await (a, b)
        let amb = amb
        tamanhoDosApps = await fundo { amb.pastasDeApps.reduce(0) { $0 + Medidor.medir($1).bytes } }
    }
    func varrerLixo() async {
        guard lixo.fase != .varrendo else { return }
        lixo.fase = .varrendo; lixo.grupos = []; lixo.marcados = []; lixo.cancelar = Cancelamento(); atualizarDisco()
        temAcesso = Ambiente.acessoTotal
        let amb = amb, g = guarda, c = lixo.cancelar
        let gs = await fundo {
            Lixo.varrer(amb, guarda: g, cancelar: c) { x in
                Task { @MainActor in if self.lixo.fase == .varrendo && !c.cancelado { self.lixo.juntar(x) } }
            }
        }
        if c.cancelado { lixo.fase = .nada; lixo.grupos = []; return }
        lixo.receber(gs.filter { !$0.itens.isEmpty || !$0.retidos.isEmpty || $0.acessoParcial })
    }
    func varrerRestos() async {
        guard restos.fase != .varrendo else { return }
        restos.fase = .varrendo; restos.cancelar = Cancelamento()
        let amb = amb, g = guarda, c = restos.cancelar
        let (gs, p) = await fundo { Restos.varrer(amb, guarda: g, cancelar: c) }
        if c.cancelado { restos.fase = .nada; return }
        restos.parcial = p; restos.receber(gs)
    }
    var totalDeLixo: Int64 { lixo.grupos.filter(\.contaNoTotal).reduce(0) { $0 + $1.bytes } }
    var totalParaDecidir: Int64 { lixo.grupos.filter { !$0.contaNoTotal }.reduce(0) { $0 + $1.bytes } }

    func varrerAtual() async {
        switch secao {
        case .inicio: await varrerInicio()
        case .lixo: await varrerLixo()
        case .restos: await varrerRestos()
        case .lente: await lente.mapear()
        case .grandes: await grandes.varrer()
        case .apps: await apps.listar()
        case .lixeira: await lixeira.ler()
        case .updates: await updates.procurar()
        case .copias: await copias.varrer()
        case .aoLigar: await aoLigar.varrer()
        case .revisao: await revisao.varrerPrivacidade()
        case .discos: await discos.varrer()
        case .nuvem: await nuvem.varrer()
        }
    }

    // MARK: limpar

    func pedir(_ p: Pedido) { guard !p.itens.isEmpty else { return }; Som.clique(); painel = .confirmar(p) }
    func deVez(_ p: Pedido) -> Bool { p.itens.contains { saiDeVez($0) } }
    /// Liberar do Mac nunca apaga, seja qual for o destino escolhido nos Ajustes.
    func saiDeVez(_ i: Item) -> Bool { i.acao != .liberar && (Prefs.eu.destino == .definitivo || i.saiDeVez) }

    func executar(_ p: Pedido) async {
        painel = .limpando(p, 0, p.itens[0].nome)
        let f = Faxineiro(amb, guarda: guarda), destino = Prefs.eu.destino
        let r = await fundo {
            f.remover(p.itens, destino: destino) { i, x in
                Task { @MainActor in if case .limpando = self.painel { self.painel = .limpando(p, i, x.nome) } }
            }
        }
        concluir(p, r)
    }
    func concluir(_ p: Pedido, _ r: Resultado) {
        let marco = p.contaNoMac ? Prefs.eu.somar(r, secao: p.secao) : nil
        p.depois(r); atualizarDisco(); lixeira.sujar(); painel = .pronto(p, r, marco: marco); Som.pronto()
        // O espaço livre do APFS demora alguns segundos para refletir o que saiu.
        Task {
            try? await Task.sleep(for: .seconds(4)); atualizarDisco()
        }
    }
    func proteger(_ i: Item) {
        Prefs.eu.proteger(i.caminho)
        for s in [lixo, restos, privacidade, nuvem.sugestoes, nuvem.baixados] { s.tirar([i.id]) }
        grandes.tirar([i.id]); copias.tirar([i.id]); discos.tirar([i.id])
        aviso = Frase(
            "\(i.nome.pt) está protegido. Para soltar: Ajustes › Protegidos",
            "\(i.nome.en) is protected. To release it: Settings › Protected")
    }
    func mostrarNoFinder(_ c: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: c)]) }
}

// MARK: modelos das seções

@MainActor @Observable final class ModeloLente {
    var raiz: No?; var atual: No?; var parcial: Lente.Parcial?
    var fase = Fase.nada; var caminho = NSHomeDirectory()
    var marcados: [ObjectIdentifier: No] = [:]
    var versao = 0; var duracao: TimeInterval = 0
    /// No iCloud o tamanho é o da nuvem, e o que sai some de todos os aparelhos.
    let nuvem: Bool
    init(nuvem: Bool = false) { self.nuvem = nuvem }
    @ObservationIgnored var cancelar = Cancelamento()

    func mapear() async {
        cancelar.cancelar(); let c = Cancelamento(); cancelar = c
        fase = .varrendo; raiz = nil; atual = nil; marcados = [:]; parcial = nil
        let l = Lente(cancelar: c), alvo = caminho, t = Date(), nuvem = nuvem
        let relogio = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200)); if !Task.isCancelled && !c.cancelado { parcial = l.parcial }
            }
        }
        let r = await fundo { nuvem ? Nuvem.mapear(Nuvem.drive(NSHomeDirectory()), cancelar: c) : l.mapear(alvo) }
        relogio.cancel()
        guard !c.cancelado else { if cancelar === c { fase = .nada }; return }
        raiz = r; atual = r; fase = .pronto; duracao = Date().timeIntervalSince(t)
    }
    func entrar(_ n: No) { if n.pasta && !(n.filhos.isEmpty && n.soltos == 0) { atual = n } }
    func voltar() { if let p = atual?.pai { atual = p } }
    func alternar(_ n: No) { if marcados.removeValue(forKey: n.id) == nil { marcados[n.id] = n } }
    var itens: [Item] {
        // Se a pasta-mãe está marcada, o filho já vai junto.
        marcados.values.filter { n in
            var p = n.pai; while let x = p { if marcados[x.id] != nil { return false }; p = x.pai }; return true
        }
        .map {
            Item(
                nome: Frase($0.nome), detalhe: Frase($0.caminho), caminho: $0.caminho, bytes: $0.bytes, marcado: true,
                contexto: nuvem ? .nuvem : .escolha)
        }.sorted { $0.bytes > $1.bytes }
    }
    func tirar(_ ids: [String]) {
        for n in marcados.values where ids.contains(n.caminho) { n.soltarDoPai() }
        marcados = [:]; versao += 1
    }
}

@MainActor @Observable final class ModeloGrandes {
    enum Idade: Int, CaseIterable {
        case qualquer = 0, tres = 90, seis = 180, ano = 365
        var nome: Frase {
            switch self {
            case .qualquer: Frase("Qualquer idade", "Any age")
            case .tres: Frase("Sem abrir há 3 meses", "Unopened for 3 months")
            case .seis: Frase("Há 6 meses", "6 months")
            case .ano: Frase("Há 1 ano", "1 year")
            }
        }
    }
    enum Ordem: CaseIterable {
        case tamanho, uso, nome
        var nome: Frase {
            switch self {
            case .tamanho: Frase("Maior primeiro", "Largest first")
            case .uso: Frase("Mais esquecido", "Least used")
            case .nome: Frase("Nome", "Name")
            }
        }
    }
    var itens: [Item] = []; var marcados: Set<String> = []; var fase = Fase.nada; var vistos = 0
    var tipo: TipoDeArquivo?; var idade = Idade.qualquer; var ordem = Ordem.tamanho; var raiz = NSHomeDirectory()
    @ObservationIgnored var cancelar = Cancelamento()

    func varrer() async {
        cancelar.cancelar(); let c = Cancelamento(); cancelar = c
        fase = .varrendo; itens = []; marcados = []; vistos = 0
        let g = Nucleo.eu.guarda, r = raiz
        let x = await fundo {
            Grandes.varrer(r, guarda: g, cancelar: c) { n in Task { @MainActor in if self.cancelar === c { self.vistos = n } } }
        }
        guard !c.cancelado else { return }
        itens = x; fase = .pronto
    }
    var visiveis: [Item] {
        let limite = Date().addingTimeInterval(-Double(idade.rawValue) * 86400)
        let f = itens.filter {
            (tipo == nil || TipoDeArquivo.de($0.nome.pt) == tipo) && (idade == .qualquer || ($0.data ?? .distantPast) < limite)
        }
        switch ordem {
        case .tamanho: return f
        case .uso: return f.sorted { ($0.data ?? .distantPast) < ($1.data ?? .distantPast) }
        case .nome: return f.sorted { $0.nome.pt.localizedCaseInsensitiveCompare($1.nome.pt) == .orderedAscending }
        }
    }
    var escolhidos: [Item] { itens.filter { marcados.contains($0.id) } }
    func alternar(_ i: Item) { if marcados.remove(i.id) == nil { marcados.insert(i.id) } }
    func tirar(_ ids: [String]) { itens.removeAll { ids.contains($0.id) }; marcados.subtract(ids) }
}

@MainActor @Observable final class ModeloApps {
    var todos: [AppInstalado] = []; var tamanhos: [String: Int64] = [:]; var fase = Fase.nada; var busca = ""
    var escolhido: String? { didSet { if escolhido != oldValue { Task { await abrir() } } } }
    var ficha: Desinstalador.Ficha?; var marcados: Set<String> = []; var carregando = false

    func listar() async {
        fase = .varrendo; let amb = Nucleo.eu.amb
        todos = await fundo { Apps.instalados(amb).filter { !$0.doSistema && $0.bundleId != "dev.vianar25.faxina" } }
        fase = .pronto
        let cs = todos.map(\.caminho).filter { tamanhos[$0] == nil }
        let ms = await fundo { mapaParalelo(cs) { Medidor.medir($0).bytes } }
        for (c, m) in zip(cs, ms) { tamanhos[c] = m }
        if let e = escolhido, !todos.contains(where: { $0.caminho == e }) { escolhido = nil }
    }
    func abrir() async {
        ficha = nil; marcados = []
        guard let c = escolhido, let a = todos.first(where: { $0.caminho == c }) else { return }
        carregando = true; let amb = Nucleo.eu.amb, g = Nucleo.eu.guarda, t = todos
        let f = await fundo { Desinstalador.ficha(a, amb: amb, guarda: g, todos: t) }
        guard escolhido == c else { return }
        ficha = f; marcados = Set(f.itens.filter(\.marcado).map(\.id)); carregando = false
    }
    var visiveis: [AppInstalado] {
        (busca.isEmpty
            ? todos
            : todos.filter { $0.nome.localizedCaseInsensitiveContains(busca) || $0.bundleId.localizedCaseInsensitiveContains(busca) })
            .sorted { (tamanhos[$0.caminho] ?? 0) > (tamanhos[$1.caminho] ?? 0) }
    }
    var escolhidos: [Item] { ficha?.itens.filter { marcados.contains($0.id) } ?? [] }
    func alternar(_ i: Item) { if marcados.remove(i.id) == nil { marcados.insert(i.id) } }
    func encerrar() async {
        guard let f = ficha else { return }
        for a in NSWorkspace.shared.runningApplications where a.bundleURL?.path == f.app.caminho { a.terminate() }
        try? await Task.sleep(for: .seconds(2)); await abrir()
    }
}

@MainActor @Observable final class ModeloLixeira {
    var estado = Lixeira.Estado(); var fase = Fase.nada; var esvaziando = false
    func sujar() { if fase == .pronto { Task { await ler() } } }
    func ler() async { fase = .varrendo; let a = Nucleo.eu.amb; estado = await fundo { Lixeira.ler(a) }; fase = .pronto }
    func esvaziar() async {
        esvaziando = true; let a = Nucleo.eu.amb, e = estado
        let r = await fundo { Lixeira.esvaziar(a, estado: e) }
        esvaziando = false
        Nucleo.eu.concluir(Pedido(secao: .lixeira, titulo: Frase("Esvaziar a Lixeira", "Empty the Trash"), itens: e.itens), r)
        await ler()
    }
}

@MainActor @Observable final class ModeloUpdates {
    enum Estado: Equatable { case passo(Frase), feito, erro(String) }
    var lista: [Atualizacao] = []; var semFonte: [AppInstalado] = []; var verificados = 0; var fase = Fase.nada; var progresso = (0, 0)
    var homebrew = OrigemHomebrew.rede
    var estados: [String: Estado] = [:]
    var visiveis: [Atualizacao] { lista.filter { Prefs.eu.ignoradas[$0.app.bundleId] != $0.nova } }
    func procurar() async {
        guard fase != .varrendo else { return }
        fase = .varrendo; estados = [:]; progresso = (0, 0); let a = Nucleo.eu.amb
        let r = await Task.detached { await Atualizador.procurar(a) { f, t in Task { @MainActor in self.progresso = (f, t) } } }.value
        lista = r.lista; semFonte = r.semFonte; verificados = r.verificados; homebrew = r.homebrew; fase = .pronto
    }
    func atualizar(_ u: Atualizacao) async {
        guard u.instalaSozinho else { if let p = u.pagina ?? u.pacote { NSWorkspace.shared.open(p) }; return }
        estados[u.id] = .passo(Frase("Começando", "Starting")); let a = Nucleo.eu.amb
        do {
            try await Task.detached {
                try await Atualizador.instalar(u, amb: a) { p in
                    Task { @MainActor in if case .passo = self.estados[u.id] { self.estados[u.id] = .passo(p) } }
                }
            }.value
            estados[u.id] = .feito; Som.pronto()
        } catch { estados[u.id] = .erro(error.localizedDescription) }
    }
    func atualizarTudo() async { for u in visiveis where u.instalaSozinho && estados[u.id] != .feito { await atualizar(u) } }
}

@MainActor @Observable final class ModeloCopias {
    var parecidas = false { didSet { if parecidas != oldValue { conjuntos = []; fase = .nada } } }
    var conjuntos: [Conjunto] = []; var marcados: Set<String> = []; var fase = Fase.nada; var passo: Frase = ""; var tipo: TipoDeArquivo?
    @ObservationIgnored var cancelar = Cancelamento()
    func varrer() async {
        cancelar.cancelar(); let c = Cancelamento(); cancelar = c
        fase = .varrendo; conjuntos = []; marcados = []
        let g = Nucleo.eu.guarda, ps = Prefs.eu.pastasDeCopias, d = Prefs.eu.copiasComDependencias, fotos = parecidas
        let p: (Frase) -> Void = { f in Task { @MainActor in self.passo = f } }
        let r = await fundo {
            fotos
                ? Copias.parecidas(ps, guarda: g, dependencias: d, cancelar: c, progresso: p)
                : Copias.identicos(ps, guarda: g, dependencias: d, cancelar: c, progresso: p)
        }
        guard !c.cancelado else { return }
        conjuntos = r; marcados = Set(r.flatMap(\.copias).filter(\.marcado).map(\.id)); fase = .pronto
    }
    var visiveis: [Conjunto] { tipo == nil ? conjuntos : conjuntos.filter { $0.tipo == tipo } }
    var escolhidos: [Item] { conjuntos.flatMap(\.copias).filter { marcados.contains($0.id) && $0.retido == nil } }
    func alternar(_ i: Item) { if marcados.remove(i.id) == nil { marcados.insert(i.id) } }
    /// Nas fotos parecidas, dá para trocar qual fica.
    func ficarCom(_ i: Item, em c: Conjunto) {
        guard let n = conjuntos.firstIndex(where: { $0.id == c.id }) else { return }
        var x = conjuntos[n]; x.copias.removeAll { $0.id == i.id }; x.copias.insert(x.fica, at: 0); x.fica = i; marcados.remove(i.id)
        conjuntos[n] = x
    }
    func tirar(_ ids: [String]) {
        conjuntos = conjuntos.map {
            var c = $0; c.copias.removeAll { ids.contains($0.id) }; return c
        }.filter { !$0.copias.isEmpty }; marcados.subtract(ids)
    }
}

@MainActor @Observable final class ModeloAoLigar {
    var itens: [ItemDeInicio] = []; var fase = Fase.nada; var ocupado: String?; var erros: [String: Frase] = [:]
    func varrer() async { fase = .varrendo; let a = Nucleo.eu.amb; itens = await fundo { AoLigar.varrer(a) }; fase = .pronto }
    func mudar(_ i: ItemDeInicio, _ ligar: Bool) async {
        ocupado = i.id; let a = Nucleo.eu.amb
        let e = await fundo { AoLigar.mudar(i, ligar: ligar, amb: a) }
        await varrer(); ocupado = nil; erros = [:]
        if let e { erros[i.etiqueta] = e }
    }
}

@MainActor @Observable final class ModeloRevisao {
    var modoPrivacidade = false; var marcadas: Set<String> = []; var estados: [String: EstadoTarefa] = [:]; var rodando = false
    func rodar(_ ids: Set<String>? = nil) async {
        let alvo = ids ?? marcadas; guard !alvo.isEmpty, !rodando else { return }
        rodando = true; for i in alvo { estados[i] = .esperando }
        await fundo { Revisao.rodar(alvo) { i, e in Task { @MainActor in self.estados[i] = e } } }
        rodando = false; Nucleo.eu.atualizarDisco(); Som.pronto()
    }
    func varrerPrivacidade() async {
        let s = Nucleo.eu.privacidade; s.fase = .varrendo; let a = Nucleo.eu.amb
        let g = await fundo { Privacidade.varrer(a) }; s.receber(g); s.abertos = Set(g.map(\.id))
    }
}

@MainActor @Observable final class ModeloDiscos {
    var volumes: [Volume] = []; var selecoes: [String: Selecao] = [:]; var avisos: [String: Frase] = [:]
    func listar() async {
        volumes = await fundo { Volume.montados() }
        selecoes = selecoes.filter { k, _ in volumes.contains { $0.id == k } }
    }
    func varrer() async { await listar(); for v in volumes where !v.interno && !v.soOlhar { await varrer(v) } }
    func varrer(_ v: Volume) async {
        let s = selecoes[v.id] ?? Selecao(); selecoes[v.id] = s; s.fase = .varrendo
        s.receber(await fundo { Discos.lixo(v) })
    }
    func ejetar(_ v: Volume) async { avisos[v.id] = await fundo { Discos.ejetar(v) }; await listar() }
    func encerrarEEjetar(_ v: Volume) async {
        let q = await fundo { Discos.quemUsa(v) }; q.forEach { $0.terminate() }  // como um ⌘Q; nunca à força
        try? await Task.sleep(for: .seconds(3)); await ejetar(v)
    }
    func tirar(_ ids: [String]) { selecoes.values.forEach { $0.tirar(ids) } }
}
