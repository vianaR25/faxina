import Foundation

public struct Saida: Sendable {
    public let status: Int32, out: String, err: String
    public var ok: Bool { status == 0 }
}

public enum Shell {
    /// Roda um programa com argumentos fixos (nunca passa por um shell).
    public static func rodar(
        _ exe: String, _ args: [String], entrada: String? = nil, pasta: String? = nil,
        ambiente: [String: String] = [:], limite: TimeInterval = 60
    ) -> Saida {
        guard FileManager.default.isExecutableFile(atPath: exe) else { return Saida(status: 127, out: "", err: "\(exe): ?") }
        let p = Process(), po = Pipe(), pe = Pipe()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.standardOutput = po; p.standardError = pe
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"; env.merge(ambiente) { $1 }
        p.environment = env
        if let pasta { p.currentDirectoryURL = URL(fileURLWithPath: pasta) }
        let pi = entrada.map { _ in Pipe() }
        p.standardInput = pi ?? FileHandle.nullDevice
        do { try p.run() } catch { return Saida(status: 126, out: "", err: error.localizedDescription) }
        if let pi, let entrada {
            DispatchQueue.global().async {
                try? pi.fileHandleForWriting.write(contentsOf: Data(entrada.utf8)); try? pi.fileHandleForWriting.close()
            }
        }
        var erro = Data(); let g = DispatchGroup()
        g.enter()
        DispatchQueue.global().async {
            erro = pe.fileHandleForReading.readDataToEndOfFile(); g.leave()
        }
        let relogio = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + limite, execute: relogio)
        let saida = po.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); relogio.cancel(); g.wait()
        return Saida(status: p.terminationStatus, out: String(decoding: saida, as: UTF8.self), err: String(decoding: erro, as: UTF8.self))
    }

    /// git só de leitura: sem hooks, sem fsmonitor e sem escrever no índice.
    public static func git(_ repo: String, _ args: [String], entrada: String? = nil, limite: TimeInterval = 30) -> Saida {
        rodar(
            gitExe, ["-C", repo, "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null"] + args, entrada: entrada,
            ambiente: ["GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0"], limite: limite)
    }
    /// /usr/bin/git abre um diálogo de instalação se as ferramentas não existirem; por isso a checagem antes.
    public static let gitExe: String = {
        for c in [
            "/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git",
            "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        ] where FileManager.default.isExecutableFile(atPath: c) { return c }
        return "/usr/bin/git-ausente"
    }()
    public static var temGit: Bool { FileManager.default.isExecutableFile(atPath: gitExe) }

    public static func aspasAppleScript(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    public static func aspasSh(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Uma senha por chamada, pedida pelo próprio macOS. O Faxina nunca vê a senha.
    public static func comoAdmin(_ comando: String, motivo: String, limite: TimeInterval = 1800) -> Saida {
        rodar(
            "/usr/bin/osascript",
            ["-e", "do shell script \(aspasAppleScript(comando)) with prompt \(aspasAppleScript(motivo)) with administrator privileges"],
            limite: limite)
    }
}
