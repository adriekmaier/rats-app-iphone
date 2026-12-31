import UIKit
import WebKit
import AVFoundation

/// O endereço do teu Albo. Não vem embutido: a pessoa digita uma vez (ou em Ajustes › Albo).
enum Endereco {
    static let chave = "enderecoAlbo"

    static var base: URL? { normalizar(UserDefaults.standard.string(forKey: chave) ?? "") }

    /// Aceita "albo.exemplo.com" ou "https://albo.exemplo.com/qualquer/coisa" e guarda só https://host.
    static func normalizar(_ texto: String) -> URL? {
        var t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard let c = URLComponents(string: t), let h = c.host, h.contains(".") else { return nil }
        var limpo = URLComponents()
        limpo.scheme = "https"
        limpo.host = h.lowercased()
        limpo.port = c.port
        return limpo.url
    }

    @discardableResult
    static func guardar(_ texto: String) -> Bool {
        guard let u = normalizar(texto) else { return false }
        UserDefaults.standard.set(u.absoluteString, forKey: chave)
        return true
    }

    static func ehDoAlbo(_ url: URL?) -> Bool {
        guard let h = url?.host?.lowercased(), let b = base?.host else { return false }
        return h == b
    }

    /// Caminho de cada atalho do ícone.
    static func caminho(doAtalho tipo: String) -> String? {
        switch tipo {
        case "caixa": return "/inbox"
        case "guardar": return "/inbox#colar"
        case "buscar": return "/busca"
        default: return nil
        }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var tela: TelaAlbo? { window?.rootViewController as? TelaAlbo }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Vídeo do item com som mesmo com o iPhone no silencioso.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        let atalho = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem
        let t = TelaAlbo()
        t.atalhoInicial = atalho?.type
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = TelaAlbo.fundo
        w.rootViewController = t
        w.makeKeyAndVisible()
        window = w
        return atalho == nil
    }

    /// Atalhos ao segurar o ícone (Caixa, Guardar, Buscar), com o app já aberto.
    func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        tela?.abrirAtalho(shortcutItem.type)
        completionHandler(true)
    }
}
