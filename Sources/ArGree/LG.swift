import Foundation
import Security

struct ErroLG: LocalizedError {
    let codigo: String
    let mensagem: String

    /// O código de acesso não vale mais (ou nunca valeu).
    var acessoNegado: Bool { ["1103", "1218", "1302", "1303", "1308"].contains(codigo) }

    var errorDescription: String? {
        switch codigo {
        case "1103", "1218", "1302", "1303": return "A LG não aceitou o código de acesso. Confira se ele foi copiado inteiro e se o país é o mesmo da sua conta."
        case "1308": return "Esse código de acesso não tem permissão para controlar o ar. Gere outro marcando todas as permissões."
        case "1304": return "Abra o app LG ThinQ e aceite os termos de uso."
        case "1222": return "O ar está sem conexão. Confira se ele está na tomada e no Wi-Fi."
        case "1306": return "A LG limitou os pedidos por enquanto. Espere um pouco e tente de novo."
        case "1307", "1310": return "A LG não aceitou esse país. Escolha o mesmo país da sua conta LG."
        case "1219", "1220", "1221", "2101", "2201", "2202": return "A LG não permite controlar isso neste modelo."
        case "2301"..."2305": return "O ar não aceita esse comando no estado atual."
        case "sem-ar": return "Não há ar-condicionado nesta conta. Confira se ele aparece no app LG ThinQ."
        case "rede": return "Sem resposta da LG. Confira a internet."
        default: return "A LG respondeu com um erro (\(codigo)): \(mensagem)"
        }
    }
}

/// API oficial LG ThinQ Connect. Passa pela internet e usa o código de acesso pessoal da conta.
struct ThinQ {
    typealias JSON = [String: Any]

    let codigo: String
    let pais: String

    static let paginaDoCodigo = URL(string: "https://connect-pat.lgthinq.com")!
    /// Chave pública do SDK oficial da LG, igual para todo mundo.
    private static let chaveDoSDK = "v6GFvkweNo7DK7yD3ylIZ9w52aKBU0eJ7wLXkSR3"
    private static let asia = Set("AU BD CN HK ID IN JP KH KR LA LK MM MY NP NZ PH SG TH TW VN".split(separator: " ").map(String.init))
    private static let americas = Set("AG AR AW BB BO BR BS BZ CA CL CO CR CU DM DO EC GD GT GY HN HT JM KN LC MX NI PA PE PR PY SR SV TT US UY VC VE".split(separator: " ").map(String.init))

    private static let cliente: String = {
        if let c = UserDefaults.standard.string(forKey: "clienteLG") { return c }
        let c = "thinq-open-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(c, forKey: "clienteLG")
        return c
    }()

    private var base: String {
        #if DEBUG
        if let u = ProcessInfo.processInfo.environment["LG_URL"] { return u }
        #endif
        let regiao = Self.asia.contains(pais) ? "kic" : Self.americas.contains(pais) ? "aic" : "eic"
        return "https://api-\(regiao).lgthinq.com"
    }

    func aparelhos() throws -> [Aparelho] {
        let lista = try pedir("GET", "devices") as? [JSON] ?? []
        return lista.compactMap { d in
            guard let id = d["deviceId"] as? String, let info = d["deviceInfo"] as? JSON,
                  info["deviceType"] as? String == "DEVICE_AIR_CONDITIONER" else { return nil }
            return Aparelho(mac: id, nome: info["alias"] as? String ?? "Ar LG", ip: "")
        }
    }

    func pedir(_ metodo: String, _ caminho: String, _ corpo: JSON? = nil) throws -> Any? {
        var r = URLRequest(url: URL(string: "\(base)/\(caminho)")!, timeoutInterval: 15)
        r.httpMethod = metodo
        let idMensagem = withUnsafeBytes(of: UUID().uuid) { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").dropLast(2)
        for (k, v) in ["Authorization": "Bearer \(codigo)", "x-country": pais, "x-message-id": String(idMensagem),
                       "x-client-id": Self.cliente, "x-api-key": Self.chaveDoSDK, "x-service-phase": "OP"] {
            r.setValue(v, forHTTPHeaderField: k)
        }
        if let corpo {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("true", forHTTPHeaderField: "x-conditional-control")
            r.httpBody = try JSONSerialization.data(withJSONObject: corpo)
        }

        var dados: Data?, status = 0
        let fim = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, resposta, _ in
            dados = d
            status = (resposta as? HTTPURLResponse)?.statusCode ?? 0
            fim.signal()
        }.resume()
        fim.wait()

        guard status != 0 else { throw ErroLG(codigo: "rede", mensagem: "") }
        let o = dados.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? JSON
        guard (200..<300).contains(status) else {
            let e = o?["error"] as? JSON
            throw ErroLG(codigo: e?["code"] as? String ?? "HTTP \(status)", mensagem: e?["message"] as? String ?? "sem detalhes")
        }
        return o?["response"]
    }
}

