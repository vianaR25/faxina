import Foundation

/// De qual seção veio o pedido. A guarda decide o que cada uma pode tocar.
public enum Contexto: String, Sendable, Codable {
    case lixo, projeto, correio, restos, app, escolha, lixeira, aoLigar, disco, privacidade, worktree, nuvem
}

public enum Acao: Hashable, Sendable {
    case padrao  // Lixeira (ou de vez, se escolhido nos Ajustes)
    case definitivo  // sai de vez: discos externos e Lixeira
    case finder  // item do administrador: o Finder pede a senha
    case worktree(repo: String)
    case simulador(udid: String)
    case historicoFirefox
    case liberar  // tira só a cópia do Mac; o arquivo continua no iCloud
}

public struct Item: Identifiable, Hashable, Sendable {
    public var id: String
    public var nome: Frase
    public var detalhe: Frase
    public var caminho: String
    public var bytes: Int64
    public var data: Date?
    public var marcado: Bool
    public var emUso = false
    public var aviso: Frase?
    /// Motivo de o item ficar. Com motivo, não dá para marcar.
    public var retido: Frase?
    public var acao: Acao
    public var contexto: Contexto
    /// Caminhos extras que saem junto (ex.: -wal e -shm de um banco).
    public var juntos: [String] = []

    public init(
        nome: Frase, detalhe: Frase = "", caminho: String, bytes: Int64, data: Date? = nil,
        marcado: Bool, emUso: Bool = false, aviso: Frase? = nil, retido: Frase? = nil,
        acao: Acao = .padrao, contexto: Contexto, id: String? = nil, juntos: [String] = []
    ) {
        self.id = id ?? caminho; self.nome = nome; self.detalhe = detalhe; self.caminho = caminho
        self.bytes = bytes; self.data = data; self.marcado = marcado && retido == nil; self.emUso = emUso
        self.aviso = aviso; self.retido = retido; self.acao = acao; self.contexto = contexto; self.juntos = juntos
    }
    public var saiDeVez: Bool {
        switch acao {
        case .definitivo, .worktree, .simulador: return true
        default: return false
        }
    }
}

public struct Grupo: Identifiable, Hashable, Sendable {
    public var id: String
    public var titulo: Frase
    public var descricao: Frase
    public var itens: [Item]
    public var retidos: [Item] = []
    /// Falso para o que só você decide (backups, instaladores…): aparece à parte do total.
    public var contaNoTotal = true
    public var acessoParcial = false
    /// Só caches que os apps recriam: o único tipo que a limpeza automática pode tirar.
    public var automatico = false

    public init(
        id: String, titulo: Frase, descricao: Frase, itens: [Item], retidos: [Item] = [],
        contaNoTotal: Bool = true, acessoParcial: Bool = false, automatico: Bool = false
    ) {
        self.id = id; self.titulo = titulo; self.descricao = descricao
        self.itens = itens.sorted { $0.bytes > $1.bytes }; self.retidos = retidos.sorted { $0.bytes > $1.bytes }
        self.contaNoTotal = contaNoTotal; self.acessoParcial = acessoParcial; self.automatico = automatico
    }
    public var bytes: Int64 { itens.reduce(0) { $0 + $1.bytes } }
}

public final class Cancelamento: @unchecked Sendable {
    private let trava = NSLock(); private var v = false
    public init() {}
    public func cancelar() { trava.lock(); v = true; trava.unlock() }
    public var cancelado: Bool { trava.lock(); defer { trava.unlock() }; return v }
}
