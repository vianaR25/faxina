import CryptoKit
import CScan
import Foundation
import ImageIO

public struct Conjunto: Identifiable, Sendable {
    public var id: String
    public var fica: Item
    public var copias: [Item]
    public var bytes: Int64 { copias.reduce(0) { $0 + $1.bytes } }
    public var tipo: TipoDeArquivo { TipoDeArquivo.de(fica.nome.pt) }
}

public enum Copias {
    public static let minimo: Int64 = 1_000_000
    static let dependencias: Set<String> = [
        "node_modules", "pods", "venv", ".venv", "site-packages", "vendor", "bower_components", ".gradle", "carthage", "target", "dist",
        "build",
    ]
    public static func pastasPadrao(_ home: String) -> [String] { ["Downloads", "Documents", "Desktop"].map { home + "/" + $0 } }

    static func arquivos(
        _ pastas: [String], minimo: Int64, dependencias inclui: Bool, cancelar: Cancelamento?, filtro: (Filho) -> Bool = { _ in true }
    ) -> [Filho] {
        var r: [Filho] = [], vistos = Set<UInt64>(), pilha = pastas, abertas = Set<String>()
        while let p = pilha.popLast() {
            if cancelar?.cancelado == true { break }
            guard abertas.insert(p).inserted else { continue }
            let fs = Leitura.filhos(p).itens
            // Pasta de bibliotecas do Python: repete arquivos de propósito, como o node_modules.
            if !inclui && fs.contains(where: { $0.nome.hasSuffix(".dist-info") }) { continue }
            for f in fs where !f.link && !f.oculto && !f.montagem && !f.soNaNuvem {
                let ext = (f.nome as NSString).pathExtension.lowercased()
                if f.pasta {
                    if ext == "app" || Grandes.pacotes.contains(ext) || f.caminho == NSHomeDirectory() + "/Library" { continue }
                    if !inclui && dependencias.contains(f.nome.lowercased()) { continue }
                    pilha.append(f.caminho)
                } else if f.logico >= minimo, filtro(f) {
                    if f.nlink > 1, !vistos.insert(f.fileid).inserted { continue }  // hard link: o mesmo arquivo
                    r.append(f)
                }
            }
        }
        return r
    }

    static func hash(_ c: String, limite: Int? = nil, cancelar: Cancelamento?) -> Data? {
        let fd = open(c, O_RDONLY | O_NOFOLLOW); guard fd >= 0 else { return nil }
        defer { close(fd) }
        _ = fcntl(fd, F_NOCACHE, 1)
        var h = SHA256(), buf = [UInt8](repeating: 0, count: min(limite ?? 1 << 20, 1 << 20)), lido = 0
        while true {
            if cancelar?.cancelado == true { return nil }
            let n = read(fd, &buf, buf.count)
            if n < 0 { return nil }
            if n == 0 { break }
            h.update(data: buf[0..<n]); lido += n
            if let limite, lido >= limite { break }
        }
        return Data(h.finalize())
    }

    /// Tamanho → primeiros 64 KB → arquivo inteiro (SHA-256). Só é cópia o que é igual até o último byte.
    public static func identicos(
        _ pastas: [String], guarda: Guarda, minimo: Int64 = Copias.minimo, dependencias: Bool = false, cancelar: Cancelamento? = nil,
        progresso: @escaping (Frase) -> Void = { _ in }
    ) -> [Conjunto] {
        progresso(Frase("Listando arquivos", "Listing files"))
        let fs = arquivos(pastas, minimo: minimo, dependencias: dependencias, cancelar: cancelar)
        func reagrupar(_ gs: [[Filho]], _ limite: Int?) -> [[Filho]] {
            let todos = gs.enumerated().flatMap { i, g in g.map { (i, $0) } }
            let hs = mapaParalelo(todos) { hash($0.1.caminho, limite: limite, cancelar: cancelar) }
            var d: [String: [Filho]] = [:]
            for ((i, f), h) in zip(todos, hs) { if let h { d["\(i)-" + h.base64EncodedString(), default: []].append(f) } }
            return d.values.filter { $0.count > 1 }
        }
        let porTamanho = Dictionary(grouping: fs, by: \.logico).values.filter { $0.count > 1 }.map { Array($0) }
        progresso(Frase("Comparando o começo de cada arquivo", "Comparing the start of each file"))
        let candidatos = reagrupar(porTamanho, 65536)
        progresso(Frase("Conferindo o conteúdo inteiro", "Checking full contents"))
        let iguais = reagrupar(candidatos, nil)
        return iguais.compactMap { g in montar(g, ordem: quemFica(g), guarda: guarda, marcar: true) }.sorted { $0.bytes > $1.bytes }
    }

    /// Fica a mais antiga; no empate, a de caminho mais curto e sem cara de cópia.
    static func quemFica(_ g: [Filho]) -> [Filho] {
        func copia(_ n: String) -> Bool {
            n.range(
                of: #"^(Cópia de|Copy of) |( \(\d+\)|[ -]\d{1,2}| copy| cópia|copia)(\.[^.]+)?$"#,
                options: [.regularExpression, .caseInsensitive]) != nil
        }
        return g.sorted { a, b in
            if copia(a.nome) != copia(b.nome) { return !copia(a.nome) }
            if a.mtime != b.mtime { return a.mtime < b.mtime }
            return a.caminho.count < b.caminho.count
        }
    }

