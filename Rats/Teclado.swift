import UIKit
import WebKit
import ObjectiveC

private var chaveBarra: UInt8 = 0

/// Troca a barrinha "‹ › OK" que o iOS põe em cima do teclado por um botão pequeno, à direita, que só baixa
/// o teclado. A view que mostra a página (WKContentView) ganha uma subclasse com essa barra no lugar.
extension WKWebView {
    func esconderBarraDoTeclado() {
        guard let alvo = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let base: AnyClass = object_getClass(alvo) else { return }
        let nome = String(cString: class_getName(base)) + "_RatsBarraCurta"
        var nova: AnyClass? = NSClassFromString(nome)
        if nova == nil, let c = objc_allocateClassPair(base, nome, 0) {
            let sel = #selector(getter: UIResponder.inputAccessoryView)
            let bloco: @convention(block) (AnyObject) -> AnyObject? = { dono in
                if let b = objc_getAssociatedObject(dono, &chaveBarra) as? BarraDoTeclado { return b }
                guard let v = dono as? UIView else { return nil }
                let b = BarraDoTeclado(dono: v)
                objc_setAssociatedObject(dono, &chaveBarra, b, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                return b
            }
            if let metodo = class_getInstanceMethod(UIResponder.self, sel) {
                class_addMethod(c, sel, imp_implementationWithBlock(bloco), method_getTypeEncoding(metodo))
            }
            objc_registerClassPair(c)
            nova = c
        }
        if let nova { object_setClass(alvo, nova) }
    }
}

/// Faixa transparente em cima do teclado, só com o botão de baixar, à direita.
final class BarraDoTeclado: UIView {
    private weak var dono: UIView?
    private let altura: CGFloat = 44

    init(dono: UIView) {
        self.dono = dono
        super.init(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))
        autoresizingMask = .flexibleWidth
        backgroundColor = .clear

        var cfg = UIButton.Configuration.filled()
        cfg.image = UIImage(systemName: "keyboard.chevron.compact.down",
                            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        cfg.baseBackgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.95)
        cfg.baseForegroundColor = .label
        cfg.cornerStyle = .capsule
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)
        let botao = UIButton(configuration: cfg)
        botao.accessibilityLabel = "Baixar o teclado"
        botao.layer.shadowColor = UIColor.black.cgColor
        botao.layer.shadowOpacity = 0.12
        botao.layer.shadowRadius = 4
        botao.layer.shadowOffset = CGSize(width: 0, height: 1)
        botao.addAction(UIAction { [weak self] _ in self?.baixar() }, for: .touchUpInside)
        botao.translatesAutoresizingMaskIntoConstraints = false
        addSubview(botao)
        NSLayoutConstraint.activate([
            botao.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            botao.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: altura) }

    /// Fora do botão, o toque atravessa a faixa.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }

    private func baixar() {
        var v = dono?.superview
        while let atual = v, !(atual is WKWebView) { v = atual.superview }
        (v as? WKWebView)?.evaluateJavaScript("try{document.activeElement&&document.activeElement.blur()}catch(e){}",
                                              completionHandler: nil)
        dono?.endEditing(true)
    }
}
