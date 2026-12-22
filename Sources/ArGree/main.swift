import AppKit
import SwiftUI

/// `ArGree estado` mostra no terminal o que o ar responde, para diagnóstico.
func imprimirEstado() throws {
    let lista = try Gree.procurar()
    if lista.isEmpty { print("Nenhum ar encontrado.") }
    for a in lista {
        let s = try Gree.parear(a)
        print("\(a.nome) (\(a.ip), \(s.cifra.rawValue))")
        for (k, v) in try Gree.estado(s).sorted(by: { $0.key < $1.key }) { print("  \(k) = \(v)") }
    }
}

@MainActor func rodar(_ barra: Barra) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.delegate = barra
    withExtendedLifetime(barra) { app.run() }
}

#if DEBUG
/// `ArGree teste pasta` abre o painel real da barra de menus com dados de demonstração, sem rede,
/// simula cliques e salva imagens.
@MainActor func testar(_ pasta: String) {
    let c = Controle(demo: ["Pow": 1, "Mod": 1, "SetTem": 22, "WdSpd": 0, "Lig": 1, "TemSen": 67])
    let barra = Barra(c), palco = Palco(pasta: pasta)
    func espera(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    Task { @MainActor in
        await espera(1.5)
        barra.item.button?.performClick(nil)
        await espera(1)
        guard let j = barra.painel else { print("o painel não abriu"); exit(1) }

        @MainActor func mouse(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) { palco.mouse(j, t, x, y) }
        @MainActor func foto(_ nome: String) { palco.foto(j, nome) }
        print("painel:", j.frame.size)
        mouse(.leftMouseDown, 150, 90)
        for i in 1...14 { mouse(.leftMouseDragged, 150 + CGFloat(i) * 4, 90); await espera(0.02) }
        await espera(0.1); mouse(.leftMouseUp, 206, 90); await espera(0.5)
        print("arrastar 56 pt para a direita: 22 ->", c.temperatura)
        mouse(.leftMouseDown, 264, 190); mouse(.leftMouseUp, 264, 190); await espera(0.6)
        print("clicar em +: ->", c.temperatura)
        foto("ligado.png")
        let topo = j.frame.maxY
        c.mudar(["Quiet": 2, "SwhSlp": 1]); await espera(0.3)
        foto("fechado.png")
        mouse(.leftMouseDown, 100, 370); mouse(.leftMouseUp, 100, 370); await espera(0.5)
        print("abrir outras funções:", j.frame.size, "topo parado =", j.frame.maxY == topo)
        foto("aberto.png")
        mouse(.leftMouseDown, 100, 370); mouse(.leftMouseUp, 100, 370); await espera(0.5)
        print("fechar outras funções:", j.frame.size, "topo parado =", j.frame.maxY == topo)
        // Leva o cursor até "Desumidificar" e "Aquecer" e depois o devolve ao lugar.
        let antes = CGEvent(source: nil)?.location
        mouse(.mouseMoved, 140, 262); await espera(0.1); mouse(.mouseMoved, 150, 264); await espera(0.5)
        foto("balao.png")
        mouse(.mouseMoved, 254, 262); await espera(0.1); mouse(.mouseMoved, 256, 264); await espera(0.5)
        foto("balao-fim.png")
        if let antes { CGWarpMouseCursorPosition(antes) }
        await espera(0.3)
        mouse(.leftMouseDown, 266, 34); mouse(.leftMouseUp, 266, 34); await espera(0.6)
        print("clicar em energia: ligado =", c.ligado)
        foto("desligado.png")
        barra.item.button?.performClick(nil); await espera(0.3)
        print("clicar no ícone de novo: fechado =", barra.painel == nil)
        exit(0)
    }
    rodar(barra)
}
@MainActor struct Palco {
    let pasta: String
    func mouse(_ j: NSPanel, _ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        let e = NSEvent.mouseEvent(with: t, location: .init(x: x, y: j.frame.height - y), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: j.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        guard t == .mouseMoved else { return j.sendEvent(e) }
        // O hover só reage à posição real do cursor.
        CGWarpMouseCursorPosition(.init(x: j.frame.minX + x, y: NSScreen.screens[0].frame.height - j.frame.maxY + y))
        j.contentView?.mouseMoved(with: e)
    }
    func foto(_ j: NSPanel, _ nome: String) {
        // Só a janela deste processo, o que dispensa a permissão de gravar a tela.
        var ids = [UnsafeRawPointer(bitPattern: UInt(j.windowNumber))]
        guard let lista = CFArrayCreate(nil, &ids, 1, nil),
              let img = CGImage(windowListFromArrayScreenBounds: .null, windowArray: lista, imageOption: .bestResolution) else { return print("sem imagem") }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: pasta + "/" + nome))
    }
}