    static func montar(_ g: [Filho], ordem: [Filho], guarda: Guarda, marcar: Bool, detalhes: [String: String] = [:]) -> Conjunto? {
        let clones = g.map { cs_clone_id($0.caminho) }
        let idFica = cs_clone_id(ordem[0].caminho)
        let temClone = clones.filter { $0 != 0 && $0 == idFica }.count > 1
        let itens = ordem.enumerated().map { i, f -> Item in
            var motivo: Frase?
            if i > 0, case .recusa(let m) = guarda.avaliar(f.caminho, .escolha) { motivo = m }
            let clone = i > 0 && temClone && cs_clone_id(f.caminho) == idFica
            let pasta = (f.caminho as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            return Item(
                nome: Frase(f.nome), detalhe: Frase(pasta + (detalhes[f.caminho].map { " · " + $0 } ?? "")), caminho: f.caminho,
                bytes: f.bytes, data: Date(timeIntervalSince1970: Double(f.mtime)), marcado: marcar && i > 0 && !clone,
                aviso: clone ? Frase("Clone do APFS: apagar libera quase nada", "APFS clone: deleting frees almost nothing") : nil,
                retido: motivo, contexto: .escolha)
        }
        return Conjunto(id: itens[0].id, fica: itens[0], copias: Array(itens.dropFirst()))
    }

    // MARK: fotos parecidas

    struct Digital { let f: Filho; let h: UInt64; let v: UInt64; let largura: Int; let altura: Int }

    /// Duas assinaturas de 64 bits (diferenças na horizontal e na vertical) de uma miniatura em cinza.
    static func digital(_ f: Filho) -> Digital? {
        guard
            let s = CGImageSourceCreateWithURL(
                URL(fileURLWithPath: f.caminho) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int,
            let a = p[kCGImagePropertyPixelHeight] as? Int, min(w, a) >= 200,
            let t = CGImageSourceCreateThumbnailAtIndex(
                s, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 128,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCache: false,
                ] as CFDictionary)
        else { return nil }
        var px = [UInt8](repeating: 0, count: 81)
        guard
            let c = CGContext(
                data: &px, width: 9, height: 9, bitsPerComponent: 8, bytesPerRow: 9, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        c.interpolationQuality = .high; c.draw(t, in: CGRect(x: 0, y: 0, width: 9, height: 9))
        // Imagem lisa (tudo da mesma cor) não dá para comparar: pareceria com qualquer outra lisa.
        guard Int(px.max()!) - Int(px.min()!) > 24 else { return nil }
        var h: UInt64 = 0, v: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let i = y * 9 + x, aqui = px[i], direita = px[i + 1], baixo = px[i + 9]
                h <<= 1; v <<= 1
                if aqui > direita { h |= 1 }
                if aqui > baixo { v |= 1 }
            }
        }
        return Digital(f: f, h: h, v: v, largura: w, altura: a)
    }

    /// Compara aqui no Mac. Nada vem marcado, e uma foto de cada grupo sempre fica.
    public static func parecidas(
        _ pastas: [String], guarda: Guarda, dependencias: Bool = false, cancelar: Cancelamento? = nil,
        progresso: @escaping (Frase) -> Void = { _ in }
    ) -> [Conjunto] {
        let ext: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp", "dng", "cr2", "cr3", "nef", "arw"]
        progresso(Frase("Procurando fotos", "Looking for photos"))
        let fs = arquivos(pastas, minimo: 50_000, dependencias: dependencias, cancelar: cancelar) {
            ext.contains(($0.nome as NSString).pathExtension.lowercased())
        }
        progresso(Frase("Comparando \(Fmt.numero(fs.count)) fotos", "Comparing \(Fmt.numero(fs.count)) photos"))
        let ds = mapaParalelo(fs) { f in cancelar?.cancelado == true ? nil : autoreleasepool { digital(f) } }.compactMap { $0 }
        var chefe = Array(ds.indices)
        func raiz(_ i: Int) -> Int { var i = i; while chefe[i] != i { chefe[i] = chefe[chefe[i]]; i = chefe[i] }; return i }
        for i in ds.indices {
            if cancelar?.cancelado == true { break }
            for j in ds.indices.dropFirst(i + 1) where (ds[i].h ^ ds[j].h).nonzeroBitCount + (ds[i].v ^ ds[j].v).nonzeroBitCount <= 10 {
                chefe[raiz(j)] = raiz(i)
            }
        }
        var r: [Conjunto] = []
        for idx in Dictionary(grouping: Array(ds.indices), by: { raiz($0) }).values where idx.count > 1 {
            // Sugerida para ficar: mais pixels; no empate, o maior arquivo.
            let g: [Digital] = idx.map { ds[$0] }.sorted { (a: Digital, b: Digital) -> Bool in
                let pa = a.largura * a.altura, pb = b.largura * b.altura
                return pa != pb ? pa > pb : a.f.bytes > b.f.bytes
            }
            var det: [String: String] = [:]
            for d in g { det[d.f.caminho] = "\(d.largura)×\(d.altura)" }
            let fs = g.map(\.f)
            if let c = montar(fs, ordem: fs, guarda: guarda, marcar: false, detalhes: det) { r.append(c) }
        }
        return r.sorted { $0.bytes > $1.bytes }
    }
}
