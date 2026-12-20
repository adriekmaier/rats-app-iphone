import UIKit
import LocalAuthentication

/// Face ID ao abrir. Liga e desliga em Ajustes do iPhone › Rats (padrão: ligado, pede depois de 1 minuto fora).
/// Com ela ligada, a tela fica coberta na troca de apps, pra o conteúdo não aparecer na miniatura.
final class Trava {
    static let shared = Trava()

    private var janela: UIWindow?
    private var saiuEm: Date?
    private var trancado = false
    private var pedirSozinho = false
    private var autenticando = false

    private var ligada: Bool { UserDefaults.standard.bool(forKey: "trava_ligada") }
    private var espera: TimeInterval { UserDefaults.standard.double(forKey: "trava_minutos") * 60 }

    func comecar() {
        UserDefaults.standard.register(defaults: ["trava_ligada": true, "trava_minutos": 1.0])
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(vaiSair), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(saiu), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(vaiVoltar), name: UIApplication.willEnterForegroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(voltou), name: UIApplication.didBecomeActiveNotification, object: nil)
        if ligada {
            trancado = true
            pedirSozinho = true
            mostrarCapa()
        }
    }

    @objc private func vaiSair() {
        if ligada && !autenticando { mostrarCapa() }
    }

    @objc private func saiu() {
        saiuEm = Date()
    }

    @objc private func vaiVoltar() {
        guard ligada, let s = saiuEm else { return }
        if Date().timeIntervalSince(s) >= espera {
            trancado = true
            pedirSozinho = true
        }
    }

    @objc private func voltou() {
        if autenticando { return }
        guard ligada, trancado else { return esconderCapa() }
        if pedirSozinho {
            pedirSozinho = false
            mostrarCapa()
            autenticar()
        } else {
            mostrarCapa(comBotao: true)
        }
    }

    fileprivate func autenticar() {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Agora não"
        var erro: NSError?
        // iPhone sem código nem Face ID: não tem como trancar
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &erro) else {
            trancado = false
            return esconderCapa()
        }
        autenticando = true
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Destravar o Rats") { [weak self] ok, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.autenticando = false
                if ok {
                    self.trancado = false
                    self.esconderCapa()
                } else {
                    (self.janela?.rootViewController as? CapaViewController)?.mostrarBotao()
                }
            }
        }
    }

    private func mostrarCapa(comBotao: Bool = false) {
        if janela == nil {
            let j = UIWindow(frame: UIScreen.main.bounds)
            j.windowLevel = .alert + 1
            j.rootViewController = CapaViewController()
            janela = j
        }
        let capa = janela?.rootViewController as? CapaViewController
        if comBotao { capa?.mostrarBotao() } else { capa?.esconderBotao() }
        janela?.isHidden = false
    }

    private func esconderCapa() {
        janela?.isHidden = true
    }
}

private final class CapaViewController: UIViewController {
    private let botao = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let fundo = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        fundo.frame = view.bounds
        fundo.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(fundo)

        let icone = UIImageView(image: UIImage(systemName: "lock.fill"))
        icone.tintColor = .secondaryLabel
        icone.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .regular)
        let titulo = UILabel()
        titulo.text = "Rats"
        titulo.font = .preferredFont(forTextStyle: .title2)
        var cfg = UIButton.Configuration.filled()
        cfg.title = "Destravar"
        cfg.image = UIImage(systemName: "faceid")
        cfg.imagePadding = 8
        cfg.cornerStyle = .capsule
        botao.configuration = cfg
        botao.addAction(UIAction { _ in Trava.shared.autenticar() }, for: .touchUpInside)
        botao.isHidden = true

        let pilha = UIStackView(arrangedSubviews: [icone, titulo, botao])
        pilha.axis = .vertical
        pilha.alignment = .center
        pilha.spacing = 16
        pilha.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pilha)
        NSLayoutConstraint.activate([
            pilha.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pilha.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    func mostrarBotao() { loadViewIfNeeded(); botao.isHidden = false }
    func esconderBotao() { loadViewIfNeeded(); botao.isHidden = true }
}
