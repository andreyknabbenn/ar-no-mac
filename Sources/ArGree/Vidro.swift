import SwiftUI

/// Contorno do painel, com a curva contínua usada no iOS.
let formaDoPainel = RoundedRectangle(cornerRadius: 20, style: .continuous)

/// Desfoca o que está atrás da janela. O Liquid Glass nativo só existe a partir do macOS 26.
struct FundoDeVidro: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.maskImage = Self.mascara
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}

    /// Só os cantos importam; o miolo estica. A curva contínua ocupa cerca de 1,5x o raio.
    private static let mascara: NSImage = {
        let canto = 32.0, lado = canto * 2 + 1
        let img = NSImage(size: .init(width: lado, height: lado), flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(formaDoPainel.path(in: r).cgPath)
            ctx.fillPath()
            return true
        }
        img.capInsets = .init(top: canto, left: canto, bottom: canto, right: canto)
        img.resizingMode = .stretch
        return img
    }()
}

/// Superfície translúcida com brilho na borda, como se a luz viesse de cima.
private struct Vidro<Forma: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var tema
    let forma: Forma
    let cor: Color?

    func body(content: Content) -> some View {
        let claro = tema == .light
        content.background {
            forma
                .fill(LinearGradient(colors: cor.map { [$0.opacity(0.95), $0.opacity(0.7)] }
                                        ?? [.white.opacity(claro ? 0.7 : 0.2), .white.opacity(claro ? 0.35 : 0.07)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    forma.strokeBorder(LinearGradient(colors: [.white.opacity(claro ? 1 : 0.5), .white.opacity(0.06), .white.opacity(0.22)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
                }
                .overlay { if claro { forma.strokeBorder(.black.opacity(0.08), lineWidth: 0.5) } }
        }
    }
}

extension View {
    func vidro(_ forma: some InsettableShape, cor: Color? = nil) -> some View {
        modifier(Vidro(forma: forma, cor: cor))
    }
}

/// Acende com o mouse em cima e comprime de leve ao clicar.
struct ToqueDeVidro: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Corpo(configuration: configuration) }

    private struct Corpo: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var habilitado
        @Environment(\.colorScheme) private var tema
        @State private var sobre = false

        var body: some View {
            let aceso = sobre && habilitado
            configuration.label
                .brightness((aceso ? 0.1 : 0) * (tema == .dark ? 1 : -0.6) + (configuration.isPressed ? 0.08 : 0))
                .scaleEffect(configuration.isPressed ? 0.94 : aceso ? 1.04 : 1)
                .animation(.spring(duration: 0.2), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: aceso)
                .onHover { sobre = $0 }
        }
    }
}

struct InterruptorDeVidro: ToggleStyle {
    let cor: Color

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Circle().fill(.white)
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                .padding(2)
                .frame(width: 32, height: 18, alignment: configuration.isOn ? .trailing : .leading)
                .background(Capsule().fill(.black.opacity(configuration.isOn ? 0 : 0.22)))
                .vidro(Capsule(), cor: configuration.isOn ? cor : nil)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.25), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
