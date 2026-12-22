import SwiftUI

/// Escala que gira sob um ponteiro fixo. Arrastar para os lados muda a temperatura.
struct DialDeTemperatura: View {
    let temperatura: Int
    let faixa: ClosedRange<Int>
    let cor: Color
    let definir: (Int) -> Void

    /// Pontos arrastados por grau; acompanha o espaço entre as marcas no topo do arco.
    static let pontosPorGrau = 28.0
    @State private var inicio: Double?
    @State private var posicao: Double?

    var body: some View {
        ZStack(alignment: .top) {
            Escala(posicao: posicao ?? Double(temperatura), faixa: faixa, cor: cor)
                .animation(posicao == nil ? .spring(duration: 0.35) : nil, value: posicao ?? Double(temperatura))
            VStack(spacing: 0) {
                Text("\(temperatura)°")
                    .font(.system(size: 52, weight: .light)).monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: temperatura)
                    .offset(x: 7)
                Text("Temperatura").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.top, 52)
            HStack {
                botao("minus", "Diminuir temperatura", -1)
                Spacer()
                botao("plus", "Aumentar temperatura", 1)
            }
            .padding(.top, 102)
        }
        .frame(width: 268, height: 144, alignment: .top)
        .contentShape(Rectangle())
        .gesture(arraste)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Temperatura")
        .accessibilityValue("\(temperatura) graus")
        .accessibilityAdjustableAction { definir(temperatura + ($0 == .increment ? 1 : -1)) }
    }

    private var arraste: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { g in
                let base = inicio ?? Double(temperatura)
                inicio = base
                let p = min(Double(faixa.upperBound), max(Double(faixa.lowerBound), base - g.translation.width / Self.pontosPorGrau))
                posicao = p
                let nova = Int(p.rounded())
                if nova != temperatura {
                    definir(nova)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
            }
            .onEnded { _ in inicio = nil; posicao = nil }
    }

    private func botao(_ icone: String, _ nome: String, _ delta: Int) -> some View {
        Button { definir(temperatura + delta) } label: {
            Image(systemName: icone).font(.title3.weight(.medium))
                .frame(width: 40, height: 40)
                .vidro(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(ToqueDeVidro()).help(nome)
        .disabled(!faixa.contains(temperatura + delta))
    }
}

private struct Escala: View, Animatable {
    var posicao: Double
    let faixa: ClosedRange<Int>
    let cor: Color
    var animatableData: Double { get { posicao } set { posicao = newValue } }

    var body: some View {
        Canvas { ctx, tam in
            let centro = CGPoint(x: tam.width / 2, y: 200), raio = 184.0
            func ponto(_ r: Double, _ a: Double) -> CGPoint {
                CGPoint(x: centro.x + r * sin(a), y: centro.y - r * cos(a))
            }
            for meio in (faixa.lowerBound * 2)...(faixa.upperBound * 2) {
                let t = Double(meio) / 2, d = t - posicao
                guard abs(d) <= 5 else { continue }
                let a = d * 9 * .pi / 180, inteiro = meio.isMultiple(of: 2), nitidez = 1 - abs(d) / 5.5
                let marca = Path { $0.move(to: ponto(raio, a)); $0.addLine(to: ponto(raio - (inteiro ? 12 : 7), a)) }
                ctx.stroke(marca, with: .color(.primary.opacity(0.65 * nitidez)),
                           style: .init(lineWidth: inteiro ? 1.5 : 1, lineCap: .round))
                // O número sob o ponteiro some: ele já aparece grande no centro.
                if meio.isMultiple(of: 4), abs(d) < 4.6 {
                    let entrada = min(1, max(0, (abs(d) - 0.4) / 0.5))
                    ctx.draw(Text("\(meio / 2)°").font(.system(size: 11))
                        .foregroundColor(.primary.opacity(0.75 * nitidez * entrada)), at: ponto(raio - 26, a))
                }
            }
            let ponteiro = Path { $0.move(to: .init(x: centro.x, y: 10)); $0.addLine(to: .init(x: centro.x, y: 36)) }
            ctx.addFilter(.shadow(color: cor.opacity(0.7), radius: 4))
            ctx.stroke(ponteiro, with: .color(cor), style: .init(lineWidth: 3, lineCap: .round))
        }
    }
}
