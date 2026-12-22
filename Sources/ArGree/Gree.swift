import CommonCrypto
import CryptoKit
import Foundation

/// Protocolo local dos ares Gree: JSON criptografado via UDP na porta 7000.
/// Firmwares antigos usam AES-ECB; os novos, AES-GCM.
enum Cifra: String {
    case ecb, gcm

    var chavePadrao: String {
        switch self {
        case .ecb: return "a3K8Bx%2r8Y7#xDh"
        case .gcm: return "{yxAHAY_Lm6pbC/<"
        }
    }

    private static let nonce = Data([0x54, 0x40, 0x78, 0x44, 0x49, 0x67, 0x5a, 0x51, 0x6c, 0x5e, 0x63, 0x13])
    private static let aad = Data("qualcomm-test".utf8)

    func cifrar(_ dados: Data, chave: String) throws -> (pack: Data, tag: Data?) {
        switch self {
        case .ecb:
            return (try Self.aesECB(dados, chave: chave, operacao: kCCEncrypt), nil)
        case .gcm:
            let caixa = try AES.GCM.seal(dados, using: SymmetricKey(data: Data(chave.utf8)),
                                         nonce: AES.GCM.Nonce(data: Self.nonce), authenticating: Self.aad)
            return (caixa.ciphertext, caixa.tag)
        }
    }

    func decifrar(_ pack: Data, tag: Data?, chave: String) throws -> Data {
        switch self {
        case .ecb:
            return try Self.aesECB(pack, chave: chave, operacao: kCCDecrypt)
        case .gcm:
            guard let tag else { throw ErroGree.respostaInvalida }
            let caixa = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: Self.nonce), ciphertext: pack, tag: tag)
            return try AES.GCM.open(caixa, using: SymmetricKey(data: Data(chave.utf8)), authenticating: Self.aad)
        }
    }

    private static func aesECB(_ dados: Data, chave: String, operacao: Int) throws -> Data {
        let k = Array(chave.utf8), entrada = [UInt8](dados)
        var saida = [UInt8](repeating: 0, count: entrada.count + kCCBlockSizeAES128)
        var n = 0
        let status = CCCrypt(CCOperation(operacao), CCAlgorithm(kCCAlgorithmAES),
                             CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                             k, k.count, nil, entrada, entrada.count, &saida, saida.count, &n)
        guard status == kCCSuccess else { throw ErroGree.respostaInvalida }
        return Data(saida.prefix(n))
    }
}

enum ErroGree: LocalizedError {
    case semResposta, respostaInvalida, rede(Int32)

    var errorDescription: String? {
        switch self {
        case .semResposta: return "O ar não respondeu."
        case .respostaInvalida: return "O ar enviou uma resposta inesperada."
        case .rede(let codigo): return "Falha de rede: \(String(cString: strerror(codigo)))."
        }
    }
}

struct Aparelho: Identifiable, Hashable {
    let mac: String
    let nome: String
    let ip: String
    var id: String { mac }
}

struct Sessao {
    let aparelho: Aparelho
    let cifra: Cifra
    let chave: String
}

/// Chamadas bloqueantes; use fora da thread principal.
enum Gree {
    typealias JSON = [String: Any]

    static let colunas = ["Pow", "Mod", "SetTem", "WdSpd", "SwUpDn", "SwingLfRig",
                          "Lig", "Tur", "Quiet", "SwhSlp", "TemUn", "TemSen"]

    // MARK: Operações

