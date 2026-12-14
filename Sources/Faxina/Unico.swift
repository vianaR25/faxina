import AppKit
import FaxinaCore

/// Se já há um Faxina aberto, o novo pede que ele apareça e sai.
@MainActor enum Unico {
    private static let aviso = Notification.Name("dev.vianar25.faxina.mostrar")
    private static var trava: TravaUnica?

    static func garantir() {
        trava = TravaUnica()
        if trava != nil { return }
        DistributedNotificationCenter.default().postNotificationName(aviso, object: nil, userInfo: nil, deliverImmediately: true)
        exit(0)
    }
    static func escutar() {
        DistributedNotificationCenter.default().addObserver(forName: aviso, object: nil, queue: .main) { _ in
            Task { @MainActor in Janela.eu.mostrar() }
        }
    }
}