/// Um ar LG. O perfil diz o que o modelo aceita.
final class ArLG: Ar {
    typealias JSON = ThinQ.JSON

    let aparelho: Aparelho
    let recursos: Recursos
    private let api: ThinQ
    private let perfil: JSON
    /// "windStrengthDetail" tem mais níveis e, quando existe, é o preferido.
    private let campoVento: String
    /// Posição 0 é o automático; vazio quando o nível não existe no modelo.
    private let ventos: [String]
    private var modoAtual: String?

    private static let modos: [(Modo, String)] = [(.automatico, "AUTO"), (.resfriar, "COOL"), (.desumidificar, "AIR_DRY"),
                                                  (.ventilar, "FAN"), (.aquecer, "HEAT")]
    private static let niveis = ["SLOW_LOW", "SLOW", "LOW", "LOW_MID", "MID", "MID_HIGH", "HIGH", "POWER"]

    init(_ a: Aparelho, api: ThinQ) throws {
        aparelho = a
        self.api = api
        let resposta = try api.pedir("GET", "devices/\(a.mac)/profile") as? JSON
        // Aparelhos com várias unidades mandam uma lista; usamos a primeira.
        let p = (resposta?["property"] as? JSON) ?? (resposta?["property"] as? [JSON])?.first ?? [:]
        perfil = p

        let aceitos = Self.escrita(p, "airConJobMode", "currentJobMode") as? [String] ?? []
        campoVento = Self.escrita(p, "airFlow", "windStrengthDetail") != nil ? "windStrengthDetail" : "windStrength"
        let v = Self.escrita(p, "airFlow", campoVento) as? [String] ?? []
        let auto = v.contains("AUTO") ? "AUTO" : v.contains("NATURE") ? "NATURE" : ""
        let niveis = [auto] + Self.niveis.filter(v.contains)
        ventos = niveis

        var r = Recursos()
        r.modos = Self.modos.filter { aceitos.contains($0.1) }.map(\.0)
        r.velocidades = niveis.indices.filter { !niveis[$0].isEmpty }
        r.extras = [("windDirection", "rotateUpDown", Extra(nome: "Oscilar na vertical", curto: "Oscilar", chave: "SwUpDn")),
                    ("windDirection", "rotateLeftRight", Extra(nome: "Oscilar na horizontal", curto: "Lados", chave: "SwingLfRig")),
                    ("powerSave", "powerSaveEnabled", Extra(nome: "Economia de energia", curto: "Economia", chave: "Eco")),
                    ("display", "light", Extra(nome: "Luz do visor", curto: "", chave: "Lig"))]
            .filter { Self.escrita(p, $0.0, $0.1) != nil }.map(\.2)
        recursos = r
    }

    func estado() throws -> [String: Int] {
        let bruto = try api.pedir("GET", "devices/\(aparelho.mac)/state")
        guard let e = (bruto as? JSON) ?? (bruto as? [JSON])?.first else { throw ErroLG(codigo: "vazio", mensagem: "estado sem dados") }
        func campo(_ r: String, _ k: String) -> Any? { (e[r] as? JSON)?[k] }

        var v: [String: Int] = [:]
        v["Pow"] = campo("operation", "airConOperationMode") as? String == "POWER_ON" ? 1 : 0
        modoAtual = campo("airConJobMode", "currentJobMode") as? String
        // Modos que só a LG tem, como purificar o ar, ficam sem nenhum botão marcado.
        v["Mod"] = Self.modos.first { $0.1 == modoAtual }?.0.rawValue ?? -1
        if let vento = campo("airFlow", campoVento) as? String { v["WdSpd"] = ventos.firstIndex(of: vento) ?? -1 }

        let t = Self.emCelsius(e["temperatureInUnits"]) ?? Self.emCelsius(e["temperature"]) ?? [:]
        if let alvo = Self.numero(t["targetTemperature"]) ?? Self.numero(t[campoEspecifico]) { v["SetTem"] = alvo }
        if let ambiente = Self.numero(t["currentTemperature"]) { v["TemSen"] = ambiente + 40 }
        if let f = alvoEditavel()?.faixa { v["Min"] = f.lowerBound; v["Max"] = f.upperBound }

        if let b = campo("windDirection", "rotateUpDown") as? Bool { v["SwUpDn"] = b ? 1 : 0 }
        if let b = campo("windDirection", "rotateLeftRight") as? Bool { v["SwingLfRig"] = b ? 1 : 0 }
        if let b = campo("powerSave", "powerSaveEnabled") as? Bool { v["Eco"] = b ? 1 : 0 }
        if let s = campo("display", "light") as? String { v["Lig"] = s == "ON" ? 1 : 0 }
        return v
    }

