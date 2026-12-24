import AVFoundation
import Photos
import VideoToolbox

/// Convierte el pedazo que se vio lento en un video nuevo, igual de fluido y con su sonido lento, y lo guarda en las fotos.
final class GuardarLento {
    private let video: AVAsset
    private let rango: CMTimeRange
    private let cola = DispatchQueue(label: "galeria.guardarLento", qos: .userInitiated)
    private var cancelado = false
    var avance: ((Double) -> Void)?

    init(video: AVAsset, rango: CMTimeRange) {
        self.video = video
        self.rango = rango
    }

    func cancelar() { cancelado = true }

    func hacer(_ fin: @escaping (URL?) -> Void) {
        Task.detached(priority: .userInitiated) { [self] in
            let r = await armar()
            await MainActor.run { fin(r) }
        }
    }

    private func armar() async -> URL? {
        guard let motor = MotorFlujo.unico, let pista = try? await video.loadTracks(withMediaType: .video).first,
              let giro = try? await pista.load(.preferredTransform), let formatos = try? await pista.load(.formatDescriptions) else { return nil }
        let f = formatos.first
        let hdr = f.map(GuardarLento.esHDR) ?? false
        let formato = hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

        guard let lector = try? AVAssetReader(asset: video) else { return nil }
        let s = AVAssetReaderTrackOutput(track: pista, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: formato,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        s.alwaysCopiesSampleData = false
        guard lector.canAdd(s) else { return nil }
        lector.add(s)
        let antes = CMTimeMaximum(.zero, CMTimeSubtract(rango.start, CMTime(value: 1, timescale: 20)))
        lector.timeRange = CMTimeRange(start: antes, end: CMTimeAdd(rango.end, CMTime(value: 1, timescale: 20)))
        guard lector.startReading() else { return nil }

        func leer() -> MotorFlujo.Cuadro? {
            while let m = s.copyNextSampleBuffer() {
                if let b = CMSampleBufferGetImageBuffer(m) { return motor.cuadro(b, CMSampleBufferGetPresentationTimeStamp(m)) }
            }
            return nil
        }
        guard var a = leer() else { return nil }

        let w = CVPixelBufferGetWidth(a.buffer), h = CVPixelBufferGetHeight(a.buffer)
        let u = Compartir.nuevo("Lento.mov")
        guard let escritor = try? AVAssetWriter(outputURL: u, fileType: .mov) else { return nil }
        var compresion: [String: Any] = [AVVideoAverageBitRateKey: max(6_000_000, w * h * (hdr ? 9 : 7))]
        if hdr { compresion[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String }
        var ajustes: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: compresion,
        ]
        if let c = GuardarLento.colores(a.buffer) { ajustes[AVVideoColorPropertiesKey] = c }
        if !escritor.canApply(outputSettings: ajustes, forMediaType: .video) {
            ajustes = [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h]
        }
        let e = AVAssetWriterInput(mediaType: .video, outputSettings: ajustes)
        e.transform = giro
        e.expectsMediaDataInRealTime = false
        let puente = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: e, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: formato,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard escritor.canAdd(e) else { return nil }
        escritor.add(e)
        let sonido = await prepararSonido()
        let conSonido = sonido.map { escritor.canAdd($0.entrada) } ?? false
        if conSonido, let sonido { escritor.add(sonido.entrada) }
        guard escritor.startWriting() else { return nil }
        escritor.startSession(atSourceTime: .zero)
        // El sonido se escribe a la vez que la imagen, por su lado.
        let copia = Task.detached(priority: .userInitiated) { if conSonido, let sonido { await sonido.escribir() } }

        // 60 cuadros por segundo en el video nuevo; cada segundo real dura cuatro.
        let porSegundo = 60.0
        let lentitud = Double(1 / CamaraLenta.factor)
        let t0 = rango.start.seconds, total = max(0.05, rango.duration.seconds)
        var n = 0
        var bien = true
        let banco = puente.pixelBufferPool ?? MotorFlujo.banco(ancho: w, alto: h, formato: formato)
        while bien, !cancelado, let banco, let b = leer() {
            let ta = a.tiempo.seconds, tb = b.tiempo.seconds
            defer { a = b }
            guard tb > ta else { continue }
            let hasta = min(tb, rango.end.seconds)
            var t = t0 + Double(n) / porSegundo / lentitud
            guard t < hasta else { continue }
            let par = await withCheckedContinuation { (c: CheckedContinuation<MotorFlujo.Par?, Never>) in
                let si = motor.preparar(a, b) { c.resume(returning: $0) }
                if !si { c.resume(returning: nil) }
            }
            guard let par else {
                bien = false
                break
            }
            while bien, t < hasta {
                while !e.isReadyForMoreMediaData, escritor.status == .writing { try? await Task.sleep(nanoseconds: 4_000_000) }
                guard escritor.status == .writing, let sale = MotorFlujo.nuevo(banco) else {
                    bien = false
                    break
                }
                CVBufferPropagateAttachments(par.a.buffer, sale)
                let x = Float(min(max((t - ta) / (tb - ta), 0), 1))
                let dibujado = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                    let si = motor.dibujar(par, x, en: sale) { c.resume(returning: $0) }
                    if !si { c.resume(returning: false) }
                }
                bien = dibujado && puente.append(sale, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(porSegundo)))
                n += 1
                t = t0 + Double(n) / porSegundo / lentitud
            }
            let p = min(1, (tb - t0) / total)
            let aviso = avance
            await MainActor.run { aviso?(p) }
            if tb >= rango.end.seconds { break }
        }
        lector.cancelReading()
        guard bien, !cancelado, n > 1 else {
            // Primero se detiene el sonido: no se puede cancelar mientras algo sigue escribiendo.
            if conSonido { sonido?.parar() }
            await copia.value
            escritor.cancelWriting()
            motor.descansar()
            return nil
        }
        e.markAsFinished()
        await copia.value
        // El video dura justo lo que se vio lento, aunque el sonido traiga un poquito más.
        escritor.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(porSegundo)))
        await escritor.finishWriting()
        motor.descansar()
        return escritor.status == .completed ? u : nil
    }

    /// El sonido del mismo pedazo, estirado igual que la imagen: sale lento y grave.
    private final class SonidoLento: @unchecked Sendable {
        let entrada: AVAssetWriterInput
        private let lector: AVAssetReader
        private let salida: AVAssetReaderOutput
        /// Todo lo de aquí adentro pasa en esta cola, uno por uno.
        private let cola = DispatchQueue(label: "galeria.sonidoLento", qos: .userInitiated)
        private var espera: CheckedContinuation<Void, Never>?
        private var listo = false

        init(entrada: AVAssetWriterInput, lector: AVAssetReader, salida: AVAssetReaderOutput) {
            self.entrada = entrada
            self.lector = lector
            self.salida = salida
        }

        /// Vuelve cuando ya escribió todo el sonido, o cuando se le pide parar.
        func escribir() async {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                cola.async { [self] in
                    if listo { return c.resume() }
                    espera = c
                    entrada.requestMediaDataWhenReady(on: cola) { [self] in
                        while !listo, entrada.isReadyForMoreMediaData {
                            if let m = salida.copyNextSampleBuffer(), entrada.append(m) { continue }
                            cerrar()
                        }
                    }
                }
            }
        }

        func parar() { cola.async { [self] in cerrar() } }

        private func cerrar() {
            guard !listo else { return }
            listo = true
            entrada.markAsFinished()
            lector.cancelReading()
            espera?.resume()
            espera = nil
        }
    }

    private func prepararSonido() async -> SonidoLento? {
        guard let pista = try? await video.loadTracks(withMediaType: .audio).first, let suyo = try? await pista.load(.timeRange) else { return nil }
        let parte = rango.intersection(suyo)
        guard parte.isValid, parte.duration.seconds > 0.02 else { return nil }
        let mezcla = AVMutableComposition()
        guard let t = mezcla.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let desfase = CMTimeSubtract(parte.start, rango.start)
        if desfase > .zero { t.insertEmptyTimeRange(CMTimeRange(start: .zero, duration: desfase)) }
        do { try t.insertTimeRange(parte, of: pista, at: desfase) } catch { return nil }
        let largo = CMTimeAdd(desfase, parte.duration)
        t.scaleTimeRange(CMTimeRange(start: .zero, duration: largo), toDuration: CMTimeMultiplyByFloat64(largo, multiplier: Double(1 / CamaraLenta.factor)))
        guard let lector = try? AVAssetReader(asset: mezcla) else { return nil }
        let salida = AVAssetReaderAudioMixOutput(audioTracks: [t], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        salida.audioTimePitchAlgorithm = .varispeed
        salida.alwaysCopiesSampleData = false
        guard lector.canAdd(salida) else { return nil }
        lector.add(salida)
        guard lector.startReading() else { return nil }
        let entrada = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000,
        ])
        entrada.expectsMediaDataInRealTime = false
        return SonidoLento(entrada: entrada, lector: lector, salida: salida)
    }

    static func esHDR(_ f: CMFormatDescription) -> Bool {
        guard let t = CMFormatDescriptionGetExtension(f, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String else { return false }
        return t == (kCVImageBufferTransferFunction_ITU_R_2100_HLG as String) || t == (kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String)
    }

    private static func colores(_ b: CVPixelBuffer) -> [String: Any]? {
        guard let p = CVBufferCopyAttachment(b, kCVImageBufferColorPrimariesKey, nil),
              let t = CVBufferCopyAttachment(b, kCVImageBufferTransferFunctionKey, nil),
              let m = CVBufferCopyAttachment(b, kCVImageBufferYCbCrMatrixKey, nil) else { return nil }
        return [AVVideoColorPrimariesKey: p, AVVideoTransferFunctionKey: t, AVVideoYCbCrMatrixKey: m]
    }
}
