import CoreServices
import Foundation

public enum TipoDeArquivo: String, CaseIterable, Sendable, Identifiable {
    case video, audio, imagem, compactado, disco, documento, outro
    public var id: String { rawValue }
    public var nome: Frase {
        switch self {
        case .video: Frase("Vídeo", "Video")
        case .audio: Frase("Áudio", "Audio")
        case .imagem: Frase("Imagem", "Image")
        case .compactado: Frase("Compactado", "Archive")
        case .disco: Frase("Imagem de disco", "Disk image")
        case .documento: Frase("Documento", "Document")
        case .outro: Frase("Outros", "Other")
        }
    }
    static let mapa: [TipoDeArquivo: Set<String>] = [
        .video: ["mov", "mp4", "m4v", "mkv", "avi", "webm", "mpg", "mpeg", "wmv", "flv", "mts", "m2ts", "3gp", "ts"],
        .audio: ["mp3", "wav", "aif", "aiff", "flac", "m4a", "aac", "ogg", "caf", "wma"],
        .imagem: [
            "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "raw", "cr2", "cr3", "nef", "arw", "dng", "psd", "psb", "webp",
            "bmp", "svg",
        ],
        .compactado: ["zip", "rar", "7z", "gz", "tgz", "tar", "bz2", "xz", "zst", "jar", "pbix"],
        .disco: ["dmg", "iso", "img", "xip", "pkg", "mpkg", "sparsebundle", "sparseimage", "vdi", "vmdk", "qcow2", "vhd", "vhdx"],
        .documento: [
            "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "csv", "rtf", "epub", "md", "parquet",
            "json",
        ],
    ]
    public static func de(_ nome: String) -> TipoDeArquivo {
        let e = (nome as NSString).pathExtension.lowercased()
        return mapa.first { $0.value.contains(e) }?.key ?? .outro
    }
}

public enum Grandes {
    public static let minimo: Int64 = 100_000_000
    static let pacotes: Set<String> = [
        "photoslibrary", "aplibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band", "pvm", "utm", "vbox",
        "vmwarevm",
        "sparsebundle", "rtfd", "pages", "numbers", "key", "bundle", "framework", "plugin", "xcodeproj", "xcworkspace", "xcarchive",
        "playground", "docset",
    ]

    /// Arquivos a partir de 100 MB. Pula Library, Lixeira, ocultos e apps; pacotes contam como um arquivo só.
    public static func varrer(
        _ raiz: String, guarda: Guarda, minimo: Int64 = Grandes.minimo, cancelar: Cancelamento? = nil,
        progresso: @escaping (Int) -> Void = { _ in }
    ) -> [Item] {
        var pilha = [raiz], achados: [(Filho, Bool)] = [], n = 0
        let home = NSHomeDirectory()
        while let p = pilha.popLast() {
            if cancelar?.cancelado == true { break }
            for f in Leitura.filhos(p).itens where !f.link && !f.oculto && !f.montagem && !f.soNaNuvem {
                n += 1
                let ext = (f.nome as NSString).pathExtension.lowercased()
                if f.pasta {
                    if ext == "app" || f.caminho == raiz + "/Library" || f.caminho == home + "/Library"
                        || ["node_modules", "Pods"].contains(f.nome)
                    {
                        continue
                    }
                    if pacotes.contains(ext) { achados.append((f, true)) } else { pilha.append(f.caminho) }
                } else if f.bytes >= minimo {
                    achados.append((f, false))
                }
            }
            if n % 64 == 0 { progresso(n) }
        }
        return mapaParalelo(achados) { f, pacote -> Item? in
            let bytes = pacote ? Medidor.medir(f.caminho, cancelar: cancelar).bytes : f.bytes
            guard bytes >= minimo else { return nil }
            var motivo: Frase?
            if case .recusa(let m) = guarda.avaliar(f.caminho, .escolha) { motivo = m }
            let pasta = (f.caminho as NSString).deletingLastPathComponent.replacingOccurrences(of: home, with: "~")
            return Item(
                nome: Frase(f.nome), detalhe: Frase(pasta), caminho: f.caminho, bytes: bytes, data: ultimoUso(f), marcado: false,
                retido: motivo, contexto: .escolha)
        }.compactMap { $0 }.sorted { $0.bytes > $1.bytes }
    }

    /// A mais recente entre a última abertura e a última modificação.
    static func ultimoUso(_ f: Filho) -> Date {
        var d = Date(timeIntervalSince1970: Double(f.mtime))
        if let md = MDItemCreate(nil, f.caminho as CFString), let u = MDItemCopyAttribute(md, kMDItemLastUsedDate) as? Date {
            d = max(d, u)
        }
        return d
    }
}
