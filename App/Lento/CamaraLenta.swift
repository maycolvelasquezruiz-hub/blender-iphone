import AVFoundation
import UIKit

/// El video va a un cuarto de velocidad, con su sonido, y se crean los cuadros que faltan.
/// Se puede pausar, seguir y saltar a otra parte sin salir de lento.
final class CamaraLenta: NSObject {
    static let factor: Float = 0.25

    private let jugador: AVPlayer
    private let salida: AVPlayerItemVideoOutput
    private let capa: AVSampleBufferDisplayLayer
    private let cuadrosPorSegundo: Double
    private var enlace: CADisplayLink?
    private var ultimo: MotorFlujo.Cuadro?
    private var pares: [MotorFlujo.Par] = []
    private var enCola = 0
    private var dibujando = 0
    private var banco: CVPixelBufferPool?
    private var bancoTam = (0, 0, OSType(0))
    private var intervalo: Double
    /// Momento del video que se está mostrando.
    private var momento = 0.0
    private var ultimoPaso = 0.0
    /// Cuánto se adelanta lo ya preparado a lo que va el reproductor, en el peor caso reciente.
    private var ventaja = 1.0
    private var ultimoMostrado = (-1.0, Float(-1))
    private var vivo = false
    private var sello = 0
    /// Cuándo llegó el último cuadro del video.
    private var llegada = 0.0

    private(set) var pausada = false
    private(set) var inicio = CMTime.zero
    /// Cuántos cuadros nuevos por segundo se están viendo.
    private(set) var ritmo = 0.0
    /// Cuántos cuadros se consiguieron antes de que tocara verlos (para las pruebas).
    private(set) var adelantados = 0
    private var cuenta = 0
    private var cuentaDesde = 0.0
    private(set) var creando = false

    init(jugador: AVPlayer, salida: AVPlayerItemVideoOutput, capa: AVSampleBufferDisplayLayer, cuadrosPorSegundo: Double) {
        self.jugador = jugador
        self.salida = salida
        self.capa = capa
        self.cuadrosPorSegundo = cuadrosPorSegundo > 1 ? cuadrosPorSegundo : 30
        intervalo = 1 / self.cuadrosPorSegundo
        super.init()
    }

    func empezar() {
        vivo = true
        sello += 1
        inicio = jugador.currentTime()
        // Con esto, cada vez que se le da reproducir vuelve a salir lento.
        jugador.defaultRate = CamaraLenta.factor
        jugador.playImmediately(atRate: CamaraLenta.factor)
        cuentaDesde = CACurrentMediaTime()
        llegada = cuentaDesde
        // Si el video ya trae muchos cuadros (cámara lenta del iPhone), con bajar la velocidad basta.
        guard cuadrosPorSegundo * Double(CamaraLenta.factor) < 50, MotorFlujo.unico != nil else { return }
        creando = true
        let l = CADisplayLink(target: self, selector: #selector(paso(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        enlace = l
    }

    /// Devuelve el pedazo del video que se vio lento.
    func terminar(velocidad: Float) -> CMTimeRange {
        let fin = jugador.currentTime()
        vivo = false
        sello += 1
        enlace?.invalidate()
        enlace = nil
        jugador.defaultRate = 1
        if velocidad > 0 { jugador.playImmediately(atRate: velocidad) } else { jugador.pause() }
        esconder()
        pares = []
        ultimo = nil
        creando = false
        MotorFlujo.unico?.descansar()
        return CMTimeRange(start: inicio, end: CMTimeMaximum(fin, inicio))
    }

    /// El pedazo que se ha visto lento hasta ahora.
    var rango: CMTimeRange { CMTimeRange(start: inicio, end: CMTimeMaximum(jugador.currentTime(), inicio)) }

    /// Momento del video que se está viendo.
    var visto: CMTime {
        creando && !capa.isHidden && momento > 0 ? CMTime(seconds: momento, preferredTimescale: 90_000) : jugador.currentTime()
    }

    /// El dibujo se queda quieto en el cuadro que se estaba viendo.
    func pausar() {
        pausada = true
        ultimoPaso = 0
    }

    func seguir() {
        pausada = false
        ultimoPaso = 0
        ventaja = 1
        llegada = CACurrentMediaTime()
        cuentaDesde = llegada
        cuenta = 0
    }

    /// El video va a saltar a otra parte: suelta los cuadros viejos y deja ver el video tal cual.
    func saltar() {
        sello += 1
        enCola = 0
        pares = []
        ultimo = nil
        ultimoMostrado = (-1, -1)
        momento = 0
        esconder()
        pausar()
    }

    /// Desde aquí empieza a contar el pedazo lento.
    func empezarPedazo(en t: CMTime) { inicio = t }

    private func esconder() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capa.isHidden = true
        CATransaction.commit()
        capa.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }

    /// Pide al video el cuadro que sigue, si se puede antes de que toque verlo.
    private func pedir(_ t: CMTime) {
        guard enCola < 3, pares.count < 6 else { return }
        var quiero = t
        if let u = ultimo {
            let sigue = CMTimeAdd(u.tiempo, CMTime(seconds: intervalo * 1.02, preferredTimescale: 90_000))
            quiero = CMTimeMaximum(t, sigue)
        }
        if !salida.hasNewPixelBuffer(forItemTime: quiero) {
            guard quiero > t, salida.hasNewPixelBuffer(forItemTime: t) else { return }
            quiero = t
        }
        var real = CMTime.invalid
        guard let b = salida.copyPixelBuffer(forItemTime: quiero, itemTimeForDisplay: &real) else { return }
        if real.isNumeric, real > t { adelantados += 1 }
        llego(b, real.isNumeric ? real : quiero)
    }

