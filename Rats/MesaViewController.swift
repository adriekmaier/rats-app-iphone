import UIKit
import WebKit

/// A tela principal. Cada espaço da Ratoeira fica numa WKWebView própria e continua viva por trás:
/// trocar de espaço mostra a que já está aberta, sem recarregar (no navegador, a troca recarrega a página).
final class MesaViewController: UIViewController {
    private var telas: [String: WKWebView] = [:]       // espaço → tela
    private var ordem: [String] = []                      // do usado há mais tempo pro mais recente
    private var espacoDe: [ObjectIdentifier: String] = [:]
    private var observacoes: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var ativo = "principal"
    private let maxTelas = 4
    private let erro = TelaDeErro()
    private lazy var baixador = Baixador(apresentador: self)

    private let chaveUltima = "ultimaURL"
    private let chaveSessao = "ultimaSessao"
    private var jaFoiPraTras = false
    private var recebendo = false
    /// Tipo do atalho do ícone que abriu o app (nova, mesa, inicio), se foi assim.
    static var atalhoInicial: String?

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Config.fundo
        erro.translatesAutoresizingMaskIntoConstraints = false
        erro.isHidden = true
        erro.aoTentar = { [weak self] in self?.tentarDeNovo() }
        erro.aoTrocar = { [weak self] in self?.pedirEndereco() }
        view.addSubview(erro)
        NSLayoutConstraint.activate([
            erro.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            erro.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            erro.topAnchor.constraint(equalTo: view.topAnchor),
            erro.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(guardarEstado), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(guardarEstado), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(voltouPraFrente), name: UIApplication.didBecomeActiveNotification, object: nil)
        if Config.configurado { comecar() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Abriu pelo atalho "Albo": a Mesa sobe normal e o Albo abre por cima dela.
        if MesaViewController.atalhoInicial == "albo" {
            MesaViewController.atalhoInicial = nil
            return abrirAlbo()
        }
        if !Config.configurado && presentedViewController == nil { pedirEndereco() }
    }

    /// Volta onde a pessoa estava: o espaço, a tela do portal e o que a Ratoeira guarda só enquanto a página está
    /// aberta (sessionStorage: se estava em Conversas, nas Abas ou na lista de arquivos).
    private func comecar() {
        var url = Config.inicio
        var sessao: [String: String]? = nil
        if let s = UserDefaults.standard.string(forKey: chaveUltima), let u = URL(string: s), Config.ehPortal(u) { url = u }
        if let t = UserDefaults.standard.string(forKey: chaveSessao), let d = t.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let us = o["url"] as? String, let u = URL(string: us), Config.ehPortal(u) {
            url = u
            sessao = o["sessao"] as? [String: String]
        }
        if let tipo = MesaViewController.atalhoInicial, let a = urlDeAtalho(tipo, espaco: Config.espaco(de: url)) {
            MesaViewController.atalhoInicial = nil
            url = a
            sessao = nil
        }
        mostrar(espaco: Config.espaco(de: url), carregando: url, sessao: sessao)
    }

    // MARK: Atalhos do ícone

    /// No espaço em que a pessoa está: Conversa nova, a Mesa ou o Início.
    private func urlDeAtalho(_ tipo: String, espaco: String) -> URL? {
        guard var c = URLComponents(url: Config.base, resolvingAgainstBaseURL: false) else { return nil }
        c.path = "/portal/"
        var q: [URLQueryItem] = []
        if espaco != "principal" { q.append(URLQueryItem(name: "espaco", value: espaco)) }
        switch tipo {
        case "nova": q.append(URLQueryItem(name: "nova", value: nil)); c.fragment = "arquivos"
        case "mesa": c.fragment = "arquivos"
        case "inicio": c.fragment = "inicio"
        default: return nil
        }
        c.queryItems = q.isEmpty ? nil : q
        return c.url
    }

    func abrirAtalho(_ tipo: String) {
        if tipo == "albo" { return abrirAlbo() }
        guard Config.configurado else { return }
        presentedViewController?.dismiss(animated: false)
        guard let url = urlDeAtalho(tipo, espaco: ativo) else { return }
        if let w = telaAtiva { w.load(URLRequest(url: url)) } else { mostrar(espaco: ativo, carregando: url) }
    }

    // MARK: Albo

    /// A tela do Albo por cima da Mesa (atalho do ícone ou rats://albo).
    func abrirAlbo() {
        if let nav = presentedViewController as? UINavigationController, nav.viewControllers.first is AlboViewController { return }
        presentedViewController?.dismiss(animated: false)
        let nav = UINavigationController(rootViewController: AlboViewController())
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    // MARK: Compartilhar › Rats

    /// Entrega à Ratoeira o que veio do Compartilhar do iPhone: grava no cache "compartilhado" da página, no mesmo
    /// formato que o service worker grava no Android, e abre a conversa nova com ?nova&compartilhado=<id>.
    /// A Ratoeira põe os arquivos na caixa da conversa; nada é enviado sozinho.
    func conferirCompartilhados() {
        guard !recebendo, Config.configurado, let id = Caixa.pendentes().first, let info = Caixa.info(id),
              let pasta = Caixa.pasta(id) else { return }
        guard let w = telaAtiva, !w.isLoading, Config.ehPortal(w.url) else {
            // a página ainda está carregando: tenta de novo quando terminar (didFinish chama de novo)
            return
        }
        recebendo = true
        presentedViewController?.dismiss(animated: false)
        Task { @MainActor in
            defer { self.recebendo = false }
            do {
                _ = try await w.callAsyncJavaScript("window.__ratsC = {}; return true;", contentWorld: .page)
                for (i, _) in info.arquivos.enumerated() {
                    let arquivo = pasta.appendingPathComponent(String(i))
                    guard let h = try? FileHandle(forReadingFrom: arquivo) else { continue }
                    defer { try? h.close() }
                    while true {
                        let pedaco = try h.read(upToCount: 768 * 1024) ?? Data()
                        if pedaco.isEmpty { break }
                        _ = try await w.callAsyncJavaScript(
                            "const s=atob(b64);const u=new Uint8Array(s.length);for(let k=0;k<s.length;k++)u[k]=s.charCodeAt(k);"
                                + "(window.__ratsC[i]=window.__ratsC[i]||[]).push(u);return true;",
                            arguments: ["b64": pedaco.base64EncodedString(), "i": i], contentWorld: .page)
                    }
                }
                let json = String(data: try JSONEncoder().encode(info), encoding: .utf8) ?? "{}"
                _ = try await w.callAsyncJavaScript("""
                    const info = JSON.parse(infoJson);
                    await caches.delete('compartilhado');
                    const c = await caches.open('compartilhado');
                    const base = '/_ratoeira/compartilhado/' + id + '/';
                    for (const [i, a] of (info.arquivos || []).entries()) {
                      const tipo = a.tipo || 'application/octet-stream';
                      await c.put(base + i, new Response(new Blob(window.__ratsC[i] || [], {type: tipo}), {headers: {'content-type': tipo}}));
                    }
                    await c.put(base + 'info', new Response(JSON.stringify(info), {headers: {'content-type': 'application/json'}}));
                    delete window.__ratsC;
                    const e = new URLSearchParams(location.search).get('espaco');
                    location.href = '/portal/?' + (e ? 'espaco=' + encodeURIComponent(e) + '&' : '') + 'nova&compartilhado=' + id + '#arquivos';
                    return true;
                    """, arguments: ["infoJson": json, "id": id], contentWorld: .page)
                Caixa.apagar(id)
            } catch {
                Caixa.apagar(id)
                let a = UIAlertController(title: "Não deu pra receber o que tu compartilhou",
                                          message: error.localizedDescription, preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(a, animated: true)
            }
        }
    }

    /// Primeira vez (ou "Trocar endereço" na tela de erro): pergunta o endereço da Ratoeira.
    private func pedirEndereco(aviso: String? = nil) {
        let a = UIAlertController(title: "Endereço da tua Ratoeira",
                                  message: aviso ?? "O mesmo que tu abre no navegador, por exemplo rats.suaempresa.com.br",
                                  preferredStyle: .alert)
        a.addTextField { t in
            t.placeholder = "rats.suaempresa.com.br"
            t.keyboardType = .URL
            t.autocapitalizationType = .none
            t.autocorrectionType = .no
            t.textContentType = .URL
            if Config.configurado { t.text = Config.host }
        }
        if Config.configurado {
            a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        }
        a.addAction(UIAlertAction(title: "Abrir", style: .default) { [weak self, weak a] _ in
            guard let self else { return }
            let texto = a?.textFields?.first?.text ?? ""
            guard Config.salvarEndereco(texto) else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.pedirEndereco(aviso: "Esse endereço não parece certo. Tenta de novo, sem espaços.")
                }
                return
            }
            for e in Array(self.telas.keys) { self.descartar(espaco: e) }
            UserDefaults.standard.removeObject(forKey: self.chaveUltima)
            self.erro.isHidden = true
            self.comecar()
        })
        present(a, animated: true)
    }

    // MARK: Espaços

    private func criarTela(espaco: String, sessao: [String: String]? = nil) -> WKWebView {
        let c = Config.novaConfiguracao()
        if let sessao, !sessao.isEmpty, let d = try? JSONSerialization.data(withJSONObject: sessao),
           let json = String(data: d, encoding: .utf8) {
            // uma vez só nesta tela: devolve o sessionStorage de quando o app fechou, antes da Ratoeira ler
            let js = "try{if(!sessionStorage.getItem('rats:restaurado')){const s=\(json);"
                + "for(const k in s)if(sessionStorage.getItem(k)===null)sessionStorage.setItem(k,s[k]);"
                + "sessionStorage.setItem('rats:restaurado','1');}}catch(e){}"
            c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let w = WKWebView(frame: view.bounds, configuration: c)
        Config.ajustar(w)
        w.esconderBarraDoTeclado()
        w.navigationDelegate = self
        w.uiDelegate = self
        w.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        w.frame = view.bounds
        let id = ObjectIdentifier(w)
        espacoDe[id] = espaco
        observacoes[id] = w.observe(\.url, options: [.new]) { [weak self] web, _ in
            self?.lembrar(web)
        }
        telas[espaco] = w
        return w
    }

    /// Põe o espaço na frente. Se ele ainda não tem tela, cria e carrega `url`.
    private func mostrar(espaco: String, carregando url: URL?, sessao: [String: String]? = nil) {
        let w: WKWebView
        if let existente = telas[espaco] {
            w = existente
        } else {
            w = criarTela(espaco: espaco, sessao: sessao)
            w.load(URLRequest(url: url ?? Config.inicio))
        }
        if w.superview == nil { view.insertSubview(w, belowSubview: erro) }
        w.isHidden = false
        for (e, outra) in telas where e != espaco { outra.isHidden = true }
        view.bringSubviewToFront(w)
        view.bringSubviewToFront(erro)
        ativo = espaco
        ordem.removeAll { $0 == espaco }
        ordem.append(espaco)
        lembrar(w)
        enxugar()
    }

    /// Fecha os espaços usados há mais tempo quando passa do limite (cada tela gasta memória do iPhone).
    private func enxugar() {
        while ordem.count > maxTelas, let velho = ordem.first, velho != ativo {
            ordem.removeFirst()
            descartar(espaco: velho)
        }
    }

    private func descartar(espaco: String) {
        guard let w = telas.removeValue(forKey: espaco) else { return }
        let id = ObjectIdentifier(w)
        observacoes.removeValue(forKey: id)?.invalidate()
        espacoDe.removeValue(forKey: id)
        w.stopLoading()
        w.removeFromSuperview()
        ordem.removeAll { $0 == espaco }
    }

    private var telaAtiva: WKWebView? { telas[ativo] }

    private func lembrar(_ w: WKWebView) {
        guard w === telaAtiva, let u = w.url, Config.ehPortal(u) else { return }
        UserDefaults.standard.set(u.absoluteString, forKey: chaveUltima)
    }

    /// Ao sair do app: guarda a URL e o sessionStorage da tela da frente, com a tela do celular em que a pessoa
    /// está (o mesmo que a Ratoeira guarda quando troca de espaço), pra abrir igual depois.
    @objc private func guardarEstado() {
        guard let w = telaAtiva else { return }
        lembrar(w)
        jaFoiPraTras = true
        var tarefa = UIBackgroundTaskIdentifier.invalid
        tarefa = UIApplication.shared.beginBackgroundTask(withName: "guardar-tela") {
            UIApplication.shared.endBackgroundTask(tarefa)
            tarefa = .invalid
        }
        let js = """
        (()=>{try{const f=document.getElementById('files');if(f&&f.dataset.mobile)sessionStorage.setItem('ratoeira:tela-celular',JSON.stringify({mobile:f.dataset.mobile,coluna:f.dataset.coluna||null}));}catch(e){}
        const s={};try{for(let i=0;i<sessionStorage.length;i++){const k=sessionStorage.key(i);if(k!=='rats:restaurado')s[k]=sessionStorage.getItem(k);}}catch(e){}
        return JSON.stringify({url:location.href,sessao:s});})()
        """
        w.evaluateJavaScript(js) { [weak self] r, _ in
            if let self, let t = r as? String, let d = t.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let us = o["url"] as? String, Config.ehPortal(URL(string: us)) {
                UserDefaults.standard.set(t, forKey: self.chaveSessao)
                UserDefaults.standard.set(us, forKey: self.chaveUltima)
            }
            if tarefa != .invalid { UIApplication.shared.endBackgroundTask(tarefa); tarefa = .invalid }
        }
    }

    /// Voltou sem o app ter fechado: a página está viva, então tira a marca de tela que pôs ao sair
    /// (senão um "Recarregar" depois usaria uma tela velha).
    @objc private func voltouPraFrente() {
        conferirCompartilhados()
        guard jaFoiPraTras else { return }
        jaFoiPraTras = false
        telaAtiva?.evaluateJavaScript("try{sessionStorage.removeItem('ratoeira:tela-celular')}catch(e){}", completionHandler: nil)
    }

    /// Memória acabando: fecha os espaços de trás e fica só com o da frente, antes que o iOS feche o app inteiro.
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        for e in Array(telas.keys) where e != ativo { descartar(espaco: e) }
    }

    private func tentarDeNovo() {
        erro.isHidden = true
        guard let w = telaAtiva else { return }
        if w.url != nil { w.reload() } else { w.load(URLRequest(url: Config.inicio)) }
    }

    /// Abre algo do portal vindo de outro lugar (o visor de arquivo, um link).
    func abrirNoPortal(_ url: URL) {
        let e = Config.espaco(de: url)
        if let w = telas[e] {
            mostrar(espaco: e, carregando: nil)
            if w.url != url { w.load(URLRequest(url: url)) }
        } else {
            mostrar(espaco: e, carregando: url)
        }
    }

    func abrirVisor(_ url: URL?, configuracao: WKWebViewConfiguration? = nil) -> WKWebView {
        let visor = VisorViewController(url: url, configuracao: configuracao, mesa: self, baixador: baixador)
        let nav = UINavigationController(rootViewController: visor)
        nav.modalPresentationStyle = .pageSheet
        (presentedViewController ?? self).present(nav, animated: true)
        return visor.web
    }

    static func abrirFora(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

// MARK: - Navegação

extension MesaViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
        let principal = navigationAction.targetFrame?.isMainFrame ?? true

        if #available(iOS 14.5, *), navigationAction.shouldPerformDownload {
            return decisionHandler(.download)
        }

        switch url.scheme?.lowercased() {
        case "http", "https":
            break
        case "about", "blob", "data", "javascript":
            return decisionHandler(.allow)
        default:
            // tel:, mailto:, whatsapp:, …
            MesaViewController.abrirFora(url)
            return decisionHandler(.cancel)
        }

        // Página de outro site no quadro principal: abre no Safari. (Quadros internos, como um vídeo do YouTube, ficam.)
        if !Config.ehDaRatoeira(url) {
            if principal {
                MesaViewController.abrirFora(url)
                return decisionHandler(.cancel)
            }
            return decisionHandler(.allow)
        }

        // Trocar de espaço: mostra a tela que já está viva em vez de recarregar.
        if principal, Config.ehPortal(url), let atual = espacoDe[ObjectIdentifier(webView)] {
            let destino = Config.espaco(de: url)
            if destino != atual, Config.ehPortal(webView.url) {
                if telas[destino] != nil {
                    mostrar(espaco: destino, carregando: nil)
                } else {
                    mostrar(espaco: destino, carregando: url)
                }
                return decisionHandler(.cancel)
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType {
            return decisionHandler(.download)
        }
        if let r = navigationResponse.response as? HTTPURLResponse,
           let d = r.value(forHTTPHeaderField: "Content-Disposition"), d.lowercased().hasPrefix("attachment") {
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === telaAtiva { conferirCompartilhados() }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if webView === telaAtiva { erro.isHidden = true }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        mostrarErro(error, em: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        mostrarErro(error, em: webView)
    }

    private func mostrarErro(_ error: Error, em webView: WKWebView) {
        let e = error as NSError
        // cancelado de propósito (troca de espaço, download): não é erro
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { return }
        guard webView === telaAtiva else { return }
        erro.mostrar(e.localizedDescription)
    }

    /// O iOS fechou a página por falta de memória: a ativa recarrega na mesma tela; as de trás saem.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard let e = espacoDe[ObjectIdentifier(webView)] else { return }
        if e == ativo {
            if webView.url != nil { webView.reload() } else { webView.load(URLRequest(url: Config.inicio)) }
        } else {
            descartar(espaco: e)
        }
    }
}

// MARK: - Janelas novas, avisos e microfone

extension MesaViewController: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = navigationAction.request.url
        guard let url, url.scheme == "http" || url.scheme == "https" else {
            // window.open('') que a página preenche depois: precisa da tela com esta configuração
            return abrirVisor(nil, configuracao: configuration)
        }
        if !Config.ehDaRatoeira(url) {
            MesaViewController.abrirFora(url)
            return nil
        }
        if Config.ehPortal(url) {
            abrirNoPortal(url)
            return nil
        }
        // arquivo, vídeo, página publicada: abre por cima, com Fechar e Compartilhar
        return abrirVisor(url, configuracao: configuration)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        apresentar(a, senaoChame: completionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        apresentar(a, senaoChame: { completionHandler(false) })
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        apresentar(a, senaoChame: { completionHandler(nil) })
    }

    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == Config.host ? .grant : .prompt)
    }

