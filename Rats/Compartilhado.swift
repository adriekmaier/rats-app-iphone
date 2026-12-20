import Foundation

/// O que o app e a extensão de compartilhar dividem: a pasta do grupo e a fila do que veio do "Compartilhar".
///
/// O AltStore troca o nome do grupo na instalação (acrescenta o time de quem assinou), então o nome certo é lido do
/// perfil que vem dentro do app (embedded.mobileprovision); sem perfil, vale o nome original.
enum Grupo {
    static let original = "group.app.rats.mesa"

    static let id: String? = {
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let dados = try? Data(contentsOf: url),
           let texto = String(data: dados, encoding: .isoLatin1),
           let ini = texto.range(of: "<?xml"), let fim = texto.range(of: "</plist>"),
           let xml = String(texto[ini.lowerBound..<fim.upperBound]).data(using: .isoLatin1),
           let perfil = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
           let direitos = perfil["Entitlements"] as? [String: Any],
           let grupos = direitos["com.apple.security.application-groups"] as? [String], !grupos.isEmpty {
            return grupos.first(where: { $0.hasPrefix(original) }) ?? grupos.first
        }
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: original) != nil { return original }
        return nil
    }()

    static var pasta: URL? {
        guard let id else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}

struct ArquivoCompartilhado: Codable {
    var nome: String
    var tipo: String
}

/// Mesmo formato que o service worker da Ratoeira guarda no Android (push.mjs, guardarCompartilhado).
struct InfoCompartilhada: Codable {
    var titulo: String = ""
    var texto: String = ""
    var url: String = ""
    var arquivos: [ArquivoCompartilhado] = []
}

/// A fila: uma pasta por compartilhamento, `compartilhado/<id>/`, com os arquivos (0, 1, …), o `info.json` e,
/// por último, o `pronto` (só entra na fila o que terminou de copiar).
enum Caixa {
    static var raiz: URL? { Grupo.pasta?.appendingPathComponent("compartilhado", isDirectory: true) }

    static func novoId() -> String {
        let letras = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let base = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
        return base + String((0..<6).map { _ in letras.randomElement()! })
    }

    static func pasta(_ id: String) -> URL? { raiz?.appendingPathComponent(id, isDirectory: true) }

    /// Os prontos, do mais antigo pro mais novo. Os que ficaram pela metade há mais de 1 hora saem.
    static func pendentes() -> [String] {
        guard let raiz, let itens = try? FileManager.default.contentsOfDirectory(
            at: raiz, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        var prontos: [(String, Date)] = []
        for p in itens {
            let criado = (try? p.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            if FileManager.default.fileExists(atPath: p.appendingPathComponent("pronto").path) {
                prontos.append((p.lastPathComponent, criado))
            } else if Date().timeIntervalSince(criado) > 3600 {
                try? FileManager.default.removeItem(at: p)
            }
        }
        return prontos.sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    static func info(_ id: String) -> InfoCompartilhada? {
        guard let p = pasta(id), let d = try? Data(contentsOf: p.appendingPathComponent("info.json")) else { return nil }
        return try? JSONDecoder().decode(InfoCompartilhada.self, from: d)
    }

    static func apagar(_ id: String) {
        if let p = pasta(id) { try? FileManager.default.removeItem(at: p) }
    }
}
