import CoreImage
import MetalKit
import UIKit

/// Donde se ve la foto mientras se edita. Pinta en su propia cola: si llegan muchos cambios seguidos, se queda con el último.
final class LienzoMetal: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var capa: CAMetalLayer { layer as! CAMetalLayer }
    private let cola = DispatchQueue(label: "editor.lienzo", qos: .userInteractive)
    private let llave = NSLock()
    private var pendiente: CIImage?
    private var ocupado = false

    init(brilla: Bool, transparente: Bool) {
        super.init(frame: .zero)
        let c = capa
        c.device = Cocina.unica.aparato
        c.pixelFormat = .rgba16Float
        c.framebufferOnly = false
        c.colorspace = Cocina.espacio
        c.isOpaque = !transparente
        c.contentsGravity = .resize
        c.presentsWithTransaction = false
        c.maximumDrawableCount = 3
        if brilla { c.preferredDynamicRange = .high }
        isOpaque = !transparente
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }

    /// La imagen manda el tamaño: se pinta punto por punto.
    func mostrar(_ i: CIImage) {
        llave.lock()
        pendiente = i
        let ya = ocupado
        ocupado = true
        llave.unlock()
        guard !ya else { return }
        let c = capa
        cola.async { [weak self] in
            while let self, let i = self.tomar() { autoreleasepool { self.pintar(i, en: c) } }
        }
    }

    private func tomar() -> CIImage? {
        llave.withLock {
            let i = pendiente
            pendiente = nil
            if i == nil { ocupado = false }
            return i
        }
    }

    private func pintar(_ i: CIImage, en c: CAMetalLayer) {
        let t = CGSize(width: max(1, i.extent.width.rounded()), height: max(1, i.extent.height.rounded()))
        if c.drawableSize != t { c.drawableSize = t }
        let k = Cocina.unica
        guard let d = c.nextDrawable(), let b = k.cola.makeCommandBuffer() else { return }
        let a = CIRenderDestination(width: Int(t.width), height: Int(t.height), pixelFormat: c.pixelFormat, commandBuffer: b) { d.texture }
        a.colorSpace = Cocina.espacio
        a.alphaMode = .premultiplied
        _ = try? k.contexto.startTask(toRender: i, from: i.extent, to: a, at: .zero)
        b.present(d)
        b.commit()
    }
}
