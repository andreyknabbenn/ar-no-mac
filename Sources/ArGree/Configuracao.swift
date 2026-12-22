import SwiftUI

/// Primeira abertura (e "Trocar ar"): escolhe a marca e, no LG, pede o código de acesso.
struct Configuracao: View {
    @ObservedObject var c: Controle
    @State private var codigo = ""
    @State private var pais = Locale.current.region?.identifier ?? "BR"
    private let cor = Color(red: 0.16, green: 0.48, blue: 0.97)

    var body: some View {
        if c.configurandoLG { lg } else { marcas }
    }

    private var marcas: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Qual é o seu ar?").font(.headline)
            opcao("Gree", "Encontra o ar sozinho na rede de casa.") { c.usarGree() }
            opcao("LG", "Usa a sua conta LG ThinQ, pela internet.") { c.configurandoLG = true }
            Text("O ar já precisa estar no Wi-Fi pelo app da marca.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func opcao(_ nome: String, _ texto: String, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nome).font(.body.weight(.semibold))
                    Text(texto).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(width: 268)
            .vidro(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(ToqueDeVidro())
    }

    private var lg: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { c.configurandoLG = false } label: {
                Label("Conectar o LG", systemImage: "chevron.left").font(.headline)
            }
            .buttonStyle(.plain).accessibilityLabel("Voltar")
            passo(1, "Abra a página da LG e entre com a mesma conta do app ThinQ.")
            Button("Abrir página da LG") { NSWorkspace.shared.open(ThinQ.paginaDoCodigo) }.padding(.leading, 26)
            passo(2, "Clique em **Add new token**, dê um nome, marque todas as permissões e crie.")
            passo(3, "Copie o código e cole aqui:")
            VStack(alignment: .leading, spacing: 8) {
                SecureField("Código de acesso", text: $codigo).textFieldStyle(.roundedBorder).onSubmit(conectar)
                Picker("País da conta", selection: $pais) {
                    ForEach(Self.paises, id: \.codigo) { Text($0.nome).tag($0.codigo) }
                }
            }
            .padding(.leading, 26)
            if let erro = c.erro {
                Text(erro).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Conectar", action: conectar).keyboardShortcut(.defaultAction)
                    .disabled(limpo.isEmpty || c.buscando)
                if c.buscando { ProgressView().controlSize(.small) }
            }
            Text("O código fica guardado nas Chaves deste Mac e só é enviado para a LG.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var limpo: String { codigo.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func conectar() {
        guard !limpo.isEmpty, !c.buscando else { return }
        Task { await c.conectarLG(codigo: limpo, pais: pais) }
    }

    private func passo(_ n: Int, _ texto: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.subheadline.weight(.semibold)).frame(width: 18, height: 18).background(cor.opacity(0.35), in: Circle())
            Text(texto).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private static let paises: [(codigo: String, nome: String)] = Locale.Region.isoRegions
        .filter { $0.identifier.count == 2 && $0.subRegions.isEmpty }
        .compactMap { r in Locale.current.localizedString(forRegionCode: r.identifier).map { (r.identifier, $0) } }
        .sorted { $0.1.localizedCompare($1.1) == .orderedAscending }
}