    static func procurar(segundos: Double = 2) throws -> [Aparelho] {
        let s = try Soquete()
        var achados: [String: Aparelho] = [:]
        var ultimoErro: Error?
        var enviou = false
        for alvo in enderecosDeBroadcast() {
            do { try s.enviar(Data(#"{"t":"scan"}"#.utf8), para: alvo); enviou = true } catch { ultimoErro = error }
        }
        if !enviou, let ultimoErro { throw ultimoErro }

        let fim = Date().addingTimeInterval(segundos)
        while true {
            let resta = fim.timeIntervalSinceNow
            guard resta > 0, let (dados, ip) = try s.receber(segundos: resta) else { break }
            for cifra in [Cifra.ecb, .gcm] {
                guard let d = try? abrir(dados, cifra: cifra, chave: cifra.chavePadrao) else { continue }
                guard let mac = (d["mac"] as? String) ?? (d["cid"] as? String), !mac.isEmpty else { continue }
                let nome = (d["name"] as? String) ?? ""
                achados[mac] = Aparelho(mac: mac, nome: nome.isEmpty ? "Ar \(mac.suffix(4))" : nome, ip: ip)
                break
            }
        }
        return achados.values.sorted { $0.mac < $1.mac }
    }

    static func parear(_ a: Aparelho) throws -> Sessao {
        var ultimo: Error = ErroGree.semResposta
        for cifra in [Cifra.gcm, .ecb, .gcm, .ecb] {
            do {
                let r = try pedir(["mac": a.mac, "t": "bind", "uid": 0], a: a, cifra: cifra,
                                  chave: cifra.chavePadrao, i: 1, tentativas: 1)
                if let chave = r["key"] as? String { return Sessao(aparelho: a, cifra: cifra, chave: chave) }
            } catch { ultimo = error }
        }
        throw ultimo
    }

    static func estado(_ s: Sessao) throws -> [String: Int] {
        let r = try pedir(["mac": s.aparelho.mac, "t": "status", "cols": colunas], a: s.aparelho,
                          cifra: s.cifra, chave: s.chave)
        return pares(r["cols"], r["dat"])
    }

    static func enviar(_ valores: [String: Int], _ s: Sessao) throws {
        let ordem = valores.keys.sorted()
        let r = try pedir(["t": "cmd", "opt": ordem, "p": ordem.map { valores[$0]! }], a: s.aparelho,
                          cifra: s.cifra, chave: s.chave)
        guard (r["r"] as? Int) == 200 else { throw ErroGree.respostaInvalida }
    }

    // MARK: Mensagens

    private static func pares(_ nomes: Any?, _ valores: Any?) -> [String: Int] {
        guard let nomes = nomes as? [String], let valores = valores as? [Any] else { return [:] }
        var r: [String: Int] = [:]
        for (n, v) in zip(nomes, valores) { if let v = v as? Int { r[n] = v } }
        return r
    }

    /// Um soquete novo por tentativa: respostas atrasadas de outro pedido nunca se misturam.
    private static func pedir(_ corpo: JSON, a: Aparelho, cifra: Cifra, chave: String,
                              i: Int = 0, tentativas: Int = 3) throws -> JSON {
        let (pack, tag) = try cifra.cifrar(json(corpo), chave: chave)
        var envelope: JSON = ["cid": "app", "i": i, "t": "pack", "uid": 0, "tcid": a.mac,
                              "pack": pack.base64EncodedString()]
        if let tag { envelope["tag"] = tag.base64EncodedString() }
        let dados = try json(envelope)

        for _ in 0..<tentativas {
            let s = try Soquete()
            try s.enviar(dados, para: a.ip)
            if let (resposta, _) = try s.receber(segundos: 1.5) {
                return try abrir(resposta, cifra: cifra, chave: chave)
            }
        }
        throw ErroGree.semResposta
    }

    private static func json(_ o: JSON) throws -> Data {
        try JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes)
    }

    private static func abrir(_ dados: Data, cifra: Cifra, chave: String) throws -> JSON {
        guard let o = try JSONSerialization.jsonObject(with: dados) as? JSON,
              let pack = (o["pack"] as? String).flatMap({ Data(base64Encoded: $0) }) else {
            throw ErroGree.respostaInvalida
        }
        let tag = (o["tag"] as? String).flatMap { Data(base64Encoded: $0) }
        let claro = try cifra.decifrar(pack, tag: tag, chave: chave)
        guard let r = try JSONSerialization.jsonObject(with: claro) as? JSON else { throw ErroGree.respostaInvalida }
        return r
    }

    private static func enderecosDeBroadcast() -> [String] {
        var r: Set<String> = ["255.255.255.255"]
        var lista: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&lista) == 0 else { return Array(r) }
        defer { freeifaddrs(lista) }
        var p = lista
        while let i = p?.pointee {
            defer { p = i.ifa_next }
            guard i.ifa_flags & UInt32(IFF_BROADCAST) != 0, let end = i.ifa_dstaddr,
                  i.ifa_addr?.pointee.sa_family == UInt8(AF_INET) else { continue }
            r.insert(end.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { String(cString: inet_ntoa($0.pointee.sin_addr)) })
        }
        return Array(r)
    }
}

private final class Soquete {
    private let fd: Int32

    init() throws {
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { throw ErroGree.rede(errno) }
        var sim: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &sim, socklen_t(MemoryLayout<Int32>.size))
    }

    deinit { close(fd) }

    func enviar(_ dados: Data, para ip: String) throws {
        var destino = sockaddr_in()
        destino.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destino.sin_family = sa_family_t(AF_INET)
        destino.sin_port = UInt16(7000).bigEndian
        destino.sin_addr.s_addr = inet_addr(ip)
        let n = dados.withUnsafeBytes { b in
            withUnsafePointer(to: &destino) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, b.baseAddress, b.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        if n < 0 { throw ErroGree.rede(errno) }
    }

    func receber(segundos: Double) throws -> (Data, String)? {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&p, 1, Int32(segundos * 1000)) > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 8192)
        var origem = sockaddr_in()
        var tam = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &origem) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &tam) }
        }
        guard n >= 0 else { throw ErroGree.rede(errno) }
        return (Data(buffer.prefix(n)), String(cString: inet_ntoa(origem.sin_addr)))
    }
}
