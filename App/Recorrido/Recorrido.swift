#if DEBUG
import CoreImage
import AVFoundation
import Photos
import SwiftUI

/// Recorre la app sola para probarla en un iPhone simulado. No existe en la versión que se instala.
@MainActor
enum Recorrido {
    static var leido: Result<Hallazgo, Fallo>?
    static var video = ""
    private static var espero = ""
    static func llego(_ enlace: String, _ r: Result<Hallazgo, Fallo>) { if enlace == espero { leido = r } }
    static let andando = ProcessInfo.processInfo.arguments.contains("-recorrido")

    nonisolated static func preparar() { Task { @MainActor in empezar() } }

    static func ir(_ c: Pestanas.Cual, _ s: Double = 1.2) async {
        Pestanas.actual?.ir(c)
        await esperar(s)
    }

    /// Cierra lo que esté encima de las pestañas.
    static func cerrarTodo() async {
        guard let r = Ventana.clave?.rootViewController, r.presentedViewController != nil else { return }
        r.dismiss(animated: true)
        await esperar(1)
    }

    private static func empezar() {
        guard andando else { return }
        Task {
            let partes = ProcessInfo.processInfo.arguments.drop { $0 != "-recorrido" }.dropFirst().prefix { !$0.hasPrefix("-") }
            _ = await hasta(20) { Pestanas.actual != nil }
            await esperar(2)
            for p in partes { await parte(p) }
            di("FIN")
        }
    }

