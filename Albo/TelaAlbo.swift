import UIKit
import WebKit

/// O Albo em tela cheia, sem barra de navegador. A página desenha até a borda e usa as áreas seguras do iPhone
/// (env(safe-area-inset-*)). O login fica guardado; volta na última tela ao reabrir; link de fora abre no app certo
/// ou no Safari; puxar pra baixo recarrega.
final class TelaAlbo: UIViewController {
    static let fundo = UIColor(red: 0x12 / 255, green: 0x12 / 255, blue: 0x12 / 255, alpha: 1)

    private var web: WKWebView!
    private let erro = UIStackView()
    private let erroTexto = UILabel()
    private var barraClara = false
    var atalhoInicial: String?

    private let chaveUltima = "ultimaURL"

    override var preferredStatusBarStyle: UIStatusBarStyle { barraClara ? .darkContent : .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.fundo

        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.dataDetectorTypes = []
        c.applicationNameForUserAgent = "Mobile/15E148 Safari/604.1 AlboApp/1.0"
        c.defaultWebpagePreferences.preferredContentMode = .mobile
        // O Albo trata o app como "instalado" (como o PWA na tela de início).
        let js = "try{Object.defineProperty(navigator,'standalone',{get:()=>true,configurable:true});}catch(e){}"
        c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        web = WKWebView(frame: .zero, configuration: c)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = Self.fundo
        web.scrollView.backgroundColor = Self.fundo
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = true
        web.allowsLinkPreview = false
        if #available(iOS 16.4, *) { web.isInspectable = true }
        let puxar = UIRefreshControl()
        puxar.tintColor = .lightGray
        puxar.addTarget(self, action: #selector(recarregar(_:)), for: .valueChanged)
        web.scrollView.refreshControl = puxar
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        montarErro()

        NotificationCenter.default.addObserver(self, selector: #selector(guardarEstado),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        if Endereco.base != nil { comecar() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if Endereco.base == nil && presentedViewController == nil { pedirEndereco() }
    }

    // MARK: Abrir

    private func comecar() {
        guard let base = Endereco.base else { return }
        var url = base
        if let tipo = atalhoInicial, let c = Endereco.caminho(doAtalho: tipo), let u = URL(string: c, relativeTo: base) {
            url = u.absoluteURL
        } else if let s = UserDefaults.standard.string(forKey: chaveUltima), let u = URL(string: s), Endereco.ehDoAlbo(u) {
            url = u
        }
        atalhoInicial = nil
        web.load(URLRequest(url: url))
    }

    func abrirAtalho(_ tipo: String) {
        presentedViewController?.dismiss(animated: false)
        guard let base = Endereco.base, let c = Endereco.caminho(doAtalho: tipo),
              let u = URL(string: c, relativeTo: base) else { return }
        web.load(URLRequest(url: u.absoluteURL))
    }

    @objc private func guardarEstado() {
        if let u = web.url, Endereco.ehDoAlbo(u), !u.path.hasPrefix("/login") {
            UserDefaults.standard.set(u.absoluteString, forKey: chaveUltima)
        }
    }

    @objc private func recarregar(_ r: UIRefreshControl) {
        if web.url == nil { comecar() } else { web.reload() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.endRefreshing() }
    }

    private func pedirEndereco() {
        let a = UIAlertController(title: "Endereço do Albo",
                                  message: "Digita o endereço do teu Albo. Só precisa uma vez; dá pra trocar em Ajustes › Albo.",
                                  preferredStyle: .alert)
        a.addTextField { t in
            t.placeholder = "albo.exemplo.com"
            t.text = Endereco.base?.host
            t.keyboardType = .URL
            t.autocapitalizationType = .none
            t.autocorrectionType = .no
        }
        a.addAction(UIAlertAction(title: "Abrir", style: .default) { [weak self, weak a] _ in
            guard let self else { return }
            if Endereco.guardar(a?.textFields?.first?.text ?? "") {
                UserDefaults.standard.removeObject(forKey: self.chaveUltima)
                self.erro.isHidden = true
                self.comecar()
            } else {
                self.pedirEndereco()
            }
        })
        present(a, animated: true)
    }

    // MARK: Sem conexão

    private func montarErro() {
        erroTexto.text = "Não deu pra abrir o Albo."
        erroTexto.textColor = .white
        erroTexto.font = .preferredFont(forTextStyle: .headline)
        erroTexto.numberOfLines = 0
        erroTexto.textAlignment = .center
        var c1 = UIButton.Configuration.filled()
        c1.title = "Tentar de novo"
        c1.baseBackgroundColor = .white
        c1.baseForegroundColor = .black
        c1.cornerStyle = .capsule
        let tentar = UIButton(configuration: c1, primaryAction: UIAction { [weak self] _ in
            self?.erro.isHidden = true
            if self?.web.url == nil { self?.comecar() } else { self?.web.reload() }
        })
        var c2 = UIButton.Configuration.plain()
        c2.title = "Trocar o endereço"
        c2.baseForegroundColor = .lightGray
        let trocar = UIButton(configuration: c2, primaryAction: UIAction { [weak self] _ in self?.pedirEndereco() })
        [erroTexto, tentar, trocar].forEach { erro.addArrangedSubview($0) }
        erro.axis = .vertical
        erro.spacing = 16
        erro.isHidden = true
        erro.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(erro)
        NSLayoutConstraint.activate([
            erro.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            erro.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            erro.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40),
            tentar.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
        ])
    }

    private func mostrarErro(_ e: Error) {
        let n = e as NSError
        if n.domain == NSURLErrorDomain && n.code == NSURLErrorCancelled { return }
        if n.domain == "WebKitErrorDomain" && n.code == 102 { return }  // navegação trocada por outra
        erroTexto.text = "Não deu pra abrir o Albo.\n\(e.localizedDescription)"
        erro.isHidden = false
        view.bringSubviewToFront(erro)
    }

    /// A barra de cima (hora, bateria) acompanha o tema do Albo: lê a cor do theme-color da página.
    private func acertarBarra() {
        let js = "(document.querySelector('meta[name=\"theme-color\"]')||{}).content||''"
        web.evaluateJavaScript(js) { [weak self] (valor: Any?, _: Error?) in
            guard let self, let cor = Self.cor(deHex: valor as? String) else { return }
            self.aplicarCorDoTema(cor.cor, clara: cor.clara)
        }
    }

    private func aplicarCorDoTema(_ cor: UIColor, clara: Bool) {
        if clara != barraClara {
            barraClara = clara
            setNeedsStatusBarAppearanceUpdate()
        }
        view.backgroundColor = cor
        web.backgroundColor = cor
        web.scrollView.backgroundColor = cor
    }

    /// "#f5f5f3" → a cor e se ela é clara (texto da barra escuro).
    private static func cor(deHex texto: String?) -> (cor: UIColor, clara: Bool)? {
        guard let t = texto?.trimmingCharacters(in: .whitespaces), t.hasPrefix("#"), t.count == 7,
              let n = Int(t.dropFirst(), radix: 16) else { return nil }
        let r: CGFloat = CGFloat((n >> 16) & 0xff) / 255
        let g: CGFloat = CGFloat((n >> 8) & 0xff) / 255
        let b: CGFloat = CGFloat(n & 0xff) / 255
        var luz: CGFloat = 0.299 * r
        luz += 0.587 * g
        luz += 0.114 * b
        return (UIColor(red: r, green: g, blue: b, alpha: 1), luz > 0.6)
    }
}

extension TelaAlbo: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
        if navigationAction.shouldPerformDownload { return decisionHandler(.download) }
        switch url.scheme?.lowercased() {
        case "http", "https": break
        case "about", "blob", "data", "javascript": return decisionHandler(.allow)
        default:
            UIApplication.shared.open(url)  // mailto:, tel:, instagram:// …
            return decisionHandler(.cancel)
        }
        let principal = navigationAction.targetFrame?.isMainFrame ?? true
        if principal, !Endereco.ehDoAlbo(url), navigationAction.navigationType == .linkActivated {
            // Instagram, YouTube, TikTok abrem no app deles (link universal); o resto, no Safari.
            UIApplication.shared.open(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType { return decisionHandler(.download) }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        erro.isHidden = true
        acertarBarra()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        mostrarErro(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        mostrarErro(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension TelaAlbo: WKUIDelegate {
    /// target=_blank: dentro do Albo abre aqui mesmo; fora, no app certo ou no Safari.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            if Endereco.ehDoAlbo(u) { webView.load(URLRequest(url: u)) } else { UIApplication.shared.open(u) }
        }
        return nil
    }

    /// Microfone (ideia por áudio) e câmera só pro próprio Albo; o iOS ainda pergunta na primeira vez.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host.lowercased() == Endereco.base?.host ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }
}

/// Baixar (exportar a biblioteca, por exemplo): guarda num arquivo temporário e abre o compartilhar do iPhone.
extension TelaAlbo: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        let destino = pasta.appendingPathComponent(suggestedFilename.isEmpty ? "albo" : suggestedFilename)
        objc_setAssociatedObject(download, &TelaAlbo.chaveDestino, destino, .OBJC_ASSOCIATION_RETAIN)
        completionHandler(destino)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let destino = objc_getAssociatedObject(download, &TelaAlbo.chaveDestino) as? URL else { return }
        let s = UIActivityViewController(activityItems: [destino], applicationActivities: nil)
        s.popoverPresentationController?.sourceView = view
        s.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(s, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        mostrarErro(error)
    }

    private static var chaveDestino: UInt8 = 0
}
