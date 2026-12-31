import Observation
import SwiftUI
import UIKit

/// Lo que se está editando: la receta de ahora, las anteriores y qué herramienta está abierta.
@MainActor @Observable
final class Taller {
    enum Modo: Int, CaseIterable, Identifiable {
        case cortar, sonido, girar, luz, filtros, dibujar, texto, sticker, borrar
        var id: Int { rawValue }
        var nombre: String { ["Cortar", "Sonido", "Girar", "Luz", "Filtros", "Dibujar", "Texto", "Sticker", "Borrar"][rawValue] }
        var icono: String { ["scissors", "music.note", "crop.rotate", "sun.max", "camera.filters", "scribble.variable", "textformat", "face.smiling", "eraser"][rawValue] }
        static let deFoto: [Modo] = [.girar, .luz, .filtros, .dibujar, .texto, .sticker, .borrar]
        static let deVideo: [Modo] = [.cortar, .sonido, .girar, .luz, .filtros, .dibujar, .texto, .sticker]
    }
    enum Pluma: Int, CaseIterable { case lapicero, marcador, resaltador, lapiz, goma }
    enum Marcador: Int, CaseIterable { case tocar, pincel, lazo }

    @ObservationIgnored let foto: FotoEditable
    @ObservationIgnored let video: VideoEditable?
    var modos: [Modo] { video == nil ? Modo.deFoto : Modo.deVideo }
    @ObservationIgnored var estudio: Cocina.Estudio?
    private(set) var receta: Receta
    private(set) var pasos: [Receta]
    private(set) var paso = 0

    var modo: Modo = .luz { didSet { if modo != oldValue { alCambiarModo?(oldValue) } } }
    var perilla: Perilla = .brillo
    var miniaturas: [UIImage] = []

    // Dibujar
    var pluma: Pluma = .lapicero { didSet { alCambiarPluma?() } }
    var colorPluma = UIColor.white { didSet { alCambiarPluma?() } }
    var grosorPluma: CGFloat = 0.35 { didSet { alCambiarPluma?() } }

    // Textos y stickers
    var elegido: UUID? { didSet { if elegido != oldValue { alElegir?() } } }

    // Borrar
    var marcador: Marcador = .pincel
    var grosorPincel: CGFloat = 0.4
    var hayMarca = false
    var borrando = false

    // Video
    var cuadros: [UIImage] = []
    /// Por dónde va, en segundos del original.
    var va = 0.0
    var andando = false
    /// Cuánto falta para terminar de guardar.
    var avance: Double?
    @ObservationIgnored var alIr: ((Double, _ exacto: Bool) -> Void)?
    @ObservationIgnored var alJugar: (() -> Void)?
    @ObservationIgnored var alTiempo: ((Tiempo) -> Void)?
    @ObservationIgnored var alPedirMusica: (() -> Void)?

    var comparando = false { didSet { if comparando != oldValue { alPintar?() } } }
    var guardando = false
    var cargando = true

    @ObservationIgnored var alPintar: (() -> Void)?
    @ObservationIgnored var alMover: ((_ animado: Bool) -> Void)?
    @ObservationIgnored var alCambiarModo: ((Modo) -> Void)?
    @ObservationIgnored var alCambiarPluma: (() -> Void)?
    @ObservationIgnored var alElegir: (() -> Void)?
    @ObservationIgnored var alAdornar: (() -> Void)?
    @ObservationIgnored var alPedirTexto: ((UUID?) -> Void)?
    @ObservationIgnored var alPedirSticker: (() -> Void)?
    @ObservationIgnored var alBorrar: (() -> Void)?
    @ObservationIgnored var alSoltarMarca: (() -> Void)?
    @ObservationIgnored var alGuardar: ((_ copia: Bool) -> Void)?
    @ObservationIgnored var alCancelar: (() -> Void)?
    @ObservationIgnored var alMedir: ((CGFloat) -> Void)?

    init(_ f: FotoEditable, video v: VideoEditable? = nil) {
        foto = f
        video = v
        var r = Receta()
        r.corte = Corte(entera: f.tam)
        if let v {
            r.tiempo.total = v.dura
            r.tiempo.hasta = v.dura
        }
        receta = r
        pasos = [r]
        if v != nil { modo = .cortar }
    }

    var tocada: Bool { !receta.intacta(foto.tam) }
    var puedeDeshacer: Bool { paso > 0 }
    var puedeRehacer: Bool { paso + 1 < pasos.count }
    var puedeReemplazar: Bool {
        guard let a = foto.asset else { return false }
        return a.canPerform(.content) && !a.mediaSubtypes.contains(.photoLive) && a.playbackStyle != .imageAnimated
    }

    /// Cambia algo mientras el dedo se mueve. No queda como paso hasta `anotar`.
    func cambiar(_ f: (inout Receta) -> Void) {
        let antes = receta
        f(&receta)
        avisar(antes)
    }

    /// Lo de ahora queda como un paso al que se puede volver.
    func anotar() {
        guard pasos[paso] != receta else { return }
        pasos.removeSubrange((paso + 1)...)
        pasos.append(receta)
        if pasos.count > 60 { pasos.removeFirst() }
        paso = pasos.count - 1
    }

