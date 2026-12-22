// Desenha o ícone do app. Uso: swift icone/gerar.swift  (gera icone/AppIcon.icns)
import AppKit
import SwiftUI

struct Icone: View {
    private let marinho = Color(red: 0.05, green: 0.22, blue: 0.78), azul = Color(red: 0.10, green: 0.45, blue: 0.98)

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            forma.fill(LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 1), azul, marinho], startPoint: .top, endPoint: .bottom))
            forma.fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: .init(x: 0.5, y: 0), startRadius: 0, endRadius: 620))
            sopro
            aparelho
            forma.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.08), .white.opacity(0.25)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 5)
        }
        .frame(width: 824, height: 824)
        .clipShape(forma)
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 14, y: 12)
        .frame(width: 1024, height: 1024)
    }

    private var aparelho: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 76, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(red: 0.84, green: 0.92, blue: 1)], startPoint: .top, endPoint: .bottom))
                .shadow(color: marinho.opacity(0.45), radius: 24, y: 16)
            Capsule().fill(azul).frame(width: 460, height: 30).offset(y: 62)
            Circle().fill(Color(red: 0.16, green: 0.80, blue: 0.58)).frame(width: 34, height: 34).offset(x: 232, y: -58)
        }
        .frame(width: 600, height: 244)
        .position(x: 412, y: 290)
    }

    /// Três correntes que descem e se abrem para os lados.
    private var sopro: some View {
        Canvas { g, _ in
            for lado in [-1.0, 0, 1] {
                let p = Path {
                    $0.move(to: .init(x: 412 + lado * 150, y: 490))
                    $0.addCurve(to: .init(x: 412 + lado * 262, y: lado == 0 ? 706 : 664),
                                control1: .init(x: 412 + lado * 150, y: 580), control2: .init(x: 412 + lado * 190, y: 636))
                }
                g.stroke(p, with: .linearGradient(Gradient(colors: [.white, .white.opacity(0.45)]),
                                                  startPoint: .init(x: 0, y: 500), endPoint: .init(x: 0, y: 720)),
                         style: .init(lineWidth: 46, lineCap: .round))
            }
        }
    }
}

MainActor.assumeIsolated {
    let pasta = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    let conjunto = FileManager.default.temporaryDirectory.appendingPathComponent("ArNoMac-\(UUID().uuidString).iconset")
    try! FileManager.default.createDirectory(at: conjunto, withIntermediateDirectories: true)
    for lado in [16, 32, 128, 256, 512] {
        for escala in [1, 2] {
            let r = ImageRenderer(content: Icone())
            r.scale = CGFloat(lado * escala) / 1024
            let png = NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!
            try! png.write(to: conjunto.appendingPathComponent("icon_\(lado)x\(lado)\(escala == 2 ? "@2x" : "").png"))
        }
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    p.arguments = ["-c", "icns", conjunto.path, "-o", pasta.appendingPathComponent("AppIcon.icns").path]
    try! p.run(); p.waitUntilExit()
    try? FileManager.default.removeItem(at: conjunto)
    print(p.terminationStatus == 0 ? "Pronto: icone/AppIcon.icns" : "Falhou")
}