    /// A LG aceita um recurso por comando, e alguns só depois que o anterior fez efeito.
    func enviar(_ v: [String: Int]) throws {
        var fila: [(JSON, espera: Bool)] = []
        if let p = v["Pow"] {
            fila.append((["operation": ["airConOperationMode": p == 1 ? "POWER_ON" : "POWER_OFF"]], true))
            if p == 0 { return try despachar(fila) }
        }
        if let m = v["Mod"], let nome = Self.modos.first(where: { $0.0.rawValue == m })?.1 {
            fila.append((["airConJobMode": ["currentJobMode": nome]], true))
            modoAtual = nome
        }
        if let t = v["SetTem"] {
            guard let alvo = alvoEditavel() else { throw ErroLG(codigo: "2305", mensagem: "temperatura") }
            let valor = min(alvo.faixa.upperBound, max(alvo.faixa.lowerBound, t))
            fila.append(([alvo.recurso: [alvo.campo: valor, "unit": "C"]], false))
        }
        if let w = v["WdSpd"], ventos.indices.contains(w), !ventos[w].isEmpty { fila.append((["airFlow": [campoVento: ventos[w]]], false)) }
        if let b = v["SwUpDn"] { fila.append((["windDirection": ["rotateUpDown": b != 0]], false)) }
        if let b = v["SwingLfRig"] { fila.append((["windDirection": ["rotateLeftRight": b != 0]], false)) }
        if let b = v["Eco"] { fila.append((["powerSave": ["powerSaveEnabled": b != 0]], false)) }
        if let b = v["Lig"] { fila.append((["display": ["light": b != 0 ? "ON" : "OFF"]], false)) }
        try despachar(fila)
    }

    private func despachar(_ fila: [(JSON, espera: Bool)]) throws {
        for (i, (corpo, espera)) in fila.enumerated() {
            _ = try api.pedir("POST", "devices/\(aparelho.mac)/control", corpo)
            if espera, i < fila.count - 1 { Thread.sleep(forTimeInterval: 2) }
        }
    }

    // MARK: Perfil

    private var campoEspecifico: String {
        switch modoAtual {
        case "HEAT": return "heatTargetTemperature"
        case "AUTO": return "autoTargetTemperature"
        default: return "coolTargetTemperature"
        }
    }

    /// Cada modelo libera campos diferentes; prefere o do modo atual e cai para o genérico.
    private func alvoEditavel() -> (recurso: String, campo: String, faixa: ClosedRange<Int>)? {
        for recurso in ["temperatureInUnits", "temperature"] {
            guard let campos = Self.emCelsius(perfil[recurso]) else { continue }
            for campo in [campoEspecifico, "targetTemperature"] {
                guard let f = Self.escrita(campos[campo]) as? JSON,
                      let minimo = Self.numero(f["min"]), let maximo = Self.numero(f["max"]), minimo <= maximo else { continue }
                return (recurso, campo, minimo...maximo)
            }
        }
        return nil
    }

    private static func escrita(_ p: JSON, _ recurso: String, _ campo: String) -> Any? { escrita((p[recurso] as? JSON)?[campo]) }

    /// O que o campo aceita ao escrever, ou nil se ele for só de leitura.
    private static func escrita(_ campo: Any?) -> Any? {
        guard let c = campo as? JSON, (c["mode"] as? [String])?.contains("w") == true else { return nil }
        return (c["value"] as? JSON)?["w"]
    }

    private static func emCelsius(_ o: Any?) -> JSON? {
        if let lista = o as? [JSON] { return lista.first { $0["unit"] as? String == "C" } }
        guard let unico = o as? JSON else { return nil }
        // No estado, a unidade é um texto; no perfil, uma descrição.
        return unico["unit"] as? String == "F" ? nil : unico
    }

    private static func numero(_ o: Any?) -> Int? { (o as? NSNumber).map { Int($0.doubleValue.rounded()) } }
}

/// Guarda o código de acesso nas Chaves do macOS, nunca em arquivo.
enum Cofre {
    private static let consulta: [CFString: Any] = [kSecClass: kSecClassGenericPassword,
                                                    kSecAttrService: "com.andreyknabbenn.argree.lg", kSecAttrAccount: "codigo"]
    static func ler() -> String? {
        var o: CFTypeRef?
        let q = consulta.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &o) == errSecSuccess, let d = o as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func guardar(_ codigo: String) {
        apagar()
        SecItemAdd(consulta.merging([kSecValueData: Data(codigo.utf8)]) { $1 } as CFDictionary, nil)
    }

    static func apagar() { SecItemDelete(consulta as CFDictionary) }
}
