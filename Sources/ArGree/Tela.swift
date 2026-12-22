import ServiceManagement
import SwiftUI

struct Painel: View {
    @ObservedObject var c: Controle
    @Environment(\.colorScheme) private var tema
    @Namespace private var selecao
    @State private var modoSobMouse: Modo?
    @State private var extrasAbertos = false
    @State private var abrirNoLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if c.marca != nil { topo }
            if c.marca == nil {
                Configuracao(c: c)
            } else if c.conectado {
                VStack(alignment: .leading, spacing: 16) {
                    temperatura
                    modos
                    if !c.recursos.velocidades.isEmpty { ventilador }
                    if !c.recursos.extras.isEmpty { extras }
                }
                .disabled(!c.ligado)
                .opacity(c.ligado ? 1 : 0.45)
                if let erro = c.erro { aviso(erro) }
            } else {
                vazio
            }
            Divider()
            rodape
        }
        .padding(16)
        .frame(width: 300)
        .background {
            FundoDeVidro()
                // Garante leitura mesmo com uma janela muito clara (ou escura) atrás.
                .overlay(tema == .dark ? Color.black.opacity(0.3) : .white.opacity(0.35))
                .overlay(LinearGradient(colors: [.white.opacity(0.1), .clear], startPoint: .top, endPoint: .center))
                .clipShape(formaDoPainel)
                .overlay {
                    formaDoPainel.strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.12)],
                                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                }
                .ignoresSafeArea()
        }
        .task {
            // Só enquanto o painel está aberto, para acompanhar o controle remoto.
            while !Task.isCancelled {
                await c.atualizarSePreciso(10, lg: 60)
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private var cor: Color { c.modo == .aquecer ? Color(red: 0.94, green: 0.39, blue: 0.17) : Color(red: 0.16, green: 0.48, blue: 0.97) }

    private var topo: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if c.aparelhos.count > 1 {
                    Picker("Aparelho", selection: Binding(get: { c.aparelho?.mac ?? c.escolhido ?? "" }, set: c.escolher)) {
                        ForEach(c.aparelhos) { Text($0.nome).tag($0.mac) }
                    }
                    .labelsHidden().fixedSize()
                } else {
                    Text("Ar-condicionado").font(.headline)
                }
                if c.conectado {
                    Text((c.ligado ? "Ligado" : "Desligado") + (c.ambiente.map { " · Ambiente a \($0) °C" } ?? "")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if c.conectado {
                Button { c.mudar(["Pow": c.ligado ? 0 : 1]) } label: {
                    Image(systemName: "power").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(c.ligado ? Color.white : .secondary)
                        .frame(width: 36, height: 36)
                        .vidro(Circle(), cor: c.ligado ? cor : nil)
                        .contentShape(Circle())
                }
                .buttonStyle(ToqueDeVidro())
                .help(c.ligado ? "Desligar" : "Ligar")
                .accessibilityLabel(c.ligado ? "Desligar o ar" : "Ligar o ar")
            }
        }
    }

    private var temperatura: some View {
        DialDeTemperatura(temperatura: c.temperatura, faixa: c.faixa, cor: cor, definir: c.definirTemperatura)
            .disabled(c.modo == .ventilar)
            .opacity(c.modo == .ventilar ? 0.4 : 1)
    }

    private var modos: some View {
        VStack(alignment: .leading, spacing: 6) {
            linha("Modo", c.modo?.nome ?? "Outro")
            HStack(spacing: 6) {
                ForEach(c.recursos.modos) { m in
                    Button { c.mudar(["Mod": m.rawValue]) } label: {
                        Image(systemName: m.icone)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .foregroundStyle(c.modo == m ? Color.white : .primary)
                            .vidro(RoundedRectangle(cornerRadius: 11, style: .continuous), cor: c.modo == m ? cor : nil)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ToqueDeVidro())
                    .onHover { dentro in
                        if dentro { modoSobMouse = m } else if modoSobMouse == m { modoSobMouse = nil }
                    }
                    .accessibilityLabel(m.nome).accessibilityHint(m.explicacao)
                    .accessibilityAddTraits(c.modo == m ? .isSelected : [])
                }
            }
        }
        // Fica por cima do ventilador, logo abaixo dos modos.
        .overlay {
            GeometryReader { g in
                if let m = modoSobMouse {
                    balao(m).offset(y: g.size.height + 8).transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.12), value: modoSobMouse)
        .zIndex(1)
    }

    private func balao(_ m: Modo) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(m.nome).font(.callout.weight(.semibold))
            Text(m.explicacao).font(.subheadline).foregroundStyle(.primary.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(width: 268, alignment: .leading)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.18), lineWidth: 0.75) }
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var ventilador: some View {
        VStack(alignment: .leading, spacing: 6) {
            linha("Ventilador", c.ativo("Tur") ? "Turbo" : c.ativo("Quiet") ? "Silencioso" : nil)
            HStack(spacing: 0) {
                ForEach(c.recursos.velocidades, id: \.self) { v in
                    let atual = (c.valores["WdSpd"] ?? 0) == v
                    Button { withAnimation(.spring(duration: 0.3)) { c.mudarVentilador(v) } } label: {
                        Text(v == 0 ? "Auto" : "\(v)")
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background { if atual { Capsule().fill(.white.opacity(tema == .dark ? 0.16 : 0.6)).vidro(Capsule()).matchedGeometryEffect(id: "ventilador", in: selecao) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(v == 0 ? "Ventilador automático" : "Ventilador \(v)")
                    .accessibilityAddTraits(atual ? .isSelected : [])
                }
            }
            .padding(2)
            .vidro(Capsule())
        }
    }

    private var extras: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { extrasAbertos.toggle() } label: {
                HStack(spacing: 6) {
                    Text("Outras funções")
                    Spacer()
                    if !extrasAbertos, !extrasLigados.isEmpty {
                        Text(extrasLigados.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(extrasAbertos ? 180 : 0))
                        .animation(.easeOut(duration: 0.2), value: extrasAbertos)
                        // Só o giro é animado; a posição acompanha o painel na hora.
                        .geometryGroup()
                }
                .font(.subheadline)
                .frame(minHeight: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(extrasAbertos ? "Aberto" : "Fechado")
            if extrasAbertos {
                VStack(spacing: 8) {
                    ForEach(c.recursos.extras) { chave($0) }
                }
            }
        }
    }

    /// O que está ligado e ficaria escondido com a lista fechada. A luz do visor fica de fora: ela é o normal.
    private var extrasLigados: [String] {
        c.recursos.extras.filter { !$0.curto.isEmpty && ligado($0) }.map(\.curto)
    }

    /// Na oscilação do Gree, 1 é o vaivém; 2 em diante são posições fixas da aleta.
    private func ligado(_ e: Extra) -> Bool { e.chave == "SwUpDn" ? c.valores[e.chave] == 1 : c.ativo(e.chave) }

    private func chave(_ e: Extra) -> some View {
        HStack {
            Text(e.nome)
            Spacer()
            Toggle(e.nome, isOn: Binding(get: { ligado(e) }, set: { liga in
                var novos = [e.chave: liga ? e.ligado : 0]
                if liga { e.desliga.forEach { novos[$0] = 0 } }
                c.mudar(novos)
            }))
            .toggleStyle(InterruptorDeVidro(cor: cor))
        }
    }

    private func linha(_ titulo: String, _ valor: String?) -> some View {
        HStack {
            Text(titulo)
            Spacer()
            if let valor { Text(valor).foregroundStyle(.secondary) }
        }
        .font(.subheadline)
    }

    private var vazio: some View {
        VStack(alignment: .leading, spacing: 10) {
            if c.buscando || c.erro == nil {
                HStack { ProgressView().controlSize(.small); Text(c.marca == .lg ? "Conectando à LG…" : "Procurando o ar na rede…") }
            } else {
                Text(c.marca == .lg ? "Não consegui conectar" : "Não encontrei o ar").font(.headline)
                aviso(c.erro ?? "")
                Button("Tentar de novo") { Task { await c.atualizar() } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func aviso(_ texto: String) -> some View {
        Text(texto).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var rodape: some View {
        HStack {
            Toggle("Abrir ao iniciar o Mac", isOn: Binding(get: { abrirNoLogin }, set: { liga in
                if liga { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                abrirNoLogin = SMAppService.mainApp.status == .enabled
            }))
            .toggleStyle(.checkbox)
            Spacer()
            if c.marca != nil {
                Button("Trocar ar") { c.trocar() }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Escolher outra marca ou outra conta")
            }
            Button("Sair") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }
}
