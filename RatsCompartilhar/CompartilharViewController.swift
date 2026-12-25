import UIKit
import UniformTypeIdentifiers
import ObjectiveC

/// "Compartilhar › Rats": copia o que veio (print, foto, vídeo, arquivo, link, texto) pra pasta do grupo e abre o
/// Rats, que entrega à Ratoeira numa conversa nova, do mesmo jeito que o Android faz. Nada vai pro agente sozinho.
/// Com o Albo pronto (aberto uma vez no app), pergunta antes: Rats ou "Guardar no Albo", que guarda link, texto e
/// foto direto na Caixa do Albo, sem abrir nada.
final class CompartilharViewController: UIViewController {
    private let rotulo = UILabel()
    private let espera = UIActivityIndicatorView(style: .large)
    private let botoes = UIStackView()

    private enum Destino { case rats, albo, cancelar }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        rotulo.text = "Mandando pro Rats…"
        rotulo.font = .preferredFont(forTextStyle: .headline)
        rotulo.textAlignment = .center
        rotulo.numberOfLines = 0
        espera.startAnimating()
        botoes.axis = .vertical
        botoes.spacing = 12
        botoes.isHidden = true
        let pilha = UIStackView(arrangedSubviews: [espera, rotulo, botoes])
        pilha.axis = .vertical
        pilha.spacing = 16
        pilha.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pilha)
        NSLayoutConstraint.activate([
            pilha.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            pilha.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            pilha.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
        ])
        Task { await processar() }
    }

    // MARK: Copiar

    @MainActor
    private func processar() async {
        guard let raiz = Caixa.raiz else {
            return terminar("Não achei a pasta do Rats. Abre o Rats uma vez e compartilha de novo.", ok: false)
        }
        let id = Caixa.novoId()
        let dir = raiz.appendingPathComponent(id, isDirectory: true)
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            return terminar("Não deu pra guardar: \(error.localizedDescription)", ok: false)
        }
        var info = InfoCompartilhada()
        let itens = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        for item in itens {
            if let t = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                info.texto = juntar(info.texto, t)
            }
            if info.titulo.isEmpty, let t = item.attributedTitle?.string, !t.isEmpty { info.titulo = t }
            for p in item.attachments ?? [] {
                if info.arquivos.count < 10, let a = await copiarArquivo(p, para: dir, indice: info.arquivos.count) {
                    info.arquivos.append(a)
                } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                          let u = await carregarURL(p), !u.isFileURL {
                    info.url = u.absoluteString
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let t = await carregarTexto(p) {
                    if !info.texto.contains(t) { info.texto = juntar(info.texto, t) }
                }
            }
        }
        if info.arquivos.isEmpty && info.texto.isEmpty && info.url.isEmpty {
            try? FileManager.default.removeItem(at: dir)
            return terminar("Não achei nada pra mandar.", ok: false)
        }
        if Albo.configurado {
            switch await escolherDestino() {
            case .cancelar:
                try? FileManager.default.removeItem(at: dir)
                extensionContext?.cancelRequest(withError: NSError(domain: "Rats", code: 0))
                return
            case .albo:
                return await guardarNoAlbo(info, dir: dir)
            case .rats:
                espera.isHidden = false
                espera.startAnimating()
                rotulo.text = "Mandando pro Rats…"
            }
        }
        do {
            try JSONEncoder().encode(info).write(to: dir.appendingPathComponent("info.json"))
            try Data().write(to: dir.appendingPathComponent("pronto"))
        } catch {
            try? FileManager.default.removeItem(at: dir)
            return terminar("Não deu pra guardar: \(error.localizedDescription)", ok: false)
        }
        let abriu = abrirRats(URL(string: "rats://compartilhado")!)
        terminar(abriu ? "Abrindo o Rats…" : "Pronto. Abre o Rats pra continuar.", ok: true)
    }

    private func juntar(_ a: String, _ b: String) -> String { a.isEmpty ? b : a + "\n" + b }

    // MARK: Rats ou Albo

    @MainActor
    private func escolherDestino() async -> Destino {
        espera.stopAnimating()
        espera.isHidden = true
        rotulo.text = "Mandar pra onde?"
        return await withCheckedContinuation { cont in
            var respondeu = false
            func botao(_ titulo: String, _ estilo: UIButton.Configuration, _ destino: Destino) -> UIButton {
                var c = estilo
                c.title = titulo
                c.cornerStyle = .capsule
                c.buttonSize = .large
                let b = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in
                    guard !respondeu else { return }
                    respondeu = true
                    self?.botoes.isHidden = true
                    cont.resume(returning: destino)
                })
                b.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
                return b
            }
            botoes.addArrangedSubview(botao("Guardar no Albo", .filled(), .albo))
            botoes.addArrangedSubview(botao("Mandar pro Rats", .tinted(), .rats))
            botoes.addArrangedSubview(botao("Cancelar", .plain(), .cancelar))
            botoes.isHidden = false
        }
    }

    /// Link e texto vão juntos num item; cada foto vira um item (a primeira leva o texto). Vídeo e arquivo ficam de
    /// fora: o Albo guarda link, texto e foto.
    @MainActor
    private func guardarNoAlbo(_ info: InfoCompartilhada, dir: URL) async {
        espera.isHidden = false
        espera.startAnimating()
        rotulo.text = "Guardando no Albo…"
        defer { try? FileManager.default.removeItem(at: dir) }
        var texto = info.texto
        if !info.url.isEmpty, !texto.contains(info.url) { texto = juntar(texto, info.url) }
        var fotos: [Data] = []
        var ficaramDeFora = 0
        for (i, a) in info.arquivos.enumerated() {
            if a.tipo.hasPrefix("image/"), let jpg = fotoPraAlbo(dir.appendingPathComponent(String(i))) {
                fotos.append(jpg)
            } else {
                ficaramDeFora += 1
            }
        }
        if texto.isEmpty && fotos.isEmpty {
            return terminar("O Albo guarda link, texto e foto. Vídeo e arquivo, manda pro Rats.", ok: false)
        }
        do {
            if fotos.isEmpty {
                try await Albo.guardar(texto: texto, foto: nil)
            } else {
                for (i, f) in fotos.enumerated() { try await Albo.guardar(texto: i == 0 ? texto : "", foto: f) }
            }
        } catch {
            return terminar(error.localizedDescription, ok: false)
        }
        let quantos = fotos.count > 1 ? "\(fotos.count) fotos guardadas" : "Guardado"
        terminar(ficaramDeFora > 0 ? "\(quantos) no Albo. Vídeo e arquivo ficaram de fora." : "\(quantos) no Albo ✓", ok: true)
    }

    /// JPEG de até 2048 px no lado maior (o Albo aceita até 8 MB).
    private func fotoPraAlbo(_ arquivo: URL) -> Data? {
        guard let img = UIImage(contentsOfFile: arquivo.path) else { return nil }
        let maior = max(img.size.width, img.size.height)
        var final = img
        if maior > 2048 {
            let escala = 2048 / maior
            let tamanho = CGSize(width: img.size.width * escala, height: img.size.height * escala)
            let formato = UIGraphicsImageRendererFormat.default()
            formato.scale = 1
            final = UIGraphicsImageRenderer(size: tamanho, format: formato).image { _ in img.draw(in: CGRect(origin: .zero, size: tamanho)) }
        }
        guard let d = final.jpegData(compressionQuality: 0.85), d.count <= 8 * 1024 * 1024 else { return nil }
        return d
    }

    /// Escolhe o tipo de arquivo do anexo (o mais específico que não seja link nem texto solto).
    private func tipoDeArquivo(_ p: NSItemProvider) -> String? {
        let tipos = p.registeredTypeIdentifiers.compactMap { UTType($0) }
        let arquivos = tipos.filter {
            !$0.conforms(to: .url) && !$0.conforms(to: .fileURL) && ($0.conforms(to: .data) || $0.conforms(to: .content))
                && !($0 == .plainText || $0 == .utf8PlainText || $0 == .text)
        }
        // foto: JPEG ou PNG antes de HEIC, que nem todo lugar abre
        if let preferido = arquivos.first(where: { $0.conforms(to: .jpeg) || $0.conforms(to: .png) }) { return preferido.identifier }
        if let t = arquivos.first { return t.identifier }
        // arquivo vindo do app Arquivos às vezes só diz que é arquivo
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) { return UTType.fileURL.identifier }
        return nil
    }

    private func copiarArquivo(_ p: NSItemProvider, para dir: URL, indice: Int) async -> ArquivoCompartilhado? {
        guard let tipoId = tipoDeArquivo(p) else { return nil }
        let destino = dir.appendingPathComponent(String(indice))

        // link pra um arquivo local (app Arquivos)
        if tipoId == UTType.fileURL.identifier {
            guard let u = await carregarURL(p), u.isFileURL else { return nil }
            let acesso = u.startAccessingSecurityScopedResource()
            defer { if acesso { u.stopAccessingSecurityScopedResource() } }
            guard (try? FileManager.default.copyItem(at: u, to: destino)) != nil else { return nil }
            let t = UTType(filenameExtension: u.pathExtension)
            return ArquivoCompartilhado(nome: u.lastPathComponent, tipo: t?.preferredMIMEType ?? "application/octet-stream")
        }

        let tipo = UTType(tipoId)
        var nome = p.suggestedName ?? "arquivo"
        if (nome as NSString).pathExtension.isEmpty, let ext = tipo?.preferredFilenameExtension { nome += "." + ext }

        let copiou: Bool = await withCheckedContinuation { cont in
            p.loadFileRepresentation(forTypeIdentifier: tipoId) { url, _ in
                guard let url else { return cont.resume(returning: false) }
                cont.resume(returning: (try? FileManager.default.copyItem(at: url, to: destino)) != nil)
            }
        }
        if !copiou {
            // sem arquivo, tenta os bytes; e uma imagem que só existe como objeto vira PNG
            let dados: Data? = await withCheckedContinuation { cont in
                p.loadDataRepresentation(forTypeIdentifier: tipoId) { d, _ in cont.resume(returning: d) }
            }
            if let dados, (try? dados.write(to: destino)) != nil {
            } else if p.canLoadObject(ofClass: UIImage.self) {
                let img: UIImage? = await withCheckedContinuation { cont in
                    p.loadObject(ofClass: UIImage.self) { o, _ in cont.resume(returning: o as? UIImage) }
                }
                guard let png = img?.pngData(), (try? png.write(to: destino)) != nil else { return nil }
                nome = ((nome as NSString).deletingPathExtension) + ".png"
                return ArquivoCompartilhado(nome: nome, tipo: "image/png")
            } else {
                return nil
            }
        }

        // HEIC vira JPEG
        if let tipo, tipo.conforms(to: .heic) || tipo.conforms(to: .heif),
           let img = UIImage(contentsOfFile: destino.path), let jpg = img.jpegData(compressionQuality: 0.9) {
            try? jpg.write(to: destino)
            nome = ((nome as NSString).deletingPathExtension) + ".jpg"
            return ArquivoCompartilhado(nome: nome, tipo: "image/jpeg")
        }
        return ArquivoCompartilhado(nome: nome, tipo: tipo?.preferredMIMEType ?? "application/octet-stream")
    }

    private func carregarURL(_ p: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            _ = p.loadObject(ofClass: URL.self) { u, _ in cont.resume(returning: u) }
        }
    }

    private func carregarTexto(_ p: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            _ = p.loadObject(ofClass: String.self) { s, _ in
                let t = s?.trimmingCharacters(in: .whitespacesAndNewlines)
                cont.resume(returning: (t?.isEmpty ?? true) ? nil : t)
            }
        }
    }

    // MARK: Abrir o Rats e fechar

    /// Extensão não pode abrir app pela API pública; o caminho de sempre é achar o UIApplication na cadeia de
    /// responders e chamar o open dele. Se não der, a pessoa abre o Rats e ele pega o que ficou na fila.
    private func abrirRats(_ url: URL) -> Bool {
        let sel = NSSelectorFromString("openURL:options:completionHandler:")
        var r: UIResponder? = self
        while let atual = r {
            if atual.isKind(of: NSClassFromString("UIApplication")!), atual.responds(to: sel),
               let metodo = class_getInstanceMethod(type(of: atual), sel) {
                typealias Abrir = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let abrir = unsafeBitCast(method_getImplementation(metodo), to: Abrir.self)
                abrir(atual, sel, url as NSURL, NSDictionary(), nil)
                return true
            }
            r = atual.next
        }
        return false
    }

    @MainActor
    private func terminar(_ texto: String, ok: Bool) {
        espera.stopAnimating()
        espera.isHidden = true
        rotulo.text = texto
        DispatchQueue.main.asyncAfter(deadline: .now() + (ok ? 0.8 : 2.5)) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
    }
}
