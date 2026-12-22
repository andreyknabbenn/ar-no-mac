import Foundation

enum Modo: Int, CaseIterable, Identifiable {
    case automatico = 0, resfriar, desumidificar, ventilar, aquecer
    var id: Int { rawValue }
    var nome: String { ["Automático", "Resfriar", "Desumidificar", "Ventilar", "Aquecer"][rawValue] }
    var explicacao: String {
        ["O ar decide sozinho como funcionar, conforme a temperatura do ambiente.",
         "Esfria o ambiente até a temperatura escolhida.",
         "Tira a umidade do ar, com ventilação fraca. Bom para dias abafados.",
         "Só circula o ar, sem esfriar nem aquecer. A temperatura não se aplica.",
         "Esquenta o ambiente até a temperatura escolhida. Só em modelos quente e frio."][rawValue]
    }
    var icone: String { ["a.circle", "snowflake", "drop", "fan", "sun.max"][rawValue] }
}

@MainActor
final class Controle: ObservableObject {
    @Published private(set) var aparelhos: [Aparelho] = []
    @Published private(set) var valores: [String: Int] = [:]
    @Published private(set) var erro: String?
    @Published private(set) var buscando = false
    @Published private(set) var escolhido: String? = UserDefaults.standard.string(forKey: "mac")
    /// nil enquanto a pessoa não escolheu; aí a tela mostra a configuração.
    @Published private(set) var marca = Marca(rawValue: UserDefaults.standard.string(forKey: "marca") ?? "")
    @Published private(set) var recursos = Recursos()
    @Published var configurandoLG = false { didSet { erro = nil } }

    private let fila = DispatchQueue(label: "ar")
    private var sessao: (any Ar)?
    private var codigoLG: String?
    private var ultimaLeitura = Date.distantPast
    private var pendentes: [String: Int] = [:]
    private var envio: Task<Void, Never>?
    private var enviando = false

