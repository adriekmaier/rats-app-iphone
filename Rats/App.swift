import UIKit
import AVFoundation
import WebKit

/// Endereço e cores da Ratoeira. O endereço não vem no app: a pessoa digita na primeira vez que abre
/// (ou vem do Info.plist, RatoeiraURL, se quem compilou pôs um).
enum Config {
    private static let chave = "enderecoRatoeira"

    static var configurado: Bool { enderecoSalvo != nil }

    private static var enderecoSalvo: URL? {
        // o mesmo campo aparece em Ajustes › Rats, onde a pessoa pode digitar sem o https://
        if let s = UserDefaults.standard.string(forKey: chave)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            let comEsquema = s.lowercased().hasPrefix("http") ? s : "https://" + s
            if let u = URL(string: comEsquema), let h = u.host, h.contains(".") {
                var c = URLComponents(); c.scheme = u.scheme; c.host = h; c.port = u.port
                if let limpo = c.url { return limpo }
            }
        }
        if let s = Bundle.main.object(forInfoDictionaryKey: "RatoeiraURL") as? String, !s.isEmpty,
           let u = URL(string: s), u.host != nil { return u }
        return nil
    }

    static var base: URL { enderecoSalvo ?? URL(string: "https://ratoeira.invalid")! }
    static var host: String { base.host ?? "" }
    static var inicio: URL { URL(string: "/portal/#arquivos", relativeTo: base)!.absoluteURL }

    /// Aceita "rats.exemplo.com", "https://rats.exemplo.com/portal/…" e guarda só o começo (https://host).
    @discardableResult
    static func salvarEndereco(_ texto: String) -> Bool {
        var t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return false }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard let c = URLComponents(string: t), let h = c.host, h.contains(".") else { return false }
        var limpo = URLComponents()
        limpo.scheme = c.scheme?.lowercased() ?? "https"
        limpo.host = h.lowercased()
        limpo.port = c.port
        guard let s = limpo.url?.absoluteString else { return false }
        UserDefaults.standard.set(s, forKey: chave)
        return true
    }
    static let fundo = UIColor(red: 0xEC / 255.0, green: 0xEB / 255.0, blue: 0xE6 / 255.0, alpha: 1)

    static func ehDaRatoeira(_ url: URL?) -> Bool {
        guard let h = url?.host else { return false }
        return h == host
    }

    static func ehPortal(_ url: URL?) -> Bool {
        guard let url, ehDaRatoeira(url) else { return false }
        return url.path == "/portal" || url.path.hasPrefix("/portal/")
    }

    /// O espaço de uma URL do portal (?espaco=…); sem ele, a Mesa principal.
    static func espaco(de url: URL) -> String {
        let itens = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let e = itens.first(where: { $0.name == "espaco" })?.value, !e.isEmpty { return e }
        return "principal"
    }

    /// Mesma configuração pra todas as telas: mesmos cookies (o login), vídeo dentro da página e picture-in-picture.
    static func novaConfiguracao() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = true
        c.allowsAirPlayForMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.dataDetectorTypes = []
        c.applicationNameForUserAgent = "Mobile/15E148 Safari/604.1 RatsApp/1.0"
        c.defaultWebpagePreferences.preferredContentMode = .mobile
        // A Ratoeira trata o app como "instalado" (mostra o Recarregar a página no menu da conta).
        let js = "try{Object.defineProperty(navigator,'standalone',{get:()=>true,configurable:true});}catch(e){}"
        c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        return c
    }

    static func ajustar(_ w: WKWebView) {
        w.isOpaque = false
        w.backgroundColor = fundo
        w.scrollView.backgroundColor = fundo
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.scrollView.bounces = false
        w.allowsBackForwardNavigationGestures = false
        w.allowsLinkPreview = false
        if #available(iOS 16.4, *) { w.isInspectable = true }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    private var mesa: MesaViewController? { window?.rootViewController as? MesaViewController }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Vídeo com som mesmo com o iPhone no silencioso, e o áudio segue com a tela bloqueada.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        // Abriu por um atalho do ícone: a Mesa já começa nele, em vez de voltar onde estava.
        let atalho = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem
        MesaViewController.atalhoInicial = atalho?.type
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = Config.fundo
        w.rootViewController = MesaViewController()
        w.makeKeyAndVisible()
        window = w
        return atalho == nil
    }

    /// Atalhos ao segurar o ícone (Conversa nova, Mesa, Início, Albo), com o app já aberto.
    func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        mesa?.abrirAtalho(shortcutItem.type)
        completionHandler(true)
    }

    /// rats://compartilhado (a extensão de compartilhar abre o app assim) e rats://albo (a tela do Albo)
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.scheme == "rats" else { return false }
        if url.host == "compartilhado" { mesa?.conferirCompartilhados() }
        if url.host == "albo" { mesa?.abrirAlbo() }
        return true
    }
}
