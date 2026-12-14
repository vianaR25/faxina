import Darwin
import Foundation

/// Só um Faxina por usuário. A trava é do sistema de arquivos: vale para outra cópia do app e até para `open -n`,
/// e o macOS a solta sozinho se o app travar.
public final class TravaUnica {
    private let fd: Int32

    /// Nulo se já há um Faxina aberto. Espera um pouco, porque o anterior pode estar fechando (ao atualizar, por exemplo).
    public init?(pasta: String = NSHomeDirectory() + "/Library/Application Support/Faxina", espera: TimeInterval = 2) {
        try? FileManager.default.createDirectory(atPath: pasta, withIntermediateDirectories: true)
        fd = open(pasta + "/aberto.trava", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }  // sem onde travar, melhor abrir do que não abrir
        let fim = Date().addingTimeInterval(espera)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            // Só recusa quando outro segura a trava. Disco sem suporte a travas não impede de abrir.
            guard errno == EWOULDBLOCK || errno == EINTR else { return }
            if Date() >= fim { close(fd); return nil }
            usleep(50_000)
        }
    }
    deinit { if fd >= 0 { close(fd) } }
}