    nonisolated static func di(_ t: String) { FileHandle.standardError.write(Data("PRUEBA \(t)\n".utf8)) }
    static func esperar(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    /// Pide una foto de la pantalla a quien mira desde afuera y espera a que la tome.
    static func foto(_ n: String) async {
        let ok = FileManager.default.temporaryDirectory.appending(path: "foto-\(n).ok")
        try? FileManager.default.removeItem(at: ok)
        FileHandle.standardError.write(Data("PRUEBAFOTO \(n)\n".utf8))
        _ = await hasta(25) { FileManager.default.fileExists(atPath: ok.path) }
    }

    static func hasta(_ s: Double, _ si: () -> Bool) async -> Bool {
        let fin = Date().addingTimeInterval(s)
        while Date() < fin {
            if si() { return true }
            await esperar(0.1)
        }
        return si()
    }

    static func enlace(_ e: String, _ n: String, opcion: String? = nil, formato: String? = nil, bajar: Bool = true, espera: Double = 120) async {
        leido = nil
        video = ""
        espero = e
        let t = Date()
        Central.uno.ver(e)
        if n.hasPrefix("10") { await foto("\(n)-0-leyendo") }
        guard await hasta(75, { leido != nil }), let l = leido else {
            di("\(n): NO respondió")
            if let r = try? await Motor.uno.pedir("probar_hilos", [:], como: Prueba.self) { di("   hilos: \(r.respuesta)") }
            await foto("\(n)-nada")
            return await cerrar()
        }
        let tardo = String(format: "%.1f s", Date().timeIntervalSince(t))
        switch l {
        case let .failure(f):
            di("\(n): NO se pudo leer en \(tardo): \(f.texto) | sesión \(f.sesion ?? "no") | \(f.detalle.prefix(500))")
            await esperar(1)
            await foto("\(n)-fallo")
        case let .success(h):
            _ = await hasta(h.vista == nil && !h.elementos.contains { $0.movimiento != nil } ? 1 : 20) { video == "listo" || video == "falla" }
            await esperar(1)
            di("\(n): leído en \(tardo): \(h.tipo) «\(h.titulo.prefix(50))» de \(h.autor ?? "-"), \(h.opciones.map(\.nombre)), \(h.elementos.map(\.tipo)), video \(video.isEmpty ? "no hay" : video)")
            await foto("\(n)-1-vista")
            if bajar { await bajarlo(h, n, opcion, formato, espera) }
        }
        await cerrar()
    }

    private static func bajarlo(_ h: Hallazgo, _ n: String, _ opcion: String?, _ formato: String?, _ espera: Double) async {
        let op = opcion ?? (h.opciones.isEmpty ? (h.tipo == "audio" ? "musica" : "fotos") : (h.elegida ?? h.opciones[0].id))
        Gestor.uno.recien = nil
        let b = Date()
        let t = Gestor.uno.bajar(h, opcion: op, nombre: op, elementos: h.tipo == "fotos" && op != "musica" ? h.elementos.map(\.i) : nil,
                                 formato: op == "musica" ? formato ?? "original" : nil)
        await esperar(0.7)
        if Gestor.uno.recien == nil { await foto("\(n)-2-bajando") }
        _ = await hasta(espera) { Gestor.uno.recien != nil || t.fallada }
        let cuanto = String(format: "%.1f s", Date().timeIntervalSince(b))
        if let r = Gestor.uno.recien {
            di("\(n): GUARDADO (\(op)) en \(cuanto): \(r.tipo) \(r.medida) \(Medida.peso(r.peso)), miniatura \(r.miniatura != nil)")
            for a in Guardador.cosas(r.ids) {
                let albumes = PHAssetCollection.fetchAssetCollectionsContaining(a, with: .album, options: nil)
                var nombres: [String] = []
                albumes.enumerateObjects { c, _, _ in nombres.append(c.localizedTitle ?? "?") }
                di("   en Fotos: \(a.mediaType == .video ? "video" : a.mediaSubtypes.contains(.photoLive) ? "LIVE PHOTO" : "foto") \(a.pixelWidth)x\(a.pixelHeight) \(String(format: "%.1f", a.duration)) s, álbum \(nombres)")
            }
            if let c = Musica.uno.canciones.first(where: { $0.id == r.cancion }) { di("   en Música: \(c.titulo) - \(c.autor), \(Medida.tiempo(c.duracion)), portada \(c.portada != nil), \(c.tipo), \(c.archivo)") }
        } else if case let .falla(texto, s) = t.estado {
            di("\(n): NO SE GUARDÓ en \(cuanto): \(texto) | sesión \(s ?? "no")")
        } else {
            di("\(n): NO TERMINÓ en \(cuanto): \(t.texto) \(Int(t.fraccion * 100)) %")
            Gestor.uno.cancelar(t)
        }
        await esperar(0.8)
        await foto("\(n)-3-listo")
    }

    private static func cerrar() async {
        Central.uno.dejarDeVer()
        await esperar(1.2)
    }

    private static func cuatroLetras(_ t: FourCharCode) -> String {
        let b: [UInt8] = [UInt8(truncatingIfNeeded: t >> 24), UInt8(truncatingIfNeeded: t >> 16), UInt8(truncatingIfNeeded: t >> 8), UInt8(truncatingIfNeeded: t)]
        return String(bytes: b, encoding: .ascii) ?? "?"
    }

    private struct Prueba: Codable { var respuesta: String; var segundos: Double; var tamano: Int }

    private static func motorSolo() async {
        do {
            let r = try await Motor.uno.pedir("probar_js", [
                "jugador": "https://www.youtube.com/s/player/e03ac44d/player_ias.vflset/en_US/base.js", "n": ["ZdZIqFPQK-Ty8wId"],
                "sig": ["gN7a-hudCuAuPH6fByOk1_GNXN0yNMHShjZXS2VOgsEItAJz0tipeavEOmNdYN-wUtcEqD3bCXjc0iyKfAyZxCBGgIARwsSdQfJ2CJtt"],
            ], como: Prueba.self)
            let bien = r.respuesta.contains("\"wFjKc-Yt70yK1M\"")
                && r.respuesta.contains("\"ttJC2JfQdSswRAIgGBCxZyAfKyi0cjXCb3DqEctUw-NYdNmOEvaepit0zJAtIEsgOV2SXZjhSHMNy0NXNG_1kOyBf6HPuAuCauhgd\"")
            di("reto de YouTube: \(bien ? "BIEN" : "MAL \(r.respuesta.prefix(400))") en \(String(format: "%.1f", r.segundos)) s, jugador de \(r.tamano / 1000) KB")
        } catch { di("reto de YouTube: FALLÓ \(error) \((error as? Fallo)?.detalle ?? "")") }
        for cual in ["vp9.webm", "vp9_10.webm"] {
            do {
                let r = try await Motor.uno.pedir("probar_convertir", ["cual": cual, "carpeta": FileManager.default.temporaryDirectory.path], como: Prueba.self)
                let u = URL(filePath: r.respuesta), a = AVURLAsset(url: u)
                var que: [String] = []
                for p in try await a.load(.tracks) {
                    let f = try await p.load(.formatDescriptions).first
                    let m = try await p.load(.naturalSize)
                    let tipo = f.map { cuatroLetras(CMFormatDescriptionGetMediaSubType($0)) } ?? "?"
                    que.append("\(p.mediaType.rawValue) \(tipo) \(Int(m.width))x\(Int(m.height))")
                }
                let ids = try await Guardador.guardar([Archivo(tipo: "video", ruta: u.path, peso: 1)], album: "Prueba")
                di("convertir \(cual): BIEN en \(String(format: "%.1f", r.segundos)) s, \(que), \(String(format: "%.2f", try await a.load(.duration).seconds)) s, entró a Fotos \(Guardador.cosas(ids).count == 1)")
            } catch { di("convertir \(cual): FALLÓ \(error) \((error as? Fallo)?.detalle ?? "")") }
        }
    }

    /// Lo que se ve en cada pantalla de la galería.
    private static func galeria() async {
        await ir(.fotos)
        await foto("g1-fotos")
        await ir(.albumes, 2)
        await foto("g2-albumes")
        await ir(.menu, 2)
        await foto("g3-menu")
        let nav = Pestanas.actual?.selectedViewController as? UINavigationController
        nav?.pushViewController(ColeccionesVC(), animated: false)
        await esperar(2)
        await foto("g4-colecciones")
        nav?.popViewController(animated: false)
        await ir(.fotos)
        let fotos = Pestanas.actual?.selectedViewController as? UINavigationController
        fotos?.pushViewController(BuscarVC(), animated: false)
        await esperar(2.5)
        await foto("g5-buscar")
        fotos?.popViewController(animated: false)
        await esperar(1)
    }

    /// Prueba que el parlante lea cada formato, sepa cuánto dura y adelante bien.
    private static func sonidos() async {
        for u in ((try? FileManager.default.contentsOfDirectory(at: URL.temporaryDirectory.appending(path: "sonidos"), includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
            do {
                let a = try AVAudioFile(forReading: u)
                let f = a.processingFormat
                a.framePosition = a.length / 2
                let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 4800)!
                try a.read(into: b)
                di("sonido \(u.lastPathComponent): dura \(String(format: "%.3f", Double(a.length) / f.sampleRate)) s, \(Int(f.sampleRate)) Hz, \(f.channelCount) canales, leyó \(b.frameLength) a la mitad")
            } catch { di("sonido \(u.lastPathComponent): NO SE PUDO ABRIR \(error)") }
        }
    }

    static weak var editor: EditorVC?
    static weak var creador: Creador?

    /// Deja una copia del archivo guardado para revisarlo desde afuera.
    private static func sacar(_ a: PHAsset, _ nombre: String) async {
        guard let r = Compartir.recurso(a) else { return }
        let d = URL.temporaryDirectory.appending(path: "salidas", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let u = d.appending(path: nombre + "." + (r.originalFilename as NSString).pathExtension)
        try? FileManager.default.removeItem(at: u)
        try? await PHAssetResourceManager.default().writeData(for: r, toFile: u, options: nil)
    }

    private static func primeras(_ n: Int, desde: Int = 0, videos: Bool = false) -> [PHAsset] {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if !videos { o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue) }
        let r = PHAsset.fetchAssets(with: o)
        return (desde..<min(r.count, desde + n)).map { r.object(at: $0) }
    }

    /// Abre un creador, le toma una foto y guarda.
    private static func crear(_ c: Creacion, _ nombre: String, _ a: [PHAsset], espera: Double = 4, guardar: Bool = true) async {
        guard let v = Ventana.arriba else { return }
        var nuevo: String?
        let t = Date()
        Crear.empezar(c, con: a, desde: v) { nuevo = $0 }
        await esperar(espera)
        await foto("k-\(nombre)")
        guard guardar else { return await cerrarTodo() }
        NotificationCenter.default.post(name: .init("recorrido-guardar"), object: nil)
        _ = await hasta(150) { nuevo != nil }
        await esperar(1.5)
        guard let nuevo, let x = PHAsset.fetchAssets(withLocalIdentifiers: [nuevo], options: nil).firstObject else { return di("crear \(nombre): NO GUARDÓ") }
        let peso = PHAssetResource.assetResources(for: x).first?.value(forKey: "fileSize") as? Int ?? 0
        di("crear \(nombre): guardó en \(String(format: "%.1f", Date().timeIntervalSince(t) - espera - 1.5)) s, \(x.pixelWidth)×\(x.pixelHeight), \(String(format: "%.1f", x.duration)) s, \(Medida.peso(peso)), animada \(x.playbackStyle == .imageAnimated)")
        await sacar(x, "k-\(nombre)")
        await cerrarTodo()
        let r = PHAsset.fetchAssets(withLocalIdentifiers: [nuevo], options: nil)
        let vv = VisorVC(r, indice: 0, album: nil)
        vv.modalPresentationStyle = .fullScreen
        Ventana.arriba?.present(vv, animated: false)
        await esperar(4)
        await foto("k-\(nombre)-listo")
        await cerrarTodo()
    }

    /// Edita una foto como lo haría una persona y mira cómo queda.
    /// Los megas que está usando la app.
    static func memoria() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(i.phys_footprint / 1_048_576)
    }

    /// Una galería grande de mentira: 2400 fotos repartidas en tres años.
    private static func llenar() async {
        let t = Date()
        guard PHAsset.fetchAssets(with: .image, options: nil).count < 2000 else { return di("llenar: ya está llena") }
        let caras: [Data] = (0..<24).map { i in
            let s = CGSize(width: i % 3 == 0 ? 1600 : 1200, height: i % 3 == 0 ? 1200 : 1600), f = UIGraphicsImageRendererFormat()
            f.scale = 1
            return UIGraphicsImageRenderer(size: s, format: f).jpegData(withCompressionQuality: 0.7) { x in
                for k in 0..<60 {
                    UIColor(hue: CGFloat((i * 37 + k * 11) % 100) / 100, saturation: 0.6, brightness: 0.35 + CGFloat(k % 7) / 12, alpha: 1).setFill()
                    x.cgContext.fillEllipse(in: CGRect(x: CGFloat((k * 211 + i * 97) % 1500) - 150, y: CGFloat((k * 331 + i * 53) % 1500) - 150, width: 420, height: 420))
                }
            }
        }
        for b in 0..<24 {
            try? await PHPhotoLibrary.shared().performChanges {
                for k in 0..<100 {
                    let r = PHAssetCreationRequest.forAsset(), n = b * 100 + k
                    r.addResource(with: .photo, data: caras[n % 24], options: nil)
                    r.creationDate = Date(timeIntervalSinceNow: -86400 * 3 - Double(n) * 39000)
                }
            }
        }
        di("llenar: \(PHAsset.fetchAssets(with: .image, options: nil).count) fotos en \(Int(Date().timeIntervalSince(t))) s")
    }

    /// Baja la cuadrícula a toda velocidad y mide si algún cuadro se demoró.
    private static func fluidez() async {
        await ir(.fotos, 3)
        guard let c = Cuadricula.principal, let l = c.view.subviews.compactMap({ $0 as? UICollectionView }).first else { return di("fluidez: no hay cuadrícula") }
        for (nombre, v) in [("despacio", CGFloat(900)), ("rápido", 4200), ("volando", 14000)] {
            l.contentOffset.y = -l.adjustedContentInset.top
            await esperar(1.5)
            let m = Ritmo(l, v)
            await esperar(5)
            di("fluidez \(nombre): \(m.parar())")
        }
        l.contentOffset.y = -l.adjustedContentInset.top
        await esperar(1)
    }

    /// Mueve la lista cuadro a cuadro y anota cuánto trabajó el hilo principal en cada uno.
    private final class Ritmo {
        private var d: CADisplayLink!
        private weak var l: UIScrollView?
        private let v: CGFloat
        private var antes = 0.0, saltos: [Double] = [], trabajo: [Double] = []
        init(_ l: UIScrollView, _ v: CGFloat) {
            self.l = l
            self.v = v
            d = CADisplayLink(target: self, selector: #selector(paso))
            d.add(to: .main, forMode: .common)
        }
        @objc private func paso() {
            guard let l else { return }
            let a = d.timestamp
            if antes > 0 {
                saltos.append(a - antes)
                let t = CACurrentMediaTime()
                l.contentOffset.y += v * min(a - antes, 0.05)
                l.layoutIfNeeded()
                trabajo.append(CACurrentMediaTime() - t)
            }
            antes = a
        }
        func parar() -> String {
            d.invalidate()
            let t = trabajo.sorted(), s = saltos.sorted()
            guard t.count > 10 else { return "sin datos" }
            func p(_ x: [Double], _ f: Double) -> String { String(format: "%.1f", x[min(x.count - 1, Int(Double(x.count) * f))] * 1000) }
            return "\(saltos.count) cuadros en 5 s; trabajo por cuadro: medio \(p(t, 0.5)) ms, 95 % \(p(t, 0.95)) ms, peor \(p(t, 1)) ms; entre cuadros: medio \(p(s, 0.5)) ms, peor \(p(s, 1)) ms"
        }
    }

    /// Las capturas para mostrar cómo quedó.
    private static func vitrina() async {
        func numero(_ n: String) -> Int? { primeras(60).firstIndex { PHAssetResource.assetResources(for: $0).first?.originalFilename.contains(n) == true } }
        await ir(.fotos)
        await foto("x01-fotos")
        if let n = numero("p1015") {
            await editar("x02", n, [("luz", { $0.auto(); $0.perilla = .contraste }), ("filtros", { $0.modo = .filtros; $0.hacer { $0.filtro = 5 } }),
                                    ("girar", { t in t.modo = .girar; t.forma(4.0 / 5); t.hacer { $0.corte.inclinar(0.07, en: t.foto.tam) } }),
                                    ("texto", { $0.modo = .texto; var l = Letrero(); l.texto = "Mar de Paita"; l.estilo = .fondo; l.letra = 1; $0.poner(.texto(l), ancho: 0.62); $0.modo = .sticker; $0.poner(.emoji("🦑"), ancho: 0.26) })])
        }
        if let n = numero("p1011") {
            await editar("x03", n, [("marca", { $0.modo = .borrar; editor?.marcarParaProbar([CGPoint(x: 0.612, y: 0.545), CGPoint(x: 0.655, y: 0.57), CGPoint(x: 0.7, y: 0.6), CGPoint(x: 0.755, y: 0.612), CGPoint(x: 0.7, y: 0.565), CGPoint(x: 0.735, y: 0.645)], grosor: 0.055) }), ("borrado", { $0.alBorrar?() })])
        }
        if let v = primeras(300, videos: true).first(where: { $0.mediaType == .video && $0.duration > 20 }) {
            editor = nil
            Ventana.arriba?.present(EditorVC(v, previa: nil), animated: true)
            if await hasta(25, { editor != nil && editor?.paraProbar?.cargando == false }), let t = editor?.paraProbar {
                await esperar(3)
                t.hacer { $0.tiempo.desde = 8; $0.tiempo.hasta = 26; $0.tiempo.velocidad = 0.5 }
                await esperar(2)
                await foto("x04-video")
                if let c = Musica.uno.canciones.first, await t.video?.alistar(c) == true {
                    t.modo = .sonido
                    t.hacer { $0.tiempo.cancion = c.id; $0.tiempo.volumen = 0.4 }
                    await esperar(2)
                    await foto("x05-musica-video")
                }
            }
            await cerrarTodo()
        }
        let lindas = ["p1018", "p1041", "p1074", "p1022", "p1015"].compactMap { numero($0) }.map { primeras(60)[$0] }
        await crear(.collage, "x06", Array(lindas.prefix(4)), guardar: false)
        await crear(.pelicula, "x07", lindas, espera: 7, guardar: false)
        await ir(.musica, 2)
        await foto("x08-musica")
        if let c = Musica.uno.canciones.first {
            Musica.uno.tocar(c)
            await esperar(2)
            Central.uno.reproductor()
            await esperar(2.5)
            await foto("x09-sonando")
            await cerrarTodo()
            NotificationCenter.default.post(name: .init("recorrido-ecualizador"), object: true)
            await esperar(2)
            await foto("x10-ecualizador")
            NotificationCenter.default.post(name: .init("recorrido-ecualizador"), object: false)
            await esperar(1)
        }
        await ir(.bajar, 2)
        await foto("x11-bajar")
        await ir(.fotos)
    }

    private static func pelicula() async {
        let a = primeras(3, desde: 5) + primeras(200, videos: true).filter { $0.mediaType == .video && $0.duration < 15 }.prefix(2)
        if let c = Musica.uno.canciones.first(where: { $0.tipo == "opus" }) ?? Musica.uno.canciones.first {
            Task { @MainActor in
                _ = await hasta(20) { Pelicula.paraProbar != nil }
                Pelicula.paraProbar?.cancion = c
                di("película con \(c.titulo) (\(c.tipo))")
            }
        }
        await crear(.pelicula, "pelicula", a, espera: 8)
    }

    private static func editar(_ nombre: String, _ n: Int, _ pasos: [(String, @MainActor (Taller) -> Void)], guardar: Bool = false) async {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let r = PHAsset.fetchAssets(with: o)
        guard r.count > n else { return di("editor: faltan fotos") }
        let a = r.object(at: n)
        editor = nil
        let t0 = Date()
        let e = EditorVC(a, previa: nil)
        var copia: String?
        var listo = false
        e.alTerminar = { copia = $0; listo = true }
        Ventana.arriba?.present(e, animated: true)
        guard await hasta(20, { editor != nil && editor?.paraProbar?.cargando == false }), let t = editor?.paraProbar else { return di("editor \(nombre): NO ABRIÓ") }
        di("editor \(nombre): abrió en \(String(format: "%.2f", Date().timeIntervalSince(t0))) s, \(a.pixelWidth)×\(a.pixelHeight)")
        await esperar(1)
        for (p, hacer) in pasos {
            hacer(t)
            await esperar(1.4)
            if p.hasSuffix("borrado") { _ = await hasta(60) { !t.borrando }; await esperar(1) }
            await foto("e-\(nombre)-\(p)")
        }
        if guardar {
            let g = Date()
            t.alGuardar?(true)
            _ = await hasta(40) { listo }
            await esperar(1.5)
            let x = copia.flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject }
            if let x { await sacar(x, "e-\(nombre)") }
            di("editor \(nombre): \(listo ? "guardó" : "NO GUARDÓ") en \(String(format: "%.2f", Date().timeIntervalSince(g))) s, \(x.map { "\($0.pixelWidth)×\($0.pixelHeight), \(PHAssetResource.assetResources(for: $0).map(\.originalFilename))" } ?? "sin copia")")
        } else { await cerrarTodo() }
    }

    private static func musica() async {
        let c = Central.uno, m = Musica.uno
        await ir(.musica, 2)
        await foto("33-musica")
        guard let s = m.canciones.first else { return di("música: no hay canciones") }
        m.tocar(s)
        await esperar(3)
        di("música: suena \(m.sonando), va \(String(format: "%.1f", m.va)) de \(String(format: "%.1f", m.dura)), \(s.tipo)")
        m.ir(a: m.dura / 2)
        await esperar(2)
        di("música: a la mitad va \(String(format: "%.1f", m.va)) de \(String(format: "%.1f", m.dura))")
        await foto("34-musica-barrita")
        c.reproductor()
        await esperar(2)
        await foto("35-musica-sonando")
        await cerrarTodo()
        m.ecualizacion.elegir(Ecualizacion.listos[1])
        NotificationCenter.default.post(name: .init("recorrido-ecualizador"), object: true)
        await esperar(2)
        await foto("36-ecualizador")
        NotificationCenter.default.post(name: .init("recorrido-ecualizador"), object: false)
        await esperar(1)
        await ir(.fotos)
        await foto("37-fotos-con-musica")
        m.parar()
        for f in [FormatoMusica.alac, .mp3, .m4a, .flac, .wav] {
            let antes = Set(m.canciones.map(\.id))
            m.convertir(s, a: f)
            let listo = await hasta(90) { m.canciones.contains { !antes.contains($0.id) } }
            let x = m.canciones.first { !antes.contains($0.id) }
            di("convertir a \(f.nombre): \(listo ? "BIEN" : "FALLÓ") \(x.map { "\(String(format: "%.2f", $0.duracion)) s de \(String(format: "%.2f", s.duracion)), \(Medida.peso($0.peso)), portada \($0.portada != nil)" } ?? "")")
            if let x { m.borrar(x) }
        }
        await esperar(1)
    }

    private static func parte(_ p: String) async {
        let c = Central.uno
        switch p {
        case "galeria":
            await galeria()
        case "editor":
            await editar("mapache", 2, [
                ("0-abre", { _ in }),
                ("1-auto", { $0.auto() }),
                ("2-sombras", { $0.perilla = .sombras; $0.hacer { $0.luz = Luz(); $0.luz[.sombras] = 1 } }),
                ("3-luces", { $0.perilla = .luces; $0.hacer { $0.luz = Luz(); $0.luz[.luces] = -1 } }),
                ("4-contraste", { $0.perilla = .contraste; $0.hacer { $0.luz = Luz(); $0.luz[.contraste] = 0.7 } }),
                ("5-calidez", { $0.perilla = .calidez; $0.hacer { $0.luz = Luz(); $0.luz[.calidez] = 0.7; $0.luz[.vineta] = 0.6 } }),
                ("6-detalle", { $0.perilla = .detalle; $0.hacer { $0.luz = Luz(); $0.luz[.detalle] = 1; $0.luz[.nitidez] = 1 } }),
                ("7-grano", { $0.perilla = .grano; $0.hacer { $0.luz = Luz(); $0.luz[.grano] = 1; $0.luz[.suave] = 0.6 } }),
                ("8-filtro-cine", { $0.modo = .filtros; $0.hacer { $0.luz = Luz(); $0.filtro = 5 } }),
                ("9-filtro-noir", { $0.hacer { $0.filtro = 15 } }),
            ])
            await editar("bote", 3, [
                ("0-girar", { $0.modo = .girar }),
                ("1-inclinar", { t in t.hacer { $0.corte.inclinar(0.21, en: t.foto.tam) } }),
                ("2-cuarto", { $0.cuarto() }),
                ("3-forma", { $0.forma(9.0 / 16) }),
                ("4-voltear", { $0.voltear() }),
                ("5-luz", { $0.modo = .luz }),
                ("6-texto", { $0.modo = .texto; var l = Letrero(); l.texto = "Mar de Paita"; l.estilo = .fondo; l.letra = 1; $0.poner(.texto(l), ancho: 0.7) }),
                ("7-sticker", { $0.modo = .sticker; $0.poner(.emoji("🦑"), ancho: 0.4) }),
                ("8-dibujar", { $0.modo = .dibujar }),
            ], guardar: true)
        case "crear":
            await crear(.collage, "collage3", primeras(3, desde: 5))
            await crear(.collage, "collage6", primeras(6, desde: 1))
            await crear(.gif, "gif", primeras(6, desde: 6))
            if let v = primeras(200, videos: true).first(where: { $0.mediaType == .video }) { await crear(.gif, "gif-video", [v]) }
            await pelicula()
        case "pelicula":
            await pelicula()
        case "memoria":
            // Lo más pesado que alguien puede pedir: 40 fotos grandes en una película, y un GIF grande y largo.
            let todas = PHAsset.fetchAssets(with: .image, options: nil)
            var g: [PHAsset] = []
            todas.enumerateObjects { a, _, p in if a.pixelWidth * a.pixelHeight > 1_500_000 { g.append(a) }; if g.count == 40 { p.pointee = true } }
            di("memoria al empezar: \(Self.memoria()) MB, \(g.count) fotos")
            Task { @MainActor in
                _ = await hasta(20) { Pelicula.paraProbar != nil }
                Pelicula.paraProbar?.segundos = 1
            }
            var tope = 0
            let mira = Task { @MainActor in while !Task.isCancelled { tope = max(tope, Self.memoria()); await esperar(0.1) } }
            await crear(.pelicula, "muchas", g, espera: 14)
            di("memoria con 40 fotos en película: llegó a \(tope) MB")
            tope = 0
            if let v = primeras(400, videos: true).first(where: { $0.mediaType == .video && $0.duration > 20 }) {
                Task { @MainActor in
                    _ = await hasta(20) { Gif.paraProbar != nil }
                    Gif.paraProbar?.dura = 10
                    Gif.paraProbar?.ritmo = 25
                    Gif.paraProbar?.lado = 1080
                }
                await crear(.gif, "enorme", [v], espera: 20)
                di("memoria con un GIF grande de 10 s: llegó a \(tope) MB")
            }
            mira.cancel()
        case "abrir":
            // Cuánto tarda en abrir el lápiz: la primera vez y las demás.
            for (i, n) in [2, 3, 4].enumerated() {
                let t = Date()
                editor = nil
                let e = EditorVC(primeras(n + 1)[n], previa: nil)
                Ventana.arriba?.present(e, animated: true)
                let bien = await hasta(30) { editor != nil && editor?.paraProbar?.cargando == false }
                di("abrir editor \(i): \(bien) en \(Int(Date().timeIntervalSince(t) * 1000)) ms")
                await esperar(1)
                await cerrarTodo()
            }
        case "video":
            let v = primeras(200, videos: true).filter { $0.mediaType == .video }
            for (i, a) in v.enumerated() {
                di("video \(i): \(a.pixelWidth)×\(a.pixelHeight) \(String(format: "%.1f", a.duration)) s")
                editor = nil
                let e = EditorVC(a, previa: nil)
                var copia: String?, listo = false
                e.alTerminar = { copia = $0; listo = true }
                Ventana.arriba?.present(e, animated: true)
                guard await hasta(25, { editor != nil && editor?.paraProbar?.cargando == false }), let t = editor?.paraProbar else { di("video \(i): NO ABRIÓ"); continue }
                await esperar(3)
                await foto("v\(i)-0-abre")
                t.hacer { $0.tiempo.desde = $0.tiempo.total * 0.25; $0.tiempo.hasta = min($0.tiempo.total, $0.tiempo.desde + 3); $0.tiempo.velocidad = i == 0 ? 2 : i == 1 ? 0.5 : 1 }
                await esperar(1.5)
                await foto("v\(i)-1-corte")
                if i < 2 {
                    t.modo = .filtros
                    t.hacer { $0.filtro = 5; $0.luz[.contraste] = 0.3 }
                    await esperar(1.5)
                    await foto("v\(i)-2-filtro")
                    if i == 1 { t.modo = .girar; t.forma(1); t.hacer { $0.corte.inclinar(0.1, en: t.foto.tam) }; await esperar(1.2); await foto("v\(i)-3-girar") }
                    t.modo = .texto
                    var l = Letrero(); l.texto = "En video"; l.estilo = .borde
                    t.poner(.texto(l), ancho: 0.6)
                    t.modo = .sonido
                    if let c = Musica.uno.canciones.first(where: { $0.tipo == "opus" }) ?? Musica.uno.canciones.first {
                        let bien = await t.video?.alistar(c) ?? false
                        di("video \(i): canción \(c.tipo) lista \(bien)")
                        t.hacer { $0.tiempo.cancion = c.id; $0.tiempo.volumen = 0.5 }
                        await esperar(1.5)
                    }
                    await foto("v\(i)-4-sonido")
                }
                if i == 3, let c = Musica.uno.canciones.first(where: { $0.tipo == "opus" }) ?? Musica.uno.canciones.first {
                    // Solo música: la imagen tiene que salir idéntica.
                    _ = await t.video?.alistar(c)
                    t.hacer { $0.tiempo.cancion = c.id; $0.tiempo.volumen = 0.3 }
                }
                let g = Date()
                t.alGuardar?(true)
                _ = await hasta(120) { listo }
                await esperar(1)
                let x = copia.flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject }
                if let x { await sacar(x, "v\(i)") }
                di("video \(i): \(listo ? "guardó" : "NO GUARDÓ") en \(String(format: "%.1f", Date().timeIntervalSince(g) - 1)) s, \(x.map { "\($0.pixelWidth)×\($0.pixelHeight) \(String(format: "%.2f", $0.duration)) s" } ?? "")")
                await cerrarTodo()
            }
        case "alfa":
            // ¿Con qué se guarda una foto sin canal transparente, y sin perder el brillo HDR?
            let r = CGRect(x: 0, y: 0, width: 640, height: 480), ctx = Cocina.unica.contexto
            let base = CIImage(color: CIColor(red: 0.8, green: 0.3, blue: 0.2)).cropped(to: r), vivo = CIImage(color: CIColor(red: 3, green: 1.2, blue: 0.8, colorSpace: Cocina.espacio)!).cropped(to: r)
            for (n, i, f) in [("RGBA8", base, CIFormat.RGBA8), ("RGBA8 opaca", base.settingAlphaOne(in: r), .RGBA8), ("RGBX8", base, CIFormat.RGBX8), ("RGBX8 opaca", base.settingAlphaOne(in: r), .RGBX8)] {
                for hdr in [false, true] {
                    var o: [CIImageRepresentationOption: Any] = [:]
                    if hdr { o[.hdrImage] = n.hasSuffix("opaca") ? vivo.settingAlphaOne(in: r) : vivo }
                    guard let d = ctx.heifRepresentation(of: i, format: f, colorSpace: Cocina.p3, options: o), let s = CGImageSourceCreateWithData(d as CFData, nil) else { di("alfa \(n) hdr \(hdr): nada"); continue }
                    let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] ?? [:]
                    let g = CGImageSourceCopyAuxiliaryDataInfoAtIndex(s, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil || CGImageSourceCopyAuxiliaryDataInfoAtIndex(s, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
                    di("alfa \(n) hdr \(hdr): \(d.count) bytes, tiene alfa \(p[kCGImagePropertyHasAlpha] ?? "-"), mapa de brillo \(g), CGImage \(CGImageSourceCreateImageAtIndex(s, 0, nil)?.alphaInfo.rawValue ?? 99)")
                }
            }
        case "vitrina":
            await vitrina()
        case "reemplazar":
            var ya = Set<String>()
            for a in primeras(80) {
                let n = (PHAssetResource.assetResources(for: a).first?.originalFilename ?? "?") as NSString
                // Solo fotos que nunca se hayan editado.
                guard a.mediaType == .image, !PHAssetResource.assetResources(for: a).contains(where: { $0.type == .adjustmentData }), ya.insert(n.pathExtension.lowercased()).inserted else { continue }
                editor = nil
                let e = EditorVC(a, previa: nil)
                var listo = false
                e.alTerminar = { _ in listo = true }
                Ventana.arriba?.present(e, animated: true)
                guard await hasta(25, { editor != nil && editor?.paraProbar?.cargando == false }), let t = editor?.paraProbar else { di("reemplazar \(n): NO ABRIÓ"); continue }
                di("reemplazar \(n): puede \(t.puedeReemplazar), editable \(a.canPerform(.content))")
                t.hacer { $0.luz[.brillo] = 0.3 }
                t.alGuardar?(false)
                await esperar(4)
                await foto("r-\(n.pathExtension)")
                if n.pathExtension.lowercased() != "gif" { await sacar(a, "r-\(n.pathExtension)") }
                di("reemplazar \(n): \(await hasta(10) { listo } ? "BIEN" : "no"), guardando \(t.guardando), dijo que no \(Biblioteca.unica.dijoQueNo)")
                await cerrarTodo()
            }
        case "hdr":
            // Un video HDR con filtro, texto y recorte: tiene que seguir siendo HDR.
            guard let a = primeras(300, videos: true).first(where: { $0.mediaType == .video && $0.pixelWidth == 540 && $0.pixelHeight == 960 && $0.duration > 3.5 && $0.duration < 5 }) else { return di("hdr: no está el video") }
            for n in [0, 5] {
                editor = nil
                let e = EditorVC(a, previa: nil)
                var copia: String?, listo = false
                e.alTerminar = { copia = $0; listo = true }
                Ventana.arriba?.present(e, animated: true)
                guard await hasta(25, { editor != nil && editor?.paraProbar?.cargando == false }), let t = editor?.paraProbar else { di("hdr: NO ABRIÓ"); continue }
                await esperar(2)
                di("hdr: brilla \(t.video?.brilla ?? false)")
                t.modo = .texto
                var l = Letrero(); l.texto = "HDR"; l.estilo = .borde
                t.poner(.texto(l), ancho: 0.5)
                t.hacer { $0.filtro = n; $0.tiempo.velocidad = 1.5 }
                await esperar(1.5)
                await foto("h\(n)")
                t.alGuardar?(true)
                _ = await hasta(60) { listo }
                await esperar(1)
                if let x = copia.flatMap({ PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject }) { await sacar(x, "h\(n)"); di("hdr \(n): guardó \(x.pixelWidth)×\(x.pixelHeight) \(x.duration) s") } else { di("hdr \(n): NO GUARDÓ") }
                await cerrarTodo()
            }
        case "borrador":
            // La foto de la canoa: se borra a la chica.
            let todas = primeras(60)
            for a in todas.prefix(30) { di("foto \(todas.firstIndex(of: a) ?? -1): \(PHAssetResource.assetResources(for: a).first?.originalFilename ?? "?")") }
            if let n = todas.firstIndex(where: { PHAssetResource.assetResources(for: $0).first?.originalFilename.lowercased().contains("p1011") == true }) {
                await editar("borrar", n, [
                    ("0-abre", { $0.modo = .borrar }),
                    ("1-marca", { _ in editor?.marcarParaProbar([CGPoint(x: 0.612, y: 0.545), CGPoint(x: 0.655, y: 0.57), CGPoint(x: 0.7, y: 0.6), CGPoint(x: 0.75, y: 0.61), CGPoint(x: 0.7, y: 0.57), CGPoint(x: 0.735, y: 0.64)], grosor: 0.05) }),
                    ("2-borrado", { $0.alBorrar?() }),
                ], guardar: true)
            }
        case let f where f.hasPrefix("falla-"):
            // Qué pasa cuando el procesador gráfico no puede: ¿avisa o cierra la app?
            let x = try! Rompe.apply(withExtent: CGRect(x: 0, y: 0, width: 64, height: 64), inputs: [CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))], arguments: nil)
            let ctx = Cocina.unica.contexto, r = x.extent
            di("\(f): empieza")
            switch f {
            case "falla-cg": di("\(f): createCGImage dio \(ctx.createCGImage(x, from: r) == nil ? "nada" : "algo")")
            case "falla-cg2": di("\(f): createCGImage 2 dio \(ctx.createCGImage(x, from: r, format: .RGBA8, colorSpace: Cocina.p3) == nil ? "nada" : "algo")")
            case "falla-heif": di("\(f): heif dio \(ctx.heifRepresentation(of: x, format: .RGBA8, colorSpace: Cocina.p3, options: [:])?.count ?? -1)")
            case "falla-heif2":
                do { try ctx.writeHEIFRepresentation(of: x, to: Compartir.nuevo("x.heic"), format: .RGBA8, colorSpace: Cocina.p3, options: [:]); di("\(f): bien?") } catch { di("\(f): avisó \(error)") }
            case "falla-bitmap":
                var d = [Float](repeating: 0, count: 64 * 64 * 4)
                ctx.render(x, toBitmap: &d, rowBytes: 64 * 16, bounds: r, format: .RGBAf, colorSpace: Cocina.p3)
                di("\(f): bitmap siguió")
            default:
                var b: CVPixelBuffer?
                CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &b)
                do { try ctx.startTask(toRender: x, from: r, to: CIRenderDestination(pixelBuffer: b!), at: .zero).waitUntilCompleted(); di("\(f): bien?") } catch { di("\(f): avisó \(error)") }
            }
            await esperar(1)
        case "vistazo":
            let a = primeras(4)
            for (n, sinc, modo, res) in [("sinc rápida", true, PHImageRequestOptionsDeliveryMode.fastFormat, PHImageRequestOptionsResizeMode.fast), ("sinc alta", true, .highQualityFormat, .fast), ("sinc oport", true, .opportunistic, .fast), ("sinc rápida exacta", true, .fastFormat, .exact), ("asinc rápida", false, .fastFormat, .fast)] {
                let o = PHImageRequestOptions()
                o.isSynchronous = sinc
                o.deliveryMode = modo
                o.resizeMode = res
                await withCheckedContinuation { c in
                    DispatchQueue.global(qos: .utility).async {
                        for x in a {
                            PHImageManager.default().requestImage(for: x, targetSize: CGSize(width: 208, height: 208), contentMode: .aspectFill, options: o) { im, i in
                                di("vistazo \(n): \(im.map { "\($0.size)" } ?? "NADA") \(i?.map { "\($0.key)=\($0.value)" }.joined(separator: " ").prefix(300) ?? "")")
                            }
                        }
                        c.resume()
                    }
                }
                await esperar(1.5)
            }
            Arranque.guardarVistazo()
            await esperar(8)
        case "pestanas":
            // Cuánto se queda ocupada la pantalla al tocar cada cosa: la primera vez y la segunda.
            func cuanto(_ n: String, _ hacer: () -> Void) async {
                let t = CACurrentMediaTime()
                hacer()
                Ventana.clave?.layoutIfNeeded()
                CATransaction.flush()
                di("tarda \(n): \(Int((CACurrentMediaTime() - t) * 1000)) ms")
                await esperar(1.4)
            }
            await cuanto("Musica.uno") { _ = Musica.uno }
            await cuanto("Central.uno") { _ = Central.uno }
            await cuanto("Gestor.uno") { _ = Gestor.uno }
            await cuanto("Navegador.uno") { _ = Navegador.uno }
            await esperar(4)
            for v in 1...2 {
                for x in [Pestanas.Cual.albumes, .musica, .menu, .bajar, .fotos] { await cuanto("\(x.rawValue) \(v)") { Pestanas.actual?.ir(x) } }
                let r = PHAsset.fetchAssets(with: .image, options: nil)
                await cuanto("abrir foto \(v)") {
                    let vv = VisorVC(r, indice: r.count - 1, album: nil)
                    vv.modalPresentationStyle = .fullScreen
                    Ventana.arriba?.present(vv, animated: false)
                }
                await cerrarTodo()
            }
        case "llenar":
            await llenar()
        case "fluidez":
            await fluidez()
        case "sonidos":
            await sonidos()
        case "oscuro", "dia":
            Ajustes.tema = p == "dia" ? .claro : .oscuro
            Ventana.clave?.overrideUserInterfaceStyle = Ajustes.tema.estilo
            await esperar(1)
        case "motor":
            await motorSolo()
        case "inicio":
            await ir(.bajar, 2)
            await foto("00-inicio")
            c.ajustes()
            await esperar(5)
            await foto("01-ajustes")
            do {
                let v = try await Motor.uno.pedir("versiones", [:], como: Versiones.self)
                di("motor: Python \(v.python), yt-dlp \(v.yt_dlp), gallery-dl \(v.gallery_dl)")
                let a = try await Motor.uno.pedir("actualizar", ["carpeta": Motor.piezas.path], como: Cambios.self)
                di("poner al día: \(a.cambios.map { "\($0.pieza) \($0.antes) → \($0.ahora)" })")
            } catch { di("motor: FALLÓ \(error) \((error as? Fallo)?.detalle ?? "")") }
            await cerrarTodo()
        case "tiktok":
            await enlace("https://www.tiktok.com/@patroxofficial/video/6742501081818877190", "10-tiktok-video")
            await enlace("https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639", "11-tiktok-vivas")
            await enlace("https://www.tiktok.com/@patroxofficial/video/6742501081818877190", "12-tiktok-musica", opcion: "musica")
        case "facebook":
            await enlace("https://www.facebook.com/cnn/videos/10155529876156509/", "20-facebook-720", opcion: "c1")
            await enlace("https://www.facebook.com/joho.press.jp/posts/pfbid02mfFRpVkErLQxQ8cpD2f1hwXEVsFzK8kfNBKdK2Jndnx6AkmMQZuXhovwDgwvoDNil", "21-facebook-fotos")
        case "largo":
            await enlace("https://www.facebook.com/cnn/videos/10155529876156509/", "60-facebook-1080", espera: 900)
        case "instagram":
            await enlace("https://www.instagram.com/p/BtOvDOfhvRr/", "22-instagram-carrusel")
            await enlace("https://www.instagram.com/p/DYhqaremniv/", "23-instagram-foto")
        case "otras":
            await enlace("https://twitter.com/captainamerica/status/719944021058060289", "24-x-video")
            await enlace("https://twitter.com/i/web/status/1486373748911575046", "25-x-fotos")
            await enlace("https://www.pinterest.com/pin/664281013778109217/", "26-pinterest-video")
            await enlace("https://soundcloud.com/ethmusic/lostin-powers-she-so-heavy", "28-soundcloud")
        case "youtube":
            await enlace("https://www.youtube.com/shorts/BGQWPY4IigY", "27-youtube", espera: 240)
        case "cancion":
            UserDefaults.standard.set("musica", forKey: "recorridoOpcion")
            await enlace("https://music.youtube.com/watch?v=lYBUbBu4W08", "28-cancion-original", opcion: "musica", espera: 240)
            await enlace("https://music.youtube.com/watch?v=lYBUbBu4W08", "28-cancion-mp3", opcion: "musica", formato: "mp3", espera: 240)
            UserDefaults.standard.removeObject(forKey: "recorridoOpcion")
        case "sesion":
            await enlace("https://www.instagram.com/stories/instagram/", "29-pide-sesion", bajar: false)
        case "pantallas":
            await ir(.bajar, 1.5)
            await foto("30-inicio-lleno")
            UserDefaults.standard.set(true, forKey: "fondoLiso")
            await esperar(1)
            await foto("30-inicio-negro")
            UserDefaults.standard.set(false, forKey: "fondoLiso")
            c.ruta = [.descargas]
            await esperar(2)
            await foto("31-descargas")
            for h in Gestor.uno.hechas where h.tipo == "video" || h.tipo == "fotos" {
                c.abrir(h)
                await esperar(4)
                await foto("32-visor-\(h.tipo)-\(h.sitio)")
                await cerrarTodo()
                if h.tipo == "video" { break }
            }
            c.ruta = []
            await musica()
        case "musica":
            await musica()
        case "buscar":
            await ir(.bajar)
            NotificationCenter.default.post(name: .init("recorrido-buscar"), object: "shakira")
            await esperar(14)
            await foto("40-buscar")
            NotificationCenter.default.post(name: .init("recorrido-buscar"), object: "")
        case "navegador":
            c.navegar()
            await esperar(2)
            await foto("41-navegador-portada")
            c.irA = URL(string: "https://www.pinterest.com/pin/664281013778109217/")
            await esperar(14)
            await foto("42-navegador")
            di("navegador: \(Navegador.uno.direccion?.absoluteString ?? "-") → \(await Navegador.uno.enlaceDeAhora() ?? "nada"), error \(Navegador.uno.error ?? "ninguno")")
            await cerrarTodo()
        case "copiar":
            await ir(.bajar)
            leido = nil
            UIPasteboard.general.string = "Mira este video https://www.tiktok.com/@patroxofficial/video/6742501081818877190 jaja"
            c.mirarPortapapeles()
            di("copiar enlace conocido: se abrió solo \(await hasta(8) { c.mirando != nil })")
            await cerrar()
            c.mirarPortapapeles()
            await esperar(2)
            di("el mismo no se abre dos veces: \(c.mirando == nil)")
            UIPasteboard.general.string = "https://ejemplo.pe/noticia/123"
            c.mirarPortapapeles()
            di("copiar enlace desconocido: se ofrece \(await hasta(8) { c.copiado != nil }), sin abrirse \(c.mirando == nil)")
            await foto("43-copiado-ofrecido")
            c.copiado = nil
        case "claro":
            Ventana.clave?.overrideUserInterfaceStyle = .light
            await ir(.bajar, 1.5)
            await foto("50-claro-inicio")
            await enlace("https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639", "51-claro-fotos", bajar: false)
            Ventana.clave?.overrideUserInterfaceStyle = .unspecified
        default: di("parte desconocida \(p)")
        }
    }
}

private final class Rompe: CIImageProcessorKernel {
    override class func process(with inputs: [any CIImageProcessorInput]?, arguments: [String: Any]?, output: any CIImageProcessorOutput) throws {
        throw NSError(domain: "prueba", code: 7)
    }
}
#endif
