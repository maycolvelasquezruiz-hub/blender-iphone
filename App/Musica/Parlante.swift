import AVFoundation

/// Toca los archivos de música y los pasa por el ecualizador. Entiende Opus, AAC, ALAC, MP3, FLAC y WAV.
/// Todo ocurre en su propia cola: prender el sonido del iPhone a veces demora y la pantalla no tiene por qué esperarlo.
final class Parlante: @unchecked Sendable {
    private let cola = DispatchQueue(label: "musica.parlante", qos: .userInitiated)
    // Se arman en la cola la primera vez que hacen falta: así la pantalla no espera por ellos.
    private lazy var motor = AVAudioEngine()
    private lazy var nodo = AVAudioPlayerNode()
    private lazy var mezcla = AVAudioMixerNode()
    private lazy var bandas = AVAudioUnitEQ(numberOfBands: Ecualizacion.frecuencias.count)
    /// Cuida que al subir una parte del sonido nada llegue a raspar.
    private lazy var tope = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter, componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0, componentFlagsMask: 0))

    private var armado = false
    private var archivo: AVAudioFile?
    private var formato: AVAudioFormat?
    private var desde: AVAudioFramePosition = 0
    private var quieto = 0.0
    private var andando = false
    private var vuelta = 0
    private var avisos: [NSObjectProtocol] = []

    /// Llegan en el hilo principal.
    var alTerminar: (() -> Void)?
    var alFallar: ((String) -> Void)?

    // MARK: Lo que se le pide

    /// Abre un archivo. Devuelve cuánto dura, o nada si el iPhone no lo entiende.
    func abrir(_ u: URL, en s: Double = 0, sonar: Bool, _ listo: @escaping (Double?) -> Void) {
        cola.async { [self] in
            vuelta += 1
            if armado { nodo.stop() }
            andando = false
            guard let a = try? AVAudioFile(forReading: u), a.length > 0 else {
                archivo = nil
                return DispatchQueue.main.async { listo(nil) }
            }
            archivo = a
            quieto = min(max(0, s), dura)
            let d = dura
            DispatchQueue.main.async { listo(d) }
            if sonar { arrancar() }
        }
    }

    func seguir() { cola.async { [self] in if !andando { arrancar() } } }

    func pausar() {
        cola.async { [self] in
            guard andando else { return }
            quieto = ahora()
            andando = false
            vuelta += 1
            nodo.pause()
            motor.pause()
        }
    }

    func ir(a s: Double) {
        cola.async { [self] in
            quieto = min(max(0, s), dura)
            guard andando else { return }
            programar()
            nodo.play()
        }
    }

    func cerrar() {
        cola.async { [self] in
            vuelta += 1
            andando = false
            archivo = nil
            quieto = 0
            guard armado else { return }
            nodo.stop()
            motor.stop()
        }
    }

    /// Por dónde va la canción.
    func tiempo(_ listo: @escaping (Double) -> Void) {
        cola.async { [self] in
            let t = ahora()
            if andando { quieto = t }
            DispatchQueue.main.async { listo(t) }
        }
    }

    func ecualizar(_ g: [Float], prendido: Bool) {
        cola.async { [self] in
            for (i, x) in g.enumerated() where i < bandas.bands.count { bandas.bands[i].gain = x }
            // Se baja un poco el conjunto para que lo que sube tenga lugar.
            bandas.globalGain = -max(0, g.max() ?? 0) * 0.5
            bandas.bypass = !prendido
            tope.bypass = !prendido
        }
    }

    // MARK: Por dentro (siempre en la cola)

    private var ritmo: Double { archivo?.processingFormat.sampleRate ?? 48000 }
    private var dura: Double { Double(archivo?.length ?? 0) / ritmo }

    private func ahora() -> Double {
        guard andando, motor.isRunning, let t = nodo.lastRenderTime, t.isSampleTimeValid, let p = nodo.playerTime(forNodeTime: t), p.sampleTime >= 0 else { return quieto }
        return min(dura, (Double(desde) + Double(p.sampleTime)) / ritmo)
    }

    private func arrancar() {
        guard let archivo else { return }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback)
            try s.setActive(true)
            armar(archivo.processingFormat)
            if !motor.isRunning {
                motor.prepare()
                try motor.start()
            }
            if quieto >= dura - 0.05 { quieto = 0 }
            programar()
            nodo.play()
            andando = true
        } catch {
            andando = false
            NSLog("música: no prende \(error)")
            DispatchQueue.main.async { self.alFallar?("El iPhone no dejó sonar la música ahora") }
        }
    }

    /// Archivo → mezcla (pone todo a la misma medida) → ecualizador → tope → parlante.
    private func armar(_ f: AVAudioFormat) {
        if !armado {
            armado = true
            for n in [nodo, mezcla, bandas, tope] as [AVAudioNode] { motor.attach(n) }
            for (i, b) in bandas.bands.enumerated() {
                let ultima = Ecualizacion.frecuencias.count - 1
                b.filterType = i == 0 ? .lowShelf : i == ultima ? .highShelf : .parametric
                b.frequency = Ecualizacion.frecuencias[i]
                b.bandwidth = i < 4 ? 1.3 : 0.9
                b.bypass = false
            }
            enchufar()
            avisos.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: motor, queue: nil) { [weak self] _ in
                self?.cola.async { self?.cambioDeSalida() }
            })
        }
        guard formato != f else { return }
        formato = f
        motor.connect(nodo, to: mezcla, format: f)
    }

    private func enchufar() {
        let sale = motor.outputNode.outputFormat(forBus: 0).sampleRate
        let comun = AVAudioFormat(standardFormatWithSampleRate: sale > 0 ? sale : 48000, channels: 2)
        motor.connect(mezcla, to: bandas, format: comun)
        motor.connect(bandas, to: tope, format: comun)
        motor.connect(tope, to: motor.mainMixerNode, format: comun)
    }

    /// Se conectaron o quitaron audífonos o un parlante: se vuelve a enchufar y sigue donde iba.
    private func cambioDeSalida() {
        guard andando else { return }
        nodo.stop()
        motor.stop()
        enchufar()
        andando = false
        arrancar()
    }

    private func programar() {
        guard let archivo else { return }
        vuelta += 1
        let v = vuelta
        nodo.stop()
        desde = min(archivo.length - 1, AVAudioFramePosition(quieto * ritmo))
        nodo.scheduleSegment(archivo, startingFrame: desde, frameCount: AVAudioFrameCount(archivo.length - desde), at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            self.cola.async {
                guard self.vuelta == v else { return }
                self.andando = false
                self.quieto = self.dura
                DispatchQueue.main.async { self.alTerminar?() }
            }
        }
    }
}
