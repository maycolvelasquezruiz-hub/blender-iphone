import CoreImage
import Photos
import UIKit

/// Luz de fondo: los colores de una de sus fotos, muy suaves, para que el vidrio tenga qué reflejar.
final class Ambiente: UIView {
    private let color = UIImageView()
    private let velo = CAGradientLayer()
    private var cual: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        color.contentMode = .scaleToFill
        color.alpha = 0
        addSubview(color)
        layer.addSublayer(velo)
        velo.locations = [0, 0.5, 1]
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: Ambiente, _: UITraitCollection) in v.tenir() }
        tenir()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func tenir() {
        let f = Tono.fondo.resolvedColor(with: traitCollection)
        let oscuro = traitCollection.userInterfaceStyle == .dark
        velo.colors = [f.withAlphaComponent(oscuro ? 0.42 : 0.5).cgColor, f.withAlphaComponent(oscuro ? 0.62 : 0.72).cgColor, f.cgColor]
    }

    /// Se coloca detrás de la lista.
    func colocar(en v: UIView, detrasDe lista: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        v.insertSubview(self, belowSubview: lista)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: v.topAnchor), leadingAnchor.constraint(equalTo: v.leadingAnchor), trailingAnchor.constraint(equalTo: v.trailingAnchor),
            heightAnchor.constraint(equalTo: v.heightAnchor, multiplier: 0.62),
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        color.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        velo.frame = bounds
        CATransaction.commit()
    }

    func poner(_ a: PHAsset?) {
        guard let a, a.localIdentifier != cual else { return }
        cual = a.localIdentifier
        pedir(a, .fastFormat)
    }

    private func pedir(_ a: PHAsset, _ modo: PHImageRequestOptionsDeliveryMode) {
        let o = PHImageRequestOptions()
        o.deliveryMode = modo
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        Biblioteca.unica.imagenes.requestImage(for: a, targetSize: CGSize(width: 90, height: 90), contentMode: .aspectFill, options: o) { [weak self] im, _ in
            guard let c = im?.derecha() else {
                // No todas las fotos tienen miniatura rápida.
                if modo == .fastFormat { self?.pedir(a, .highQualityFormat) }
                return
            }
            DispatchQueue.global(qos: .utility).async {
                let x = CIImage(cgImage: c)
                let k = 48 / max(x.extent.width, 1)
                let chica = x.transformed(by: CGAffineTransform(scaleX: k, y: k))
                let suave = chica.clampedToExtent().applyingGaussianBlur(sigma: 7)
                    .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.5]).cropped(to: chica.extent.integral)
                guard let s = Recortador.dibujo.createCGImage(suave, from: suave.extent) else { return }
                let f = UIImage(cgImage: s)
                DispatchQueue.main.async {
                    guard let self else { return }
                    UIView.transition(with: self.color, duration: 0.5, options: .transitionCrossDissolve) {
                        self.color.image = f
                        self.color.alpha = 1
                    }
                }
            }
        }
    }
}
