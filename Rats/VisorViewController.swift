import UIKit
import WebKit

/// Abre por cima da Mesa o que a Ratoeira manda abrir "em outra aba": um arquivo, um vídeo, uma página publicada.
/// Tem Fechar e Compartilhar (que baixa o arquivo e abre o compartilhar do iPhone: salvar no Fotos, mandar no WhatsApp).
final class VisorViewController: UIViewController {
    let web: WKWebView
    private let urlInicial: URL?
    private weak var mesa: MesaViewController?
    private let baixador: Baixador
    private var obsTitulo: NSKeyValueObservation?

    init(url: URL?, configuracao: WKWebViewConfiguration?, mesa: MesaViewController, baixador: Baixador) {
        self.web = WKWebView(frame: .zero, configuration: configuracao ?? Config.novaConfiguracao())
        self.urlInicial = url
        self.mesa = mesa
        self.baixador = baixador
        super.init(nibName: nil, bundle: nil)
        // já aqui: a página que pediu a janela começa a carregar nela antes do visor aparecer
        web.navigationDelegate = self
        web.uiDelegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        Config.ajustar(web)
        web.scrollView.contentInsetAdjustmentBehavior = .automatic
        web.scrollView.bounces = true
        web.isOpaque = true
        web.backgroundColor = .systemBackground
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .action, primaryAction: UIAction { [weak self] _ in
            self?.compartilhar()
        })
        obsTitulo = web.observe(\.title, options: [.new]) { [weak self] w, _ in
            self?.navigationItem.title = w.title
        }
        if let u = urlInicial { web.load(URLRequest(url: u)) }
    }

    private func compartilhar() {
        guard let u = web.url else { return }
        if Config.ehDaRatoeira(u) {
            baixador.baixarECompartilhar(u, de: self, botao: navigationItem.rightBarButtonItem)
        } else {
            let s = UIActivityViewController(activityItems: [u], applicationActivities: nil)
            s.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
            present(s, animated: true)
        }
    }
}

extension VisorViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
        if navigationAction.shouldPerformDownload { return decisionHandler(.download) }
        let principal = navigationAction.targetFrame?.isMainFrame ?? true
        switch url.scheme?.lowercased() {
        case "http", "https": break
        case "about", "blob", "data", "javascript": return decisionHandler(.allow)
        default:
            MesaViewController.abrirFora(url)
            return decisionHandler(.cancel)
        }
        if principal, Config.ehPortal(url) {
            // link de volta pro portal: fecha o visor e leva a Mesa pra lá
            let mesa = self.mesa
            dismiss(animated: true) { mesa?.abrirNoPortal(url) }
            return decisionHandler(.cancel)
        }
        if principal, !Config.ehDaRatoeira(url), navigationAction.navigationType == .linkActivated {
            MesaViewController.abrirFora(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType {
            return decisionHandler(.download)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = baixador
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = baixador
    }
}

extension VisorViewController: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            if Config.ehDaRatoeira(u) { webView.load(URLRequest(url: u)) } else { MesaViewController.abrirFora(u) }
        }
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        dismiss(animated: true)
    }
}

// MARK: - Baixar e compartilhar

/// Recebe os downloads das páginas e abre o compartilhar do iPhone com o arquivo.
final class Baixador: NSObject, WKDownloadDelegate {
    private weak var apresentador: UIViewController?
    private var destinos: [ObjectIdentifier: URL] = [:]

    init(apresentador: UIViewController) {
        self.apresentador = apresentador
    }

    private static func pastaTemporaria() -> URL {
        let p = FileManager.default.temporaryDirectory.appendingPathComponent("baixados", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        return p
    }

    private var topo: UIViewController? {
        var v = apresentador
        while let p = v?.presentedViewController, !(p is UIAlertController) { v = p }
        return v
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let nome = suggestedFilename.isEmpty ? "arquivo" : suggestedFilename
        let destino = Baixador.pastaTemporaria().appendingPathComponent(nome)
        destinos[ObjectIdentifier(download)] = destino
        completionHandler(destino)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let u = destinos.removeValue(forKey: ObjectIdentifier(download)) else { return }
        compartilhar(arquivo: u, de: topo, botao: nil)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinos.removeValue(forKey: ObjectIdentifier(download))
        avisar("Não deu pra baixar: \(error.localizedDescription)", em: topo)
    }

    /// Baixa a URL (com o login da Ratoeira) e abre o compartilhar com o arquivo.
    func baixarECompartilhar(_ url: URL, de vc: UIViewController, botao: UIBarButtonItem?) {
        let espera = UIActivityIndicatorView(style: .medium)
        espera.startAnimating()
        let antigo = vc.navigationItem.rightBarButtonItem
        vc.navigationItem.rightBarButtonItem = UIBarButtonItem(customView: espera)

        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let cfg = URLSessionConfiguration.ephemeral
            let jarra = HTTPCookieStorage()
            jarra.setCookies(cookies, for: url, mainDocumentURL: nil)
            cfg.httpCookieStorage = jarra
            let sessao = URLSession(configuration: cfg)
            sessao.downloadTask(with: url) { [weak self, weak vc] tmp, resposta, erro in
                var final: URL?
                if let tmp {
                    let nome = resposta?.suggestedFilename ?? url.lastPathComponent
                    let destino = Baixador.pastaTemporaria().appendingPathComponent(nome.isEmpty ? "arquivo" : nome)
                    try? FileManager.default.moveItem(at: tmp, to: destino)
                    final = destino
                }
                DispatchQueue.main.async {
                    guard let self, let vc else { return }
                    vc.navigationItem.rightBarButtonItem = antigo
                    if let final {
                        self.compartilhar(arquivo: final, de: vc, botao: antigo)
                    } else {
                        self.avisar("Não deu pra baixar: \(erro?.localizedDescription ?? "erro desconhecido")", em: vc)
                    }
                }
                sessao.finishTasksAndInvalidate()
            }.resume()
        }
    }

    private func compartilhar(arquivo: URL, de vc: UIViewController?, botao: UIBarButtonItem?) {
        guard let vc else { return }
        let s = UIActivityViewController(activityItems: [arquivo], applicationActivities: nil)
        if let botao {
            s.popoverPresentationController?.barButtonItem = botao
        } else {
            s.popoverPresentationController?.sourceView = vc.view
            s.popoverPresentationController?.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
        }
        vc.present(s, animated: true)
    }

    private func avisar(_ texto: String, em vc: UIViewController?) {
        guard let vc else { return }
        let a = UIAlertController(title: nil, message: texto, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        vc.present(a, animated: true)
    }
}