    func hacer(_ f: (inout Receta) -> Void) {
        cambiar(f)
        anotar()
    }

    func deshacer() { ir(paso - 1) }
    func rehacer() { ir(paso + 1) }

    private func ir(_ n: Int) {
        guard pasos.indices.contains(n) else { return }
        let antes = receta
        paso = n
        receta = pasos[n]
        if let e = elegido, !receta.adornos.contains(where: { $0.id == e }) { elegido = nil }
        avisar(antes, animado: true)
    }

    private func avisar(_ antes: Receta, animado: Bool = false) {
        if antes.corte != receta.corte { alMover?(animado) }
        if antes.tiempo != receta.tiempo { alTiempo?(antes.tiempo) }
        if antes.dibujo != receta.dibujo || antes.adornos != receta.adornos { alAdornar?() }
        if antes.luz != receta.luz || antes.filtro != receta.filtro || antes.fuerza != receta.fuerza || antes.espejo != receta.espejo || antes.borrados != receta.borrados
            || (receta.luz[.vineta] != 0 && antes.corte != receta.corte) { alPintar?() }
    }

    // MARK: Atajos de cada herramienta

    /// Auto está puesto cuando la luz es justo la que aconseja.
    var esAuto: Bool { estudio.map { receta.luz == $0.auto } ?? false }

    func auto() {
        guard let e = estudio else { return }
        let ya = esAuto
        hacer { $0.luz = ya ? Luz() : e.auto }
    }

    func voltear() {
        let W = foto.tam.width
        hacer { r in
            r.espejo.toggle()
            r.corte.centro.x = W - r.corte.centro.x
            r.corte.fino = -r.corte.fino
            if r.corte.cuartos % 2 != 0 { r.corte.cuartos = (r.corte.cuartos + 2) % 4 }
            for i in r.adornos.indices {
                r.adornos[i].centro.x = 1 - r.adornos[i].centro.x
                r.adornos[i].giro = -r.adornos[i].giro
            }
            r.dibujo = r.dibujo.transformed(using: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: FotoEditable.anchoDibujo, ty: 0))
        }
    }

    func cuarto() {
        hacer { r in
            // Gira hacia la izquierda, como en las demás galerías.
            r.corte.cuartos = (r.corte.cuartos + 1) % 4
            r.corte.tam = CGSize(width: r.corte.tam.height, height: r.corte.tam.width)
            r.corte.amplio = CGSize(width: r.corte.amplio.height, height: r.corte.amplio.width)
            r.corte.forma = r.corte.forma.map { 1 / $0 }
        }
    }

    /// Cambia la proporción y deja el recorte más grande que quepa.
    func forma(_ f: CGFloat?) {
        let t = foto.tam
        hacer { r in
            r.corte.forma = f
            guard let f else { return }
            // Parte de lo que se está viendo, para no perder el encuadre.
            let area = r.corte.tam
            var w = max(area.width, area.height * f), h = w / f
            if w > max(t.width, t.height) * 2 { w = max(t.width, t.height) * 2; h = w / f }
            r.corte.tam = CGSize(width: w, height: h)
            r.corte.acomodar(en: t)
            r.corte.amplio = r.corte.tam
        }
    }

    func recorteEntero() {
        let t = foto.tam
        hacer { r in
            let c = r.corte.cuartos
            r.corte = Corte(entera: t)
            r.corte.cuartos = c
            if c % 2 != 0 { r.corte.tam = CGSize(width: t.height, height: t.width) }
            r.corte.amplio = r.corte.tam
        }
    }

    func adorno(_ id: UUID?) -> Adorno? { id.flatMap { i in receta.adornos.first { $0.id == i } } }

    func tocarAdorno(_ id: UUID, anota: Bool = true, _ f: (inout Adorno) -> Void) {
        guard let i = receta.adornos.firstIndex(where: { $0.id == id }) else { return }
        cambiar { f(&$0.adornos[i]) }
        if anota { anotar() }
    }

    func quitarAdorno(_ id: UUID) {
        hacer { $0.adornos.removeAll { $0.id == id } }
        if elegido == id { elegido = nil }
    }

    /// Pone algo nuevo al centro de lo que se ve, derecho aunque la foto esté girada.
    func poner(_ q: Adorno.Que, ancho: CGFloat) {
        let c = receta.corte, t = foto.tam
        // Sale al medio. Si ahí ya hay algo, sale un poco más abajo o más arriba, para que no se tapen.
        var centro = c.centro
        for k in [0, 0.19, -0.19, 0.36, -0.36] as [CGFloat] {
            let d = CGPoint(x: 0, y: k * c.tam.height).applying(CGAffineTransform(rotationAngle: c.angulo))
            centro = CGPoint(x: c.centro.x + d.x, y: c.centro.y + d.y)
            if !receta.adornos.contains(where: { hypot($0.centro.x * t.width - centro.x, $0.centro.y * t.height - centro.y) < 0.1 * min(c.tam.width, c.tam.height) }) { break }
        }
        let a = Adorno(que: q, centro: CGPoint(x: centro.x / t.width, y: centro.y / t.height), ancho: ancho * c.tam.width / t.width, giro: c.angulo)
        hacer { $0.adornos.append(a) }
        elegido = a.id
    }
}
