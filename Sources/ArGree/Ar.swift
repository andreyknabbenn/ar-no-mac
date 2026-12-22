import Foundation

enum Marca: String, CaseIterable, Identifiable {
    case gree, lg
    var id: String { rawValue }
    var nome: String { self == .gree ? "Gree" : "LG" }
}

/// Um interruptor de "Outras funções".
struct Extra: Identifiable {
    let nome: String
    /// Nome curto, para o resumo com a lista fechada. Vazio não entra no resumo.
    let curto: String
    let chave: String
    var ligado = 1
    var desliga: [String] = []
    var id: String { chave }
}

/// O que o aparelho sabe fazer. A tela só mostra isto.
struct Recursos {
    var modos = Modo.allCases
    /// 0 é automático.
    var velocidades = Array(0...5)
    var extras = [Extra(nome: "Turbo", curto: "Turbo", chave: "Tur", desliga: ["Quiet"]),
                  Extra(nome: "Silencioso", curto: "Silencioso", chave: "Quiet", ligado: 2, desliga: ["Tur"]),
                  Extra(nome: "Oscilar na vertical", curto: "Oscilar", chave: "SwUpDn"),
                  Extra(nome: "Modo sono", curto: "Sono", chave: "SwhSlp"),
                  Extra(nome: "Luz do visor", curto: "", chave: "Lig")]
}

/// Um ar conectado. Os valores usam os nomes do protocolo Gree em todas as marcas:
/// Pow, Mod, SetTem, WdSpd, TemSen (ambiente + 40) e as chaves dos extras. Min e Max são opcionais.
/// As chamadas bloqueiam; use fora da thread principal.
protocol Ar {
    var aparelho: Aparelho { get }
    var recursos: Recursos { get }
    func estado() throws -> [String: Int]
    func enviar(_ valores: [String: Int]) throws
}

extension Sessao: Ar {
    var recursos: Recursos { Recursos() }
    func estado() throws -> [String: Int] { try Gree.estado(self) }
    func enviar(_ valores: [String: Int]) throws { try Gree.enviar(valores, self) }
}