    init() {
        Task { [weak self] in
            while let self {
                await self.atualizarSePreciso(60, lg: 300)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    #if DEBUG
    /// Valores fixos e nenhum acesso à rede, para conferir a tela sem mexer no ar.
    private var demo = false
    init(demo: [String: Int]) { self.demo = true; marca = .gree; valores = demo }
    /// Sem marca definida e sem gravar nada no Mac, para testar a primeira abertura.
    private var semGravar = false
    init(primeiraVez: Void) { semGravar = true; marca = nil; escolhido = nil }
    #else
    private let demo = false
    private let semGravar = false
    #endif

    var conectado: Bool { (demo || sessao != nil) && !valores.isEmpty }
    var ligado: Bool { valores["Pow"] == 1 }
    var temperatura: Int { valores["SetTem"] ?? 24 }
    var modo: Modo? { Modo(rawValue: valores["Mod"] ?? 0) }
    var faixa: ClosedRange<Int> {
        let minimo = valores["Min"] ?? 16
        return minimo...max(minimo, valores["Max"] ?? 30)
    }
    var aparelho: Aparelho? { sessao?.aparelho }

    /// O sensor vem com 40 somados na maioria dos firmwares; 0 significa que não há sensor.
    var ambiente: Int? {
        guard let t = valores["TemSen"], t > 0 else { return nil }
        return t > 40 ? t - 40 : t
    }

    func ativo(_ chave: String) -> Bool { (valores[chave] ?? 0) != 0 }

    // MARK: Ações

    func definirTemperatura(_ valor: Int) {
        let nova = min(faixa.upperBound, max(faixa.lowerBound, valor))
        if nova != temperatura { mudar(["SetTem": nova, "TemUn": 0]) }
    }

    func mudarVentilador(_ v: Int) { mudar(["WdSpd": v, "Tur": 0, "Quiet": 0]) }

    /// Atualiza a tela na hora e junta toques seguidos em um único comando.
    func mudar(_ novos: [String: Int]) {
        valores.merge(novos) { $1 }
        if demo { return }
        pendentes.merge(novos) { $1 }
        agendarEnvio()
    }

    func escolher(_ mac: String) {
        guard mac != aparelho?.mac else { return }
        envio?.cancel()
        pendentes = [:]
        escolhido = mac
        gravar(mac, "mac")
        sessao = nil
        valores = [:]
        Task { await atualizar() }
    }

    // MARK: Configuração

    func usarGree() {
        limpar()
        marca = .gree
        gravar("gree", "marca")
        Task { await atualizar() }
    }

    /// Só grava o código depois que a LG o aceitar.
    func conectarLG(codigo: String, pais: String) async {
        guard !buscando else { return }
        buscando = true
        erro = nil
        do {
            let api = ThinQ(codigo: codigo, pais: pais)
            let lista = try await naFila { try api.aparelhos() }
            guard !lista.isEmpty else { throw ErroLG(codigo: "sem-ar", mensagem: "") }
            limpar()
            marca = .lg
            codigoLG = codigo
            gravar("lg", "marca")
            gravar(pais, "paisLG")
            if !semGravar { Cofre.guardar(codigo) }
            paisLG = pais
        } catch {
            self.erro = mensagem(error)
        }
        buscando = false
        if marca == .lg { await atualizar() }
    }

    /// Esquece o aparelho e volta para a escolha da marca.
    func trocar() {
        if marca == .lg, !semGravar { Cofre.apagar() }
        limpar()
        marca = nil
        codigoLG = nil
        gravar(nil, "marca")
    }

    private var paisLG = UserDefaults.standard.string(forKey: "paisLG") ?? "BR"

    private func limpar() {
        envio?.cancel()
        pendentes = [:]
        sessao = nil
        valores = [:]
        aparelhos = []
        escolhido = nil
        gravar(nil, "mac")
        configurandoLG = false
        recursos = Recursos()
    }

    private func gravar(_ v: String?, _ chave: String) {
        if !semGravar { UserDefaults.standard.set(v, forKey: chave) }
    }

    // MARK: Leitura

    /// A LG limita a quantidade de pedidos; por isso o LG é consultado com menos frequência.
    func atualizarSePreciso(_ gree: Double, lg: Double) async {
        guard marca != .lg || Date().timeIntervalSince(ultimaLeitura) >= lg else { return }
        await atualizar()
    }

    func atualizar() async {
        guard marca != nil, !demo, !buscando, !enviando, pendentes.isEmpty else { return }
        buscando = true
        ultimaLeitura = Date()
        let marcaPedida = marca
        defer { buscando = false }
        do {
            let s = try await conectar()
            let lidos: [String: Int]
            do {
                lidos = try await naFila { try s.estado() }
            } catch {
                // O ar pode ter mudado de IP ou reiniciado: procura e pareia de novo.
                guard sessao?.aparelho == s.aparelho else { return }
                // No LG não há o que procurar de novo, e cada pedido conta no limite.
                if marca == .lg { throw error }
                sessao = nil
                let nova = try await conectar()
                lidos = try await naFila { try nova.estado() }
            }
            // Um toque ou troca de aparelho durante a leitura vale mais que ela.
            guard pendentes.isEmpty, !enviando, sessao?.aparelho.mac == s.aparelho.mac else { return }
            valores = lidos
            erro = nil
        } catch {
            guard marca == marcaPedida else { return }
            // Uma falha passageira na nuvem da LG não derruba a tela; um código recusado, sim.
            if marca != .lg || (error as? ErroLG)?.acessoNegado == true { sessao = nil }
            erro = mensagem(error)
        }
    }

    // MARK: Interno

    private func agendarEnvio() {
        envio?.cancel()
        envio = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await enviarPendentes()
        }
    }

    private func enviarPendentes() async {
        guard !enviando, !pendentes.isEmpty else { return }
        enviando = true
        let marcaPedida = marca
        let lote = pendentes
        pendentes = [:]
        var falha: String?
        do {
            let s = try await conectar()
            try await naFila { try s.enviar(lote) }
        } catch {
            if marca != .lg { sessao = nil }
            falha = mensagem(error)
        }
        enviando = false
        guard marca == marcaPedida else { return }
        if pendentes.isEmpty {
            // A nuvem da LG demora a refletir o comando; ler logo faria a tela voltar atrás.
            if marca == .lg {
                ultimaLeitura = Date()
                try? await Task.sleep(for: .seconds(3))
                guard pendentes.isEmpty, !enviando else { return }
            }
            // Relê para a tela mostrar o que o ar de fato aceitou.
            await atualizar()
            if let falha, erro == nil { erro = "O último comando pode não ter chegado. \(falha)" }
        } else {
            agendarEnvio()
        }
    }

    private func conectar() async throws -> any Ar {
        if let sessao { return sessao }
        let marcaPedida = marca
        var api: ThinQ?
        if marca == .lg {
            guard let codigo = codigoLG ?? Cofre.ler() else { throw ErroLG(codigo: "1302", mensagem: "") }
            codigoLG = codigo
            api = ThinQ(codigo: codigo, pais: paisLG)
        }
        let lista = try await naFila { [api] in try api?.aparelhos() ?? Gree.procurar() }
        guard marca == marcaPedida else { throw CancellationError() }
        if !lista.isEmpty { aparelhos = lista }
        let alvo = escolhido.map { mac in lista.first { $0.mac == mac } } ?? lista.first
        guard let alvo else { throw marca == .lg ? ErroLG(codigo: "sem-ar", mensagem: "") : ErroGree.semResposta }
        let nova: any Ar = try await naFila { [api] in
            if let api { return try ArLG(alvo, api: api) }
            return try Gree.parear(alvo)
        }
        guard marca == marcaPedida, escolhido == nil || escolhido == alvo.mac else { throw ErroGree.semResposta }
        sessao = nova
        recursos = nova.recursos
        return nova
    }

    private func naFila<T>(_ f: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in fila.async { c.resume(with: Result(catching: f)) } }
    }

    private func mensagem(_ e: Error) -> String {
        if case ErroGree.semResposta = e {
            return "Confira se o ar está na tomada e se o Mac está no mesmo Wi-Fi."
        }
        if case ErroGree.rede(let c) = e, c == EHOSTUNREACH {
            return "Libere o Ar no Mac em Ajustes do Sistema > Privacidade e Segurança > Rede Local."
        }
        return e.localizedDescription
    }
}
