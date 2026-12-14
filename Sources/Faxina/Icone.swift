import AppKit
import SwiftUI

/// Marca própria: um anel de 12 marcas (um por seção) com um brilho no meio.
enum Icone {
    struct Brilho: Shape {
        func path(in r: CGRect) -> Path {
            let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2, k = R * 0.17
            var p = Path(); p.move(to: CGPoint(x: c.x, y: c.y - R))
            for (x, y, a, b) in [(1.0, 0.0, 1.0, -1.0), (0, 1, 1, 1), (-1, 0, -1, 1), (0, -1, -1, -1)] {
                p.addQuadCurve(to: CGPoint(x: c.x + x * R, y: c.y + y * R), control: CGPoint(x: c.x + a * k, y: c.y + b * k))
            }
            p.closeSubpath(); return p
        }
    }
    struct Marca: View {
        var cor: Color, apagado = Color.gray.opacity(0.35), acesos = 9
        var body: some View {
            GeometryReader { g in
                let l = min(g.size.width, g.size.height)
                ZStack {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule().fill(i < acesos ? cor : apagado).frame(width: l * 0.085, height: l * 0.2).offset(y: -l * 0.39)
                            .rotationEffect(.degrees(Double(i) * 30))
                    }
                    Brilho().fill(cor).frame(width: l * 0.46, height: l * 0.46)
                }.frame(width: g.size.width, height: g.size.height)
            }
        }
    }
    struct App: View {
        let cor: Color
        var body: some View {
            ZStack {
                RoundedRectangle(cornerRadius: 185, style: .continuous).fill(
                    LinearGradient(
                        colors: [Color(nsColor: NSColor(hex: 0x22302B)), Color(nsColor: NSColor(hex: 0x0B110F))], startPoint: .top,
                        endPoint: .bottom)
                ).overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 5)).frame(
                    width: 824, height: 824
                ).shadow(color: .black.opacity(0.35), radius: 22, y: 12)
                Marca(cor: cor, apagado: .white.opacity(0.14)).frame(width: 560, height: 560)
            }.frame(width: 1024, height: 1024)
        }
    }
    @MainActor static func imagem(_ c: CorDeDestaque, escala: CGFloat = 0.25) -> NSImage? {
        let r = ImageRenderer(content: App(cor: Color(nsColor: NSColor(hex: c.hex.1)))); r.scale = escala; return r.nsImage
    }
    @MainActor static func aplicarNoDock(_ c: CorDeDestaque) { NSApp?.applicationIconImage = c == .menta ? nil : imagem(c) }
    @MainActor static func daBarra(aceso: Bool) -> NSImage {
        let r = ImageRenderer(
            content: Marca(cor: .black, apagado: .black.opacity(0.35), acesos: aceso ? 12 : 9).frame(width: 17, height: 17))
        r.scale = 2
        let i = r.nsImage ?? NSImage(); i.isTemplate = true; return i
    }
    /// Usado uma vez, ao montar o app.
    @MainActor static func gravarIconset(_ pasta: String) {
        try? FileManager.default.createDirectory(atPath: pasta, withIntermediateDirectories: true)
        for t in [16, 32, 128, 256, 512] {
            for e in [1, 2] {
                let r = ImageRenderer(content: App(cor: Color(nsColor: NSColor(hex: CorDeDestaque.menta.hex.1))))
                r.scale = CGFloat(t * e) / 1024
                if let c = r.cgImage {
                    try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(
                        to: URL(fileURLWithPath: "\(pasta)/icon_\(t)x\(t)\(e == 2 ? "@2x" : "").png"))
                }
            }
        }
    }
}
