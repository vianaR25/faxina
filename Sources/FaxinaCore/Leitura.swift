import CScan
import Foundation

public let SF_SO_NA_NUVEM: UInt32 = 0x4000_0000

/// Lista uma pasta. O nome em `cs_entry` só vale dentro do corpo.
@discardableResult
func listar(_ caminho: String, _ corpo: (UnsafePointer<cs_entry>) -> Void) -> Int32 {
    withoutActuallyEscaping(corpo) { f in
        var g = f
        return withUnsafeMutablePointer(to: &g) { p in
            cs_list(
                caminho,
                { ctx, e in
                    ctx!.assumingMemoryBound(to: ((UnsafePointer<cs_entry>) -> Void).self).pointee(e!)
                }, p)
        }
    }
}

public struct Filho: Sendable {
    public let nome: String, caminho: String
    public let pasta: Bool, link: Bool, montagem: Bool
    public let bytes: Int64, logico: Int64, mtime: Int64, atime: Int64
    public let flags: UInt32, nlink: UInt32, fileid: UInt64
    public var oculto: Bool { nome.hasPrefix(".") || flags & UInt32(UF_HIDDEN) != 0 }
    public var soNaNuvem: Bool { flags & SF_SO_NA_NUVEM != 0 }
}

public enum Leitura {
    /// Chame uma vez ao abrir: medir nunca pode baixar o que só está no iCloud.
    public static func preparar() { _ = cs_no_materialize() }

    public static func filhos(_ pasta: String) -> (itens: [Filho], erro: Int32) {
        var r: [Filho] = []
        let base = pasta.hasSuffix("/") ? pasta : pasta + "/"
        let erro = listar(pasta) { e in
            let x = e.pointee, n = String(cString: x.name)
            r.append(
                Filho(
                    nome: n, caminho: base + n, pasta: x.type == UInt8(CS_PASTA), link: x.type == UInt8(CS_LINK),
                    montagem: x.is_mount != 0, bytes: x.alloc, logico: x.logical, mtime: x.mtime, atime: x.atime,
                    flags: x.flags, nlink: x.nlink, fileid: x.fileid))
        }
        return (r, erro)
    }
    public static func negado(_ erro: Int32) -> Bool { erro == EPERM || erro == EACCES }

    public static func existe(_ c: String) -> Bool { var s = stat(); return lstat(c, &s) == 0 }
    public static func ehPasta(_ c: String) -> Bool { var s = stat(); return lstat(c, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR }
    public static func mtime(_ c: String) -> Date? {
        var s = stat(); return lstat(c, &s) == 0 ? Date(timeIntervalSince1970: TimeInterval(s.st_mtimespec.tv_sec)) : nil
    }
    public static func donoRoot(_ c: String) -> Bool { var s = stat(); return lstat(c, &s) == 0 && s.st_uid == 0 }
}

public struct Medida: Sendable {
    public var bytes: Int64 = 0, itens = 0, negados = 0
    public var recente: Int64 = 0
}

public enum Medidor {
    /// Soma o que o caminho ocupa no disco, sem seguir links nem atravessar volumes.
    /// Um arquivo com vários nomes (hard link) só conta se todos os nomes estiverem aqui dentro:
    /// senão, apagar não libera nada.
    public static func medir(_ caminho: String, cancelar: Cancelamento? = nil) -> Medida {
        var m = Medida(), s = stat()
        guard lstat(caminho, &s) == 0 else { return m }
        m.recente = Int64(s.st_mtimespec.tv_sec); m.itens = 1
        guard s.st_mode & S_IFMT == S_IFDIR else {
            if s.st_nlink <= 1 { m.bytes = Int64(s.st_blocks) * 512 }
            return m
        }
        var pilha = [caminho]
        var links: [UInt64: (vistos: UInt32, total: UInt32, bytes: Int64)] = [:]
        while let p = pilha.popLast() {
            if cancelar?.cancelado == true { break }
            let erro = listar(p) { e in
                let x = e.pointee
                m.itens += 1
                if x.mtime > m.recente { m.recente = x.mtime }
                if x.type == UInt8(CS_PASTA) {
                    if x.is_mount == 0 && x.flags & SF_SO_NA_NUVEM == 0 { pilha.append(p + "/" + String(cString: x.name)) }
                } else if x.nlink > 1 {
                    links[x.fileid, default: (0, x.nlink, x.alloc)].vistos += 1
                } else {
                    m.bytes += x.alloc
                }
            }
            if Leitura.negado(erro) { m.negados += 1 }
        }
        for l in links.values where l.vistos >= l.total { m.bytes += l.bytes }
        return m
    }
}

public func mapaParalelo<A, B>(_ xs: [A], _ f: @escaping (A) -> B) -> [B] {
    if xs.isEmpty { return [] }
    var r = [B?](repeating: nil, count: xs.count)
    let trava = NSLock()
    DispatchQueue.concurrentPerform(iterations: xs.count) { i in
        let v = f(xs[i])
        trava.lock(); r[i] = v; trava.unlock()
    }
    return r.map { $0! }
}
