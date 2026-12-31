import UIKit

/// El marco para recortar: se estira desde los bordes; adentro se mueve la foto con uno o dos dedos.
final class VistaCorte: UIView, UIGestureRecognizerDelegate {
    /// Dónde está el marco en la pantalla.
    private(set) var caja = CGRect.zero
    var alEmpezar: (() -> Void)?
    /// Pide un marco nuevo; responde si cabe en la foto.
    var alEstirar: ((CGRect) -> Bool)?
    var alMover: ((CGPoint) -> Void)?
    var alAcercar: ((CGFloat, CGPoint) -> Void)?
    var alSoltar: (() -> Void)?
    var forma: CGFloat?

    private let sombras = (0..<4).map { _ in UIView() }
    private let marco = UIView()
    private let lineas = (0..<4).map { _ in UIView() }
    private let esquinas = (0..<8).map { _ in UIView() }
    private var lado = UIRectEdge()
    private var inicio = CGRect.zero
    private var activos = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        for s in sombras {
            s.backgroundColor = UIColor.black.withAlphaComponent(0.62)
            addSubview(s)
        }
        marco.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        marco.layer.borderWidth = 1
        addSubview(marco)
        for l in lineas {
            l.backgroundColor = UIColor.white.withAlphaComponent(0.45)
            l.alpha = 0
            addSubview(l)
        }
        for e in esquinas {
            e.backgroundColor = .white
            e.layer.cornerRadius = 1.75
            addSubview(e)
        }
        for v in subviews { v.isUserInteractionEnabled = false }
        let p = UIPanGestureRecognizer(target: self, action: #selector(arrastrar(_:)))
        p.maximumNumberOfTouches = 2
        let z = UIPinchGestureRecognizer(target: self, action: #selector(pellizcar(_:)))
        for g in [p, z] as [UIGestureRecognizer] {
            g.delegate = self
            addGestureRecognizer(g)
        }
        isAccessibilityElement = true
        accessibilityIdentifier = "marcoCorte"
        accessibilityLabel = "Marco para recortar"
    }
    required init?(coder: NSCoder) { fatalError() }

    override var accessibilityFrame: CGRect {
        get { UIAccessibility.convertToScreenCoordinates(caja, in: self) }
        set {}
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

    func poner(_ r: CGRect) {
        caja = r
        let b = bounds
        sombras[0].frame = CGRect(x: 0, y: 0, width: b.width, height: max(0, r.minY))
        sombras[1].frame = CGRect(x: 0, y: r.maxY, width: b.width, height: max(0, b.height - r.maxY))
        sombras[2].frame = CGRect(x: 0, y: r.minY, width: max(0, r.minX), height: r.height)
        sombras[3].frame = CGRect(x: r.maxX, y: r.minY, width: max(0, b.width - r.maxX), height: r.height)
        marco.frame = r
        lineas[0].frame = CGRect(x: r.minX + r.width / 3, y: r.minY, width: 0.7, height: r.height)
        lineas[1].frame = CGRect(x: r.minX + r.width * 2 / 3, y: r.minY, width: 0.7, height: r.height)
        lineas[2].frame = CGRect(x: r.minX, y: r.minY + r.height / 3, width: r.width, height: 0.7)
        lineas[3].frame = CGRect(x: r.minX, y: r.minY + r.height * 2 / 3, width: r.width, height: 0.7)
        let g: CGFloat = 3.5, l = min(24, r.width / 3, r.height / 3)
        for (i, x, y) in [(0, r.minX, r.minY), (1, r.maxX, r.minY), (2, r.minX, r.maxY), (3, r.maxX, r.maxY)] {
            let dx: CGFloat = i % 2 == 0 ? -g : 0, dy: CGFloat = i < 2 ? -g : 0
            esquinas[i * 2].frame = CGRect(x: i % 2 == 0 ? x - g : x - l + g, y: y + dy, width: l, height: g)
            esquinas[i * 2 + 1].frame = CGRect(x: x + dx, y: i < 2 ? y - g : y - l + g, width: g, height: l)
        }
    }

    func rejilla(_ si: Bool) {
        UIView.animate(withDuration: si ? 0.15 : 0.35, delay: si ? 0 : 0.25, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.lineas.forEach { $0.alpha = si ? 1 : 0 }
        }
    }

    private func bordes(_ p: CGPoint) -> UIRectEdge {
        let m: CGFloat = 30
        guard caja.insetBy(dx: -m, dy: -m).contains(p) else { return [] }
        var e = UIRectEdge()
        // Con un marco chico, lo de adentro tiene que seguir sirviendo para mover la foto.
        let ax = min(m, caja.width * 0.28), ay = min(m, caja.height * 0.28)
        if p.x < caja.minX + ax { e.insert(.left) } else if p.x > caja.maxX - ax { e.insert(.right) }
        if p.y < caja.minY + ay { e.insert(.top) } else if p.y > caja.maxY - ay { e.insert(.bottom) }
        return e
    }

    private func empezar() {
        activos += 1
        if activos == 1 { alEmpezar?(); rejilla(true) }
    }
    private func terminar() {
        activos = max(0, activos - 1)
        if activos == 0 { rejilla(false); alSoltar?() }
    }

    @objc private func arrastrar(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            let t = g.translation(in: self), p = g.location(in: self)
            lado = g.numberOfTouches == 1 ? bordes(CGPoint(x: p.x - t.x, y: p.y - t.y)) : []
            inicio = caja
            if !lado.isEmpty { UISelectionFeedbackGenerator().selectionChanged() }
            empezar()
            if lado.isEmpty { mover(g) }
        case .changed:
            if lado.isEmpty { return mover(g) }
            let t = g.translation(in: self)
            let quiere = estirar(inicio, t)
            guard alEstirar?(quiere) == false else { return poner(quiere) }
            // No cabe: se busca hasta dónde sí, sin que el marco se trabe.
            var a = caja, b = quiere
            for _ in 0..<9 {
                let m = CGRect(x: (a.minX + b.minX) / 2, y: (a.minY + b.minY) / 2, width: (a.width + b.width) / 2, height: (a.height + b.height) / 2)
                if alEstirar?(m) == true { a = m } else { b = m }
            }
            if alEstirar?(a) == true { poner(a) }
        case .ended, .cancelled, .failed: terminar()
        default: break
        }
    }

    private func mover(_ g: UIPanGestureRecognizer) {
        alMover?(g.translation(in: self))
        g.setTranslation(.zero, in: self)
    }

    private func estirar(_ r: CGRect, _ t: CGPoint) -> CGRect {
        let chico: CGFloat = 56
        var x0 = r.minX, x1 = r.maxX, y0 = r.minY, y1 = r.maxY
        if lado.contains(.left) { x0 = min(x0 + t.x, x1 - chico) }
        if lado.contains(.right) { x1 = max(x1 + t.x, x0 + chico) }
        if lado.contains(.top) { y0 = min(y0 + t.y, y1 - chico) }
        if lado.contains(.bottom) { y1 = max(y1 + t.y, y0 + chico) }
        guard let f = forma else { return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) }
        // Con proporción fija, el lado contrario se queda quieto y lo demás acompaña.
        var w = x1 - x0, h = y1 - y0
        let porAncho = lado.contains(.left) || lado.contains(.right), porAlto = lado.contains(.top) || lado.contains(.bottom)
        if porAncho, porAlto { if w / f > h { h = w / f } else { w = h * f } } else if porAncho { h = w / f } else { w = h * f }
        let x = lado.contains(.left) ? x1 - w : lado.contains(.right) ? x0 : r.midX - w / 2
        let y = lado.contains(.top) ? y1 - h : lado.contains(.bottom) ? y0 : r.midY - h / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }

    @objc private func pellizcar(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began: empezar()
        case .changed:
            alAcercar?(g.scale, g.location(in: self))
            g.scale = 1
        case .ended, .cancelled, .failed: terminar()
        default: break
        }
    }
}
