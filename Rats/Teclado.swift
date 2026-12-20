import UIKit
import WebKit
import ObjectiveC

/// Tira a barrinha "‹ › OK" que o iOS põe em cima do teclado quando um campo da página está em foco:
/// sobra mais tela pro chat. A view que mostra a página (WKContentView) ganha uma subclasse que não tem barra.
extension WKWebView {
    func esconderBarraDoTeclado() {
        guard let alvo = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let base: AnyClass = object_getClass(alvo) else { return }
        let nome = String(cString: class_getName(base)) + "_RatsSemBarra"
        var semBarra: AnyClass? = NSClassFromString(nome)
        if semBarra == nil, let nova = objc_allocateClassPair(base, nome, 0) {
            let sel = #selector(getter: UIResponder.inputAccessoryView)
            let bloco: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            if let metodo = class_getInstanceMethod(UIResponder.self, sel) {
                class_addMethod(nova, sel, imp_implementationWithBlock(bloco), method_getTypeEncoding(metodo))
            }
            objc_registerClassPair(nova)
            semBarra = nova
        }
        if let semBarra { object_setClass(alvo, semBarra) }
    }
}