    private func llego(_ b: CVPixelBuffer, _ t: CMTime) {
        llegada = CACurrentMediaTime()
        guard let motor = MotorFlujo.unico, let c = motor.cuadro(b, t) else { return }
        guard let u = ultimo else {
            // El primer cuadro se queda fijo en pantalla: desde ahí empieza lo lento, sin salto hacia atrás.
            ultimo = c
            momento = t.seconds
            mostrar(b)
            return
        }
        let d = CMTimeSubtract(t, u.tiempo).seconds
        if d < -0.25 {
            // El video volvió atrás (se repitió): empieza de nuevo desde este cuadro.
            sello += 1
            enCola = 0
            pares = []
            ultimoMostrado = (-1, -1)
            ultimo = c
            momento = t.seconds
            mostrar(b)
            return
        }
        guard d > 0.0005 else { return }
        ultimo = c
        if d < 0.5 { intervalo = intervalo * 0.6 + d * 0.4 }
        enCola += 1
        let s = sello
        let bien = motor.preparar(u, c) { [weak self] p in
            guard let self, self.sello == s else { return }
            self.enCola -= 1
            guard self.vivo else { return }
            self.pares.append(p)
        }
        if !bien { enCola -= 1 }
    }

    @objc private func paso(_ l: CADisplayLink) {
        guard vivo, !pausada else { return }
        // Si el video deja de entregar cuadros (por ejemplo, porque se está viendo en la tele), se ve el lento normal del iPhone.
        if CACurrentMediaTime() - llegada > 0.9, !capa.isHidden, jugador.rate > 0 { saltar(); pausada = false }
        let dt = ultimoPaso > 0 ? min(l.targetTimestamp - ultimoPaso, 0.1) : 0
        ultimoPaso = l.targetTimestamp
        let t = salida.itemTime(forHostTime: l.targetTimestamp)
        guard t.isNumeric else { return }
        pedir(t)
        guard let primero = pares.first, let final = pares.last else { return }

        // Reloj propio: avanza parejo a un cuarto de velocidad y se corrige de a poquitos.
        let tope = final.b.tiempo.seconds
        ventaja = min(ventaja + dt * 0.004, tope - t.seconds)
        let meta = t.seconds + min(0, ventaja) - 0.006
        let falta = meta - momento
        if falta > 0.4 { momento = meta }
        momento += dt * Double(CamaraLenta.factor) * (1 + min(max(falta / (intervalo * 2), -0.25), 0.3))
        momento = min(max(momento, primero.a.tiempo.seconds), tope)

        while pares.count > 1, pares[0].b.tiempo.seconds <= momento { pares.removeFirst() }
        let par = pares[0]
        let a = par.a.tiempo.seconds, d = par.b.tiempo.seconds - a
        guard d > 0 else { return }
        let f = Float(min(max((momento - a) / d, 0), 1))
        guard dibujando < 3, ultimoMostrado.0 != a || abs(ultimoMostrado.1 - f) > 0.002 else { return }
        dibujar(par, f)
    }

    private func dibujar(_ par: MotorFlujo.Par, _ f: Float) {
        let b = par.a.buffer
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), formato = CVPixelBufferGetPixelFormatType(b)
        let k = min(1, 1920 / Double(max(w, h)))
        let tam = (Int((Double(w) * k / 2).rounded()) * 2, Int((Double(h) * k / 2).rounded()) * 2, formato)
        if banco == nil || bancoTam != tam {
            banco = MotorFlujo.banco(ancho: tam.0, alto: tam.1, formato: formato)
            bancoTam = tam
        }
        guard let banco, let s = MotorFlujo.nuevo(banco) else { return }
        CVBufferPropagateAttachments(b, s)
        ultimoMostrado = (par.a.tiempo.seconds, f)
        dibujando += 1
        let marca = sello
        let bien = MotorFlujo.unico?.dibujar(par, f, en: s) { [weak self] ok in
            DispatchQueue.main.async {
                guard let self else { return }
                self.dibujando -= 1
                guard ok, self.vivo, self.sello == marca else { return }
                self.mostrar(s)
            }
        } ?? false
        if !bien { dibujando -= 1 }
    }

    private func mostrar(_ b: CVPixelBuffer) {
        guard let m = CamaraLenta.muestra(b) else { return }
        let r = capa.sampleBufferRenderer
        if r.status == .failed { r.flush() }
        r.enqueue(m)
        if capa.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            capa.isHidden = false
            CATransaction.commit()
        }
        cuenta += 1
        let n = CACurrentMediaTime()
        if n - cuentaDesde > 0.5 {
            ritmo = Double(cuenta) / (n - cuentaDesde)
            cuenta = 0
            cuentaDesde = n
        }
    }

    static func muestra(_ b: CVPixelBuffer) -> CMSampleBuffer? {
        var f: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: b, formatDescriptionOut: &f) == noErr, let f else { return nil }
        var t = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var m: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: b, formatDescription: f, sampleTiming: &t, sampleBufferOut: &m) == noErr, let m else { return nil }
        if let a = CMSampleBufferGetSampleAttachmentsArray(m, createIfNecessary: true), CFArrayGetCount(a) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(a, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return m
    }
}
