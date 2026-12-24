import UIKit

/// Cuadrícula por días: título del día, una foto grande y las demás alrededor.
/// Calcula todo con cuentas directas para que vaya fluida con miles de fotos.
final class Disposicion: UICollectionViewLayout {
    static let titulo = "titulo"

    var columnas = 4
    var separacion: CGFloat = 4
    var margen: CGFloat = 6
    var altoTitulo: CGFloat = 50
    var ocultarPrimero = false
    var conTitulos = true
    var destacar = true

    /// Foto que debe quedarse quieta al cambiar de tamaño, y a qué altura de la pantalla.
    var ancla: (camino: IndexPath, altura: CGFloat)?

    private struct Bloque {
        var y: CGFloat = 0
        var titulo: CGFloat = 0
        var alto: CGFloat = 0
        var cantidad = 0
        var grande = false
    }

    private var bloques: [Bloque] = []
    private(set) var lado: CGFloat = 90
    private var ancho: CGFloat = 0
    private var altoTotal: CGFloat = 0

    override func prepare() {
        super.prepare()
        guard let cv = collectionView else { return }
        ancho = cv.bounds.width - cv.safeAreaInsets.left - cv.safeAreaInsets.right
        let escala = max(cv.traitCollection.displayScale, 1)
        let libre = ancho - margen * 2 - separacion * CGFloat(columnas - 1)
        lado = max(1, (libre / CGFloat(columnas) * escala).rounded(.down) / escala)
        bloques.removeAll(keepingCapacity: true)
        var y: CGFloat = 0
        let n = cv.numberOfSections
        bloques.reserveCapacity(n)
        for s in 0..<n {
            var b = Bloque()
            b.y = y
            b.cantidad = cv.numberOfItems(inSection: s)
            b.titulo = (!conTitulos || (s == 0 && ocultarPrimero)) ? 0 : altoTitulo
            b.grande = destacar && columnas >= 3 && columnas <= 4 && b.cantidad >= columnas + 1
            let f = filas(b)
            b.alto = b.titulo + (f > 0 ? CGFloat(f) * lado + CGFloat(f - 1) * separacion : 0) + (conTitulos ? 6 : separacion)
            y += b.alto
            bloques.append(b)
        }
        altoTotal = y + 8
    }

    /// Cuántos van al costado de la foto grande.
    private var costado: Int { 2 * (columnas - 2) }

    private func filas(_ b: Bloque) -> Int {
        guard b.cantidad > 0 else { return 0 }
        if b.grande {
            let resto = max(0, b.cantidad - 1 - costado)
            return 2 + (resto + columnas - 1) / columnas
        }
        return (b.cantidad + columnas - 1) / columnas
    }

    private func marco(_ b: Bloque, _ i: Int) -> CGRect {
        var fila = 0, col = 0
        var tam = lado
        if b.grande {
            if i == 0 {
                tam = lado * 2 + separacion
            } else if i <= costado {
                let k = i - 1
                fila = k / (columnas - 2)
                col = 2 + k % (columnas - 2)
            } else {
                let k = i - 1 - costado
                fila = 2 + k / columnas
                col = k % columnas
            }
        } else {
            fila = i / columnas
            col = i % columnas
        }
        let paso = lado + separacion
        return CGRect(x: margen + CGFloat(col) * paso, y: b.y + b.titulo + CGFloat(fila) * paso, width: tam, height: tam)
    }

    override var collectionViewContentSize: CGSize { CGSize(width: ancho, height: altoTotal) }

    /// Sección que está en una altura dada.
    func seccion(en y: CGFloat) -> Int? {
        guard !bloques.isEmpty else { return nil }
        var a = 0, b = bloques.count - 1
        while a < b {
            let m = (a + b) / 2
            if bloques[m].y + bloques[m].alto <= y { a = m + 1 } else { b = m }
        }
        return a
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard var s = seccion(en: rect.minY) else { return [] }
        var r: [UICollectionViewLayoutAttributes] = []
        let paso = lado + separacion
        while s < bloques.count, bloques[s].y <= rect.maxY {
            let b = bloques[s]
            if b.titulo > 0, let t = layoutAttributesForSupplementaryView(ofKind: Disposicion.titulo, at: IndexPath(item: 0, section: s)), t.frame.intersects(rect) {
                r.append(t)
            }
            if b.cantidad > 0 {
                let arriba = b.y + b.titulo
                let f0 = max(0, Int(((rect.minY - arriba) / paso).rounded(.down)) - 1)
                let f1 = max(0, Int(((rect.maxY - arriba) / paso).rounded(.up)))
                var i0 = f0 * columnas, i1 = (f1 + 1) * columnas
                if b.grande {
                    i0 = f0 <= 2 ? 0 : 1 + costado + (f0 - 2) * columnas
                    i1 = f1 < 2 ? 1 + costado : 1 + costado + (f1 - 1) * columnas
                }
                i1 = min(i1, b.cantidad)
                if i0 < i1 {
                    for i in i0..<i1 {
                        let m = marco(b, i)
                        if m.intersects(rect) {
                            let a = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: i, section: s))
                            a.frame = m
                            r.append(a)
                        }
                    }
                }
            }
            s += 1
        }
        return r
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.section < bloques.count else { return nil }
        let a = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        a.frame = marco(bloques[indexPath.section], indexPath.item)
        return a
    }

    override func layoutAttributesForSupplementaryView(ofKind elementKind: String, at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.section < bloques.count else { return nil }
        let b = bloques[indexPath.section]
        let a = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: elementKind, with: indexPath)
        a.frame = CGRect(x: 0, y: b.y, width: ancho, height: b.titulo)
        a.isHidden = b.titulo == 0
        return a
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    override func targetContentOffset(forProposedContentOffset proposedContentOffset: CGPoint) -> CGPoint {
        guard let ancla, let cv = collectionView, let a = layoutAttributesForItem(at: ancla.camino) else { return proposedContentOffset }
        let y = a.frame.midY - ancla.altura
        let arriba = -cv.adjustedContentInset.top
        let abajo = max(arriba, altoTotal + cv.adjustedContentInset.bottom - cv.bounds.height)
        return CGPoint(x: proposedContentOffset.x, y: min(max(y, arriba), abajo))
    }
}
