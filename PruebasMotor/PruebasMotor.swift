import AVFoundation
import CoreImage
import ImageIO
import UIKit
import XCTest
@testable import Galeria

/// Compara los cuadros que crea la cámara lenta con los cuadros reales del video.
final class PruebasMotor: XCTestCase {
    private func leer(_ nombre: String, _ ext: String, _ diez: Bool, _ n: Int) async throws -> [(CVPixelBuffer, CMTime)] {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nombre, withExtension: ext), "falta \(nombre)")
        let v = AVURLAsset(url: u)
        let pistas = try await v.loadTracks(withMediaType: .video)
        let pista = try XCTUnwrap(pistas.first)
        let l = try AVAssetReader(asset: v)
        let s = AVAssetReaderTrackOutput(track: pista, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: diez ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        l.add(s)
        XCTAssertTrue(l.startReading())
        var r: [(CVPixelBuffer, CMTime)] = []
        while r.count < n, let m = s.copyNextSampleBuffer() {
            if let b = CMSampleBufferGetImageBuffer(m) { r.append((b, CMSampleBufferGetPresentationTimeStamp(m))) }
        }
        return r
    }

    /// Brillo de cada punto, de 0 a 1.
    private func brillo(_ b: CVPixelBuffer) -> [Float] {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let w = CVPixelBufferGetWidthOfPlane(b, 0), h = CVPixelBufferGetHeightOfPlane(b, 0), fila = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
        let base = CVPixelBufferGetBaseAddressOfPlane(b, 0)!
        let diez = CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        var r = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            let l = base + y * fila
            if diez {
                let p = l.assumingMemoryBound(to: UInt16.self)
                for x in 0..<w { r[y * w + x] = Float(p[x]) / 65535 }
            } else {
                let p = l.assumingMemoryBound(to: UInt8.self)
                for x in 0..<w { r[y * w + x] = Float(p[x]) / 255 }
            }
        }
        return r
    }

    private func parecido(_ a: [Float], _ b: [Float]) -> Double {
        var s = 0.0
        for i in 0..<a.count { let d = Double(a[i] - b[i]); s += d * d }
        return 10 * log10(1 / max(s / Double(a.count), 1e-10))
    }

    func testCuadrosCreados() async throws {
        let motor = try XCTUnwrap(MotorFlujo.unico, "este aparato no tiene GPU utilizable")
        for (nombre, ext, diez) in [("v_vertical", "mov", false), ("v_hdr", "mov", true)] {
            let c = try await leer(nombre, ext, diez, 44)
            XCTAssertGreaterThan(c.count, 40)
            let w = CVPixelBufferGetWidth(c[0].0), h = CVPixelBufferGetHeight(c[0].0)
            let banco = try XCTUnwrap(MotorFlujo.banco(ancho: w, alto: h, formato: CVPixelBufferGetPixelFormatType(c[0].0)))
            var nuestro = 0.0, mezcla = 0.0, tMedir = 0.0, tDibujar = 0.0, veces = 0.0
            for i in stride(from: 4, to: 40, by: 7) {
                let a = try XCTUnwrap(motor.cuadro(c[i].0, c[i].1)), b = try XCTUnwrap(motor.cuadro(c[i + 2].0, c[i + 2].1))
                var t = CACurrentMediaTime()
                let par: MotorFlujo.Par = await withCheckedContinuation { k in motor.preparar(a, b) { k.resume(returning: $0) } }
                tMedir += CACurrentMediaTime() - t
                XCTAssertFalse(par.corte, "creyó que era un cambio de escena")
                let sale = try XCTUnwrap(MotorFlujo.nuevo(banco))
                t = CACurrentMediaTime()
                let bien: Bool = await withCheckedContinuation { k in motor.dibujar(par, 0.5, en: sale) { k.resume(returning: $0) } }
                tDibujar += CACurrentMediaTime() - t
                XCTAssertTrue(bien)
                let real = brillo(c[i + 1].0), x = brillo(sale), p = brillo(c[i].0), q = brillo(c[i + 2].0)
                var m = p
                for j in 0..<m.count { m[j] = (p[j] + q[j]) / 2 }
                nuestro += parecido(x, real)
                mezcla += parecido(m, real)
                veces += 1
                if i == 11 {
                    for (n, z) in [("creado", sale), ("real", c[i + 1].0)] {
                        let ci = CIImage(cvPixelBuffer: z)
                        if let g = CIContext().createCGImage(ci, from: ci.extent) {
                            let at = XCTAttachment(image: UIImage(cgImage: g))
                            at.name = "motor \(nombre) \(n)"
                            at.lifetime = .keepAlways
                            add(at)
                        }
                    }
                }
            }
            print(String(format: "PRUEBA: motor %@ %dx%d parecido %.2f dB, mezcla simple %.2f dB, medir %.1f ms, dibujar %.1f ms",
                         nombre, w, h, nuestro / veces, mezcla / veces, tMedir / veces * 1000, tDibujar / veces * 1000))
            XCTAssertGreaterThan(nuestro, mezcla)
        }
    }

    func testGuardarLento() async throws {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "v_vertical", withExtension: "mov"))
        let v = AVURLAsset(url: u)
        let g = GuardarLento(video: v, rango: CMTimeRange(start: CMTime(value: 1, timescale: 1), duration: CMTime(value: 1, timescale: 2)))
        let t = CACurrentMediaTime()
        let r: URL? = await withCheckedContinuation { k in g.hacer { k.resume(returning: $0) } }
        let s = try XCTUnwrap(r, "no armó el video lento")
        let n = AVURLAsset(url: s)
        let d = try await n.load(.duration).seconds
        let pistas = try await n.loadTracks(withMediaType: .video)
        let pista = try XCTUnwrap(pistas.first)
        let fps = try await pista.load(.nominalFrameRate)
        print(String(format: "PRUEBA: pedazo lento de 0.5 s dura %.2f s a %.0f cuadros por segundo; tardó %.1f s", d, fps, CACurrentMediaTime() - t))
        XCTAssertEqual(d, 2, accuracy: 0.15)
        let at = XCTAttachment(contentsOfFile: s)
        at.name = "lento.mov"
        at.lifetime = .keepAlways
        add(at)
    }

    private func video(_ nombre: String, _ ext: String) throws -> AVURLAsset {
        AVURLAsset(url: try XCTUnwrap(Bundle(for: Self.self).url(forResource: nombre, withExtension: ext), "falta \(nombre)"))
    }

    /// Qué tan fuerte suena y qué nota es (de 0.3 s antes del medio a 0.3 s después).
    private func oir(_ v: AVAsset) async throws -> (fuerza: Double, nota: Double, dura: Double)? {
        guard let pista = try await v.loadTracks(withMediaType: .audio).first else { return nil }
        let l = try AVAssetReader(asset: v)
        let s = AVAssetReaderTrackOutput(track: pista, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        l.add(s)
        guard l.startReading() else { return nil }
        var x: [Float] = []
        while let m = s.copyNextSampleBuffer() {
            guard let b = CMSampleBufferGetDataBuffer(m) else { continue }
            let n = CMBlockBufferGetDataLength(b)
            var t = [Float](repeating: 0, count: n / 4)
            CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n / 4 * 4, destination: &t)
            x += t
        }
        let medio = x.count / 2, lado = min(13_230, medio)
        guard lado > 1000 else { return nil }
        let y = Array(x[(medio - lado)..<(medio + lado)])
        var suma = 0.0, cruces = 0
        for i in 1..<y.count {
            suma += Double(y[i] * y[i])
            if y[i - 1] <= 0, y[i] > 0 { cruces += 1 }
        }
        return ((suma / Double(y.count)).squareRoot(), Double(cruces) / (Double(y.count) / 44_100), Double(x.count) / 44_100)
    }

    /// El pedazo lento se guarda con su sonido, a un cuarto de velocidad: una nota de 440 baja a 110.
    func testSonidoLento() async throws {
        let v = try video("v_sonido", "mov")
        let g = GuardarLento(video: v, rango: CMTimeRange(start: CMTime(value: 1, timescale: 1), duration: CMTime(value: 1, timescale: 2)))
        let r: URL? = await withCheckedContinuation { k in g.hacer { k.resume(returning: $0) } }
        let n = AVURLAsset(url: try XCTUnwrap(r, "no armó el video lento"))
        let d = try await n.load(.duration).seconds
        let oido = try await oir(n)
        let o = try XCTUnwrap(oido, "el video lento salió sin sonido")
        print(String(format: "PRUEBA: sonido lento, video %.2f s, sonido %.2f s, fuerza %.3f, nota %.0f", d, o.dura, o.fuerza, o.nota))
        XCTAssertEqual(d, 2, accuracy: 0.1)
        XCTAssertGreaterThan(o.fuerza, 0.02)
        XCTAssertEqual(o.nota, 110, accuracy: 8)
    }

    /// En lento se puede pausar, seguir y repetir: no vuelve a la velocidad normal ni se apaga el sonido.
    @MainActor
    func testPausarYSeguirEnLento() async throws {
        func esperar(_ s: Double) async throws { try await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        let it = AVPlayerItem(asset: try video("v_sonido", "mov"))
        let s = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        it.add(s)
        it.audioTimePitchAlgorithm = .varispeed
        let j = AVPlayer(playerItem: it)
        j.play()
        for _ in 0..<200 where j.currentTime().seconds < 0.3 { try await esperar(0.05) }
        try XCTSkipIf(j.currentTime().seconds < 0.3, "aquí el reproductor no avanza")

        let l = CamaraLenta(jugador: j, salida: s, capa: AVSampleBufferDisplayLayer(), cuadrosPorSegundo: 30)
        l.empezar()
        XCTAssertEqual(j.rate, 0.25)
        try await esperar(1)
        j.pause()
        l.pausar()
        let quieto = l.visto.seconds
        try await esperar(0.6)
        XCTAssertEqual(l.visto.seconds, quieto, accuracy: 0.05, "en pausa se movió")

        let a = j.currentTime().seconds
        j.play()
        l.seguir()
        XCTAssertEqual(j.rate, 0.25, "al seguir dejó de ir lento")
        XCTAssertFalse(j.isMuted, "en lento se quedó sin sonido")
        try await esperar(2)
        let b = j.currentTime().seconds
        print(String(format: "PRUEBA: después de la pausa, en 2 s avanzó %.2f s; %.0f cuadros por segundo", b - a, l.ritmo))
        XCTAssertEqual(b - a, 0.5, accuracy: 0.2)

        // Repetir desde el principio sin salir de lento.
        l.saltar()
        _ = await j.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        l.empezarPedazo(en: .zero)
        j.play()
        l.seguir()
        try await esperar(1.2)
        print(String(format: "PRUEBA: al repetir va por %.2f s y se ve %.2f s", j.currentTime().seconds, l.visto.seconds))
        XCTAssertLessThan(l.visto.seconds, 0.7)
        XCTAssertGreaterThan(l.visto.seconds, 0.05)
        let r = l.terminar(velocidad: 1)
        XCTAssertEqual(r.start.seconds, 0, accuracy: 0.01)
        XCTAssertEqual(j.rate, 1)
        XCTAssertEqual(j.defaultRate, 1)
        j.pause()
    }

    /// La captura sale en la resolución real del video, derecha, y con brillo HDR si el video lo tiene.
    func testCaptura() async throws {
        for (nombre, ext, w, h, hdr) in [("v_vertical", "mov", 720, 1280, false), ("v_sonido", "mov", 640, 360, false), ("v_hdr", "mov", 540, 960, true)] {
            let v = try video(nombre, ext)
            let t = CACurrentMediaTime()
            let c = await Captura.foto(v, en: CMTime(value: 2, timescale: 1))
            let tardo = CACurrentMediaTime() - t
            let f = try XCTUnwrap(c, "no capturó \(nombre)")
            let o = try XCTUnwrap(CGImageSourceCreateWithData(f.datos as CFData, nil))
            let p = CGImageSourceCopyPropertiesAtIndex(o, 0, nil) as? [CFString: Any]
            let ancho = p?[kCGImagePropertyPixelWidth] as? Int ?? 0, alto = p?[kCGImagePropertyPixelHeight] as? Int ?? 0
            let brillo = [kCGImageAuxiliaryDataTypeISOGainMap, kCGImageAuxiliaryDataTypeHDRGainMap].contains { CGImageSourceCopyAuxiliaryDataInfoAtIndex(o, 0, $0) != nil }
            print("PRUEBA: captura \(nombre) \(ancho)x\(alto) \(f.nombre) \(f.datos.count / 1024) KB, HDR \(brillo), tardó \(String(format: "%.2f", tardo)) s")
            XCTAssertEqual(ancho, w)
            XCTAssertEqual(alto, h)
            XCTAssertEqual(brillo, hdr)
            // En el último instante del video también tiene que salir.
            let d = try await v.load(.duration)
            let ultimo = await Captura.foto(v, en: d)
            XCTAssertNotNil(ultimo, "no captura el final de \(nombre)")
            let at = XCTAttachment(data: f.datos, uniformTypeIdentifier: "public.heic")
            at.name = "captura \(nombre).heic"
            at.lifetime = .keepAlways
            add(at)
        }
    }
}