/// `LG_URL=http://127.0.0.1:8791 ArGree teste-lg pasta` percorre a primeira abertura com um LG simulado
/// (testes/lg_simulado.py). Não grava nada nas preferências nem nas Chaves.
@MainActor func testarLG(_ pasta: String) {
    guard ProcessInfo.processInfo.environment["LG_URL"] != nil else { print("Defina LG_URL."); exit(1) }
    let c = Controle(primeiraVez: ()), barra = Barra(c), palco = Palco(pasta: pasta)
    func espera(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    Task { @MainActor in
        await espera(1.5); barra.item.button?.performClick(nil); await espera(1)
        guard let j = barra.painel else { print("o painel não abriu"); exit(1) }
        @MainActor func confere(_ nome: String, _ ok: Bool) { print(ok ? "ok   " : "FALHA", nome) }
        @MainActor func clicar(_ x: CGFloat, _ y: CGFloat) async {
            palco.mouse(j, .leftMouseDown, x, y); palco.mouse(j, .leftMouseUp, x, y); await espera(0.5)
        }
        @MainActor func tecla(_ t: String, _ codigo: UInt16, _ m: NSEvent.ModifierFlags = []) async {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: j.windowNumber, context: nil, characters: t, charactersIgnoringModifiers: t,
                                     isARepeat: false, keyCode: codigo)!
            if !j.performKeyEquivalent(with: e) { j.sendEvent(e) }
            await espera(0.4)
        }
        @MainActor func campo(_ v: NSView?) -> NSView? {
            if let t = v as? NSTextField, t.isEditable { return t }
            for f in v?.subviews ?? [] { if let achado = campo(f) { return achado } }
            return nil
        }
        @MainActor func colar(_ texto: String) async {
            // Usa a área de transferência só durante a colagem e devolve o que havia nela.
            let pb = NSPasteboard.general
            let antes = (pb.pasteboardItems ?? []).map { i in
                let n = NSPasteboardItem()
                for t in i.types { if let d = i.data(forType: t) { n.setData(d, forType: t) } }
                return n
            }
            j.makeFirstResponder(campo(j.contentView)); await espera(0.2)
            await tecla("a", 0, .command)
            pb.clearContents(); pb.setString(texto, forType: .string)
            await tecla("v", 9, .command)
            pb.clearContents(); pb.writeObjects(antes)
        }

        confere("pede a marca", c.marca == nil); palco.foto(j, "1-marca.png")
        await clicar(150, 135)
        confere("abre a etapa do LG", c.configurandoLG); palco.foto(j, "2-lg.png")
        await colar("codigo-errado"); await tecla("\r", 36); await espera(1)
        confere("código errado explica o motivo", c.marca == nil && c.erro?.contains("não aceitou o código") == true)
        palco.foto(j, "3-codigo-errado.png")
        await colar("codigo-sem-ar"); await tecla("\r", 36); await espera(1)
        confere("conta sem ar explica o motivo", c.marca == nil && c.erro?.contains("Não há ar-condicionado") == true)
        await colar(" codigo-bom\n"); await tecla("\r", 36); await espera(1.5)
        confere("conecta e lê o estado", c.conectado && c.ligado && c.temperatura == 22 && c.ambiente == 25 && c.modo == .resfriar)
        confere("só mostra o que o modelo tem", !c.recursos.modos.contains(.automatico) && c.recursos.velocidades == [0, 1, 2, 3]
                && c.recursos.extras.map(\.chave) == ["SwUpDn", "SwingLfRig", "Eco"] && c.faixa == 18...30)
        palco.foto(j, "4-conectado.png")
        @MainActor func manda(_ nome: String, _ v: [String: Int], _ ok: @MainActor () -> Bool) async {
            c.mudar(v); await espera(v.count > 1 ? 7 : 5.5); let certo = ok() && c.erro == nil
            confere(certo ? nome : "\(nome): \(c.erro ?? "sem erro") \(c.valores)", certo)
        }
        c.definirTemperatura(10); await espera(5.5); confere("temperatura respeita o mínimo do modelo", c.temperatura == 18 && c.erro == nil)
        await manda("aquecer e 17 graus juntos", ["Mod": Modo.aquecer.rawValue, "SetTem": 17]) { c.modo == .aquecer && c.temperatura == 17 && c.faixa == 16...30 }
        await manda("vento no máximo", ["WdSpd": 3]) { c.valores["WdSpd"] == 3 }
        await manda("oscilar", ["SwUpDn": 1]) { c.valores["SwUpDn"] == 1 }
        await manda("desligar", ["Pow": 0]) { !c.ligado }
        c.trocar(); await espera(0.5)
        confere("Trocar ar volta para o começo", c.marca == nil && c.valores.isEmpty)
        exit(0)
    }
    rodar(barra)
}
#endif

let argumentos = Array(CommandLine.arguments.dropFirst())
switch argumentos.first {
case "estado":
    do { try imprimirEstado() } catch { print("Erro: \(error.localizedDescription)"); exit(1) }
#if DEBUG
case "reenviar":
    // Testa o envio sem mudar nada: manda de volta a temperatura que já está definida.
    do {
        guard let a = try Gree.procurar().first else { print("Nenhum ar encontrado."); exit(1) }
        let s = try Gree.parear(a)
        guard let t = try Gree.estado(s)["SetTem"] else { print("Sem temperatura."); exit(1) }
        try Gree.enviar(["SetTem": t], s)
        print("Enviado SetTem=\(t); lido de volta: \(try Gree.estado(s)["SetTem"] ?? -1)")
    } catch { print("Erro: \(error.localizedDescription)"); exit(1) }
case "teste" where argumentos.count > 1:
    MainActor.assumeIsolated { testar(argumentos[1]) }
case "teste-lg" where argumentos.count > 1:
    MainActor.assumeIsolated { testarLG(argumentos[1]) }
#endif
default:
    MainActor.assumeIsolated {
        let barra = Barra(Controle())
        rodar(barra)
    }
}
