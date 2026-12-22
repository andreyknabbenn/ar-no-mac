import AppKit
import Combine
import SwiftUI

/// Ícone na barra de menus e a janela do painel. É feita à mão porque a janela do MenuBarExtra
/// não deixa trocar o arredondamento.
@MainActor
final class Barra: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let controle: Controle
    private(set) var painel: NSPanel?
    private(set) var item: NSStatusItem!
    private var mudancas: AnyCancellable?
    private var cliquesFora: Any?

    init(_ controle: Controle) { self.controle = controle }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(alternar)
        item.button?.imagePosition = .imageLeading
        // O aviso chega antes da mudança; o próximo ciclo já lê os valores novos.
        mudancas = controle.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.atualizarIcone() }
        }
        atualizarIcone()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(fechar),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    private func atualizarIcone() {
        let ativo = controle.conectado && controle.ligado
        item.button?.image = NSImage(systemSymbolName: ativo ? controle.modo?.icone ?? "air.conditioner.horizontal" : "air.conditioner.horizontal",
                                     accessibilityDescription: "Ar-condicionado")
        item.button?.title = ativo ? "\(controle.temperatura)°" : ""
    }

    @objc private func alternar() { painel == nil ? abrir() : fechar() }

    private func abrir() {
        let p = Janela(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let conteudo = NSHostingController(rootView: Painel(c: controle))
        conteudo.sizingOptions = .preferredContentSize
        p.contentViewController = conteudo
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.aoCancelar = { [weak self] in self?.fechar() }
        p.setContentSize(conteudo.view.fittingSize)
        p.delegate = self
        painel = p
        posicionar()
        p.makeKeyAndOrderFront(nil)
        p.invalidateShadow()
        DispatchQueue.main.async { [weak self] in self?.item.button?.highlight(self?.painel != nil) }
        cliquesFora = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.fechar() }
        }
    }

    @objc private func fechar() {
        guard let p = painel else { return }
        painel = nil
        if let cliquesFora { NSEvent.removeMonitor(cliquesFora) }
        cliquesFora = nil
        p.delegate = nil
        p.orderOut(nil)
        // Solta a tela para ela parar de consultar o ar enquanto está fechada.
        p.contentViewController = nil
        item.button?.highlight(false)
    }

    func windowDidResize(_ n: Notification) {
        posicionar()
        painel?.invalidateShadow()
    }

    /// Centraliza sob o ícone, sem sair da tela.
    private func posicionar() {
        guard let p = painel, let b = item.button, let jb = b.window else { return }
        let icone = jb.convertToScreen(b.convert(b.bounds, to: nil))
        let tela = (jb.screen ?? NSScreen.main)?.visibleFrame ?? icone
        let x = min(max(icone.midX - p.frame.width / 2, tela.minX + 8), tela.maxX - p.frame.width - 8)
        p.setFrameTopLeftPoint(.init(x: x, y: icone.minY - 6))
    }

    private final class Janela: NSPanel {
        var aoCancelar: (() -> Void)?
        override var canBecomeKey: Bool { true }
        /// Sem menu Editar, os atalhos de texto não chegariam aos campos.
        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            if e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               let acao = ["v": #selector(NSText.paste(_:)), "c": #selector(NSText.copy(_:)),
                           "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:))][e.charactersIgnoringModifiers ?? ""],
               NSApp.sendAction(acao, to: nil, from: self) { return true }
            return super.performKeyEquivalent(with: e)
        }
        override func cancelOperation(_ sender: Any?) { aoCancelar?() }
    }
}
