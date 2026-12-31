import Foundation

/// O Albo (o app de guardar links e ideias) dentro do Rats: a tela "Albo" do atalho do ícone. (O "Guardar no Albo"
/// do Compartilhar saiu na 1.4, junto com a extensão; o Albo agora tem app próprio.) O endereço e a chave de captura ficam na pasta do grupo (app e extensão leem). Nada vem embutido
/// no código: o endereço a pessoa digita uma vez, e a chave o app pega sozinho do próprio Albo depois do login
/// (rota /api/captura/chave). Essa chave só deixa escrever na Caixa do Albo.
enum Albo {
    private static let chaveEndereco = "alboEndereco"
    private static let chaveCaptura = "alboChave"

    private static var defaults: UserDefaults? { Grupo.id.flatMap { UserDefaults(suiteName: $0) } }

    static var endereco: URL? {
        guard let s = defaults?.string(forKey: chaveEndereco) else { return nil }
        return URL(string: s)
    }

    static var chave: String? {
        guard let s = defaults?.string(forKey: chaveCaptura), !s.isEmpty else { return nil }
        return s
    }

    /// Pronto pro "Guardar no Albo": tem endereço e já pegou a chave.
    static var configurado: Bool { endereco != nil && chave != nil }

    /// Aceita "albo.exemplo.com" ou "https://albo.exemplo.com/qualquer/coisa" e guarda só https://host.
    @discardableResult
    static func guardarEndereco(_ texto: String) -> Bool {
        guard let u = normalizar(texto) else { return false }
        if u != endereco { defaults?.removeObject(forKey: chaveCaptura) }  // outro Albo: a chave antiga não vale
        defaults?.set(u.absoluteString, forKey: chaveEndereco)
        return true
    }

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

    static func guardarChave(_ chave: String) {
        let c = chave.trimmingCharacters(in: .whitespacesAndNewlines)
        guard c.count >= 16 else { return }
        defaults?.set(c, forKey: chaveCaptura)
    }

    static func ehDoAlbo(_ url: URL?) -> Bool {
        guard let h = url?.host, let base = endereco?.host else { return false }
        return h.lowercased() == base
    }

    enum Falha: LocalizedError {
        case semConfiguracao
        case resposta(Int)
        var errorDescription: String? {
            switch self {
            case .semConfiguracao: return "Abre o Albo no Rats uma vez (segurando o ícone › Albo) e entra com a senha."
            case .resposta(401): return "O Albo recusou a chave. Abre o Albo no Rats uma vez pra renovar."
            case .resposta(409): return "Isso já estava guardado no Albo."
            case .resposta(let c): return "O Albo respondeu \(c). Tenta de novo daqui a pouco."
            }
        }
    }

    /// Guarda um item na Caixa do Albo: texto (com o link dentro) e, se tiver, uma foto (JPEG ou PNG).
    /// O mesmo pedido que o Atalho "Guardar no Albo" faz.
    static func guardar(texto: String, foto: Data?) async throws {
        guard let base = endereco, let chave else { throw Falha.semConfiguracao }
        var req = URLRequest(url: base.appendingPathComponent("api/inbox"))
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(chave, forHTTPHeaderField: "x-capture-token")
        var corpo: [String: Any] = ["text": texto]
        if let foto { corpo["foto"] = foto.base64EncodedString() }
        req.httpBody = try JSONSerialization.data(withJSONObject: corpo)
        let (_, resp) = try await URLSession.shared.data(for: req)
        let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(codigo) else { throw Falha.resposta(codigo) }
    }
}