    private func apresentar(_ a: UIAlertController, senaoChame falhou: @escaping () -> Void) {
        let topo = presentedViewController ?? self
        guard topo.viewIfLoaded?.window != nil, !(topo is UIAlertController) else { return falhou() }
        topo.present(a, animated: true)
    }
}

// MARK: - Tela de erro (sem internet)

final class TelaDeErro: UIView {
    var aoTentar: (() -> Void)?
    var aoTrocar: (() -> Void)?
    private let texto = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Config.fundo
        let titulo = UILabel()
        titulo.text = "Não deu pra abrir a Ratoeira"
        titulo.font = .preferredFont(forTextStyle: .headline)
        titulo.textAlignment = .center
        texto.font = .preferredFont(forTextStyle: .subheadline)
        texto.textColor = .secondaryLabel
        texto.numberOfLines = 0
        texto.textAlignment = .center
        let botao = UIButton(type: .system)
        botao.setTitle("Tentar de novo", for: .normal)
        botao.titleLabel?.font = .preferredFont(forTextStyle: .body)
        botao.addAction(UIAction { [weak self] _ in self?.aoTentar?() }, for: .touchUpInside)
        let trocar = UIButton(type: .system)
        trocar.setTitle("Trocar endereço", for: .normal)
        trocar.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        trocar.addAction(UIAction { [weak self] _ in self?.aoTrocar?() }, for: .touchUpInside)
        let pilha = UIStackView(arrangedSubviews: [titulo, texto, botao, trocar])
        pilha.axis = .vertical
        pilha.spacing = 12
        pilha.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pilha)
        NSLayoutConstraint.activate([
            pilha.centerYAnchor.constraint(equalTo: centerYAnchor),
            pilha.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            pilha.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -32),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func mostrar(_ motivo: String) {
        texto.text = motivo
        isHidden = false
        superview?.bringSubviewToFront(self)
    }
}
