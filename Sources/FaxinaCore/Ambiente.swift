import AppKit
import CScan
import Foundation

public struct Processos: Sendable {
    public var bundleIds: Set<String> = []  // minúsculas
    public var nomes: Set<String> = []  // minúsculas
    public var executaveis: [String] = []
    public var pastasDeTrabalho: [String] = []
    /// Linhas de comando: um `node ~/.npm/_npx/…` não aparece no caminho do executável.
    public var comandos = ""
    public init() {}

    public func rodandoDentro(_ pasta: String) -> Bool {
        let p = pasta + "/"
        return executaveis.contains { $0.hasPrefix(p) } || pastasDeTrabalho.contains { $0 == pasta || $0.hasPrefix(p) }
            || comandos.contains(p)
    }
    /// O dono de uma pasta da Library está aberto? Na dúvida responde que sim: o item só vem desmarcado.
    public func donoAberto(_ nome: String) -> Bool {
        let n = nome.lowercased()
        if bundleIds.contains(n) || nomes.contains(n) { return true }
        return bundleIds.contains { id in
            n.hasPrefix(id + ".") || id.hasPrefix(n + ".") || id.split(separator: ".").dropFirst().contains { $0 == n }
        }
    }

    public static func atuais() -> Processos {
        var r = Processos()
        for a in NSWorkspace.shared.runningApplications {
            if let b = a.bundleIdentifier { r.bundleIds.insert(b.lowercased()) }
            if let n = a.localizedName { r.nomes.insert(n.lowercased()) }
        }
        r.comandos = Shell.rodar("/bin/ps", ["-axww", "-o", "args="], limite: 10).out
        for pid in pids() {
            var c = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(pid, &c, 4096) > 0 { r.executaveis.append(String(cString: c)) }
            if cs_proc_cwd(pid, &c, 4096) == 0 { let s = String(cString: c); if s != "/" && !s.isEmpty { r.pastasDeTrabalho.append(s) } }
        }
        return r
    }
    public static func pids() -> [Int32] {
        var l = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&l, Int32(l.count * 4))
        return l.prefix(max(0, Int(n))).filter { $0 > 0 }
    }
}

/// Tudo o que as seções leem do Mac passa por aqui, para os testes usarem uma pasta falsa.
public struct Ambiente: @unchecked Sendable {
    public var home: String
    public var pastasDeApps: [String]
    public var libraryGlobal: String
    public var processos: () -> Processos
    public var mandarParaLixeira: (URL) throws -> Void
    public var volumes: () -> [Volume]

    public var library: String { home + "/Library" }
    public var suporte: String { library + "/Application Support/Faxina" }

    public init(
        home: String, pastasDeApps: [String], libraryGlobal: String, processos: @escaping () -> Processos,
        mandarParaLixeira: @escaping (URL) throws -> Void, volumes: @escaping () -> [Volume]
    ) {
        self.home = home; self.pastasDeApps = pastasDeApps; self.libraryGlobal = libraryGlobal
        self.processos = processos; self.mandarParaLixeira = mandarParaLixeira; self.volumes = volumes
    }
    public static let real: Ambiente = {
        let h = NSHomeDirectory()
        return Ambiente(
            home: h, pastasDeApps: ["/Applications", h + "/Applications"], libraryGlobal: "/Library",
            processos: Processos.atuais,
            mandarParaLixeira: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
            volumes: Volume.montados)
    }()

    /// Sem esta permissão o macOS esconde parte da Library.
    public static var acessoTotal: Bool {
        let fd = open(NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        if fd >= 0 { close(fd); return true }
        return false
    }
}

public struct Volume: Identifiable, Hashable, Sendable {
    public var id: String { caminho }
    public var caminho: String, nome: String, formato: String, dispositivo: String
    public var total: Int64, livre: Int64
    public var somenteLeitura: Bool, rede: Bool, timeMachine: Bool, interno: Bool, ejetavel: Bool

    public init(
        caminho: String, nome: String, formato: String, dispositivo: String = "", total: Int64, livre: Int64,
        somenteLeitura: Bool = false, rede: Bool = false, timeMachine: Bool = false, interno: Bool = false, ejetavel: Bool = true
    ) {
        self.caminho = caminho; self.nome = nome; self.formato = formato; self.dispositivo = dispositivo
        self.total = total; self.livre = livre; self.somenteLeitura = somenteLeitura; self.rede = rede
        self.timeMachine = timeMachine; self.interno = interno; self.ejetavel = ejetavel
    }
    public var soOlhar: Bool { somenteLeitura || rede || timeMachine }
    public var raiz: Bool { caminho == "/" }
    /// exFAT, FAT e NTFS não guardam os metadados do Mac: é neles que surgem os arquivos ._
    public var semMetadados: Bool { ["exfat", "msdos", "ntfs", "ufsd_NTFS", "fuseblk"].contains(formato) }

    static let destinosTimeMachine: Set<String> = {
        let r = Shell.rodar("/usr/bin/tmutil", ["destinationinfo", "-X"], limite: 10)
        guard let d = r.out.data(using: .utf8), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
            let ds = p["Destinations"] as? [[String: Any]]
        else { return [] }
        return Set(ds.compactMap { $0["MountPoint"] as? String })
    }()

    public static func montados() -> [Volume] {
        let chaves: [URLResourceKey] = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsReadOnlyKey,
            .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsBrowsableKey,
        ]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: chaves, options: [.skipHiddenVolumes]) ?? [])
            .compactMap { u in
                guard let v = try? u.resourceValues(forKeys: Set(chaves)), v.volumeIsBrowsable != false else { return nil }
                let c = u.path
                var fs = statfs(); guard statfs(c, &fs) == 0 else { return nil }
                let tipo = withUnsafeBytes(of: fs.f_fstypename) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                let disp = withUnsafeBytes(of: fs.f_mntfromname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                let tm =
                    c != "/"
                    && (destinosTimeMachine.contains(c) || Leitura.existe(c + "/Backups.backupdb")
                        || Leitura.existe(c + "/backup_manifest.plist"))
                // "/" é o volume selado do sistema (só leitura); o espaço que importa é o do volume de dados.
                return Volume(
                    caminho: c, nome: v.volumeName ?? u.lastPathComponent, formato: tipo, dispositivo: disp,
                    total: Int64(v.volumeTotalCapacity ?? 0), livre: Int64(v.volumeAvailableCapacity ?? 0),
                    somenteLeitura: c != "/" && v.volumeIsReadOnly == true, rede: v.volumeIsLocal == false, timeMachine: tm,
                    interno: c == "/" || v.volumeIsInternal == true,
                    ejetavel: c != "/" && (v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal != true))
            }
    }
    public static var disco: (total: Int64, livre: Int64) {
        let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        return (Int64(v?.volumeTotalCapacity ?? 0), Int64(v?.volumeAvailableCapacity ?? 0))
    }
}
