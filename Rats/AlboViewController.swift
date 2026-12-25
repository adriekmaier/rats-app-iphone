import UIKit
import WebKit

/// A tela "Albo": abre o Albo por cima da Mesa, com Fechar. O login do Albo fica guardado no app (mesmo armazenamento
/// das telas da Ratoeira). Depois de entrar, pega a chave de captura do próprio Albo, pro "Guardar no Albo" do
/// Compartilhar funcionar sem abrir nada.
final class AlboViewController: UIViewController {
    let web = WKWebView(frame: .zero, configuration: Config.novaConfiguracao())
    private var obsTitulo: NSKeyValueObservation?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        navigationItem.title = "Albo"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"), primaryAction: UIAction { [weak self] _ in self?.pedirEndereco() })
        obsTitulo = web.observe(\.title, options: [.new]) { [weak self] w, _ in
            if let t = w.title, !t.isEmpty { self?.navigationItem.title = t }
        }
        if let u = Albo.endereco { web.load(URLRequest(url: u)) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if Albo.endereco == nil && presentedViewController == nil { pedirEndereco() }
    }

    private func pedirEndereco() {
        let a = UIAlertController(title: "Endereço do Albo",
                                  message: "Digita o endereço do teu Albo. Só precisa uma vez.",
                                  preferredStyle: .alert)
        a.addTextField { t in
            t.placeholder = "albo.exemplo.com"
            t.text = Albo.endereco?.host
            t.keyboardType = .URL
            t.autocapitalizationType = .none
            t.autocorrectionType = .no
        }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { [weak self] _ in
            if Albo.endereco == nil { self?.dismiss(animated: true) }
        })
        a.addAction(UIAlertAction(title: "Abrir", style: .default) { [weak self, weak a] _ in
            guard let self else { return }
            if Albo.guardarEndereco(a?.textFields?.first?.text ?? ""), let u = Albo.endereco {
                self.web.load(URLRequest(url: u))
            } else {
                self.pedirEndereco()
            }
        })
        present(a, animated: true)
    }

    /// Com o login feito, a rota devolve a chave de captura; sem login, 401 e nada muda.
    private func pegarChave() {
        guard Albo.ehDoAlbo(web.url), web.url?.path.hasPrefix("/login") == false else { return }
        let js = """
            const r = await fetch('/api/captura/chave', { credentials: 'same-origin', cache: 'no-store' });
            if (!r.ok) return null;
            const j = await r.json();
            return typeof j.chave === 'string' ? j.chave : null;
            """
        web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .defaultClient) { resultado in
            if case .success(let v) = resultado, let chave = v as? String { Albo.guardarChave(chave) }
        }
    }
}

extension AlboViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
        switch url.scheme?.lowercased() {
        case "http", "https": break
        case "about", "blob", "data", "javascript": return decisionHandler(.allow)
        default:
            MesaViewController.abrirFora(url)
            return decisionHandler(.cancel)
        }
        let principal = navigationAction.targetFrame?.isMainFrame ?? true
        // link pra fora do Albo (o post original no Instagram, um site): abre no app certo / Safari
        if principal, !Albo.ehDoAlbo(url), navigationAction.navigationType == .linkActivated {
            MesaViewController.abrirFora(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pegarChave()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension AlboViewController: WKUIDelegate {
    /// target=_blank: dentro do Albo abre aqui mesmo; fora, no Safari.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            if Albo.ehDoAlbo(u) { webView.load(URLRequest(url: u)) } else { MesaViewController.abrirFora(u) }
        }
        return nil
    }
}
