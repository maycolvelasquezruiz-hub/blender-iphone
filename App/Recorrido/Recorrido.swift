#if DEBUG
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

    static func empezar() {
        guard andando else { return }
        Task {
            let partes = ProcessInfo.processInfo.arguments.drop { $0 != "-recorrido" }.dropFirst()
            await esperar(4)
            for p in partes { await parte(p) }
            di("FIN")
        }
    }

    nonisolated static func di(_ t: String) { FileHandle.standardError.write(Data("PRUEBA \(t)\n".utf8)) }
    static func esperar(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    /// Pide una foto de la pantalla a quien mira desde afuera y espera a que la tome.
    static func foto(_ n: String) async {
        let ok = FileManager.default.temporaryDirectory.appending(path: "foto-\(n).ok")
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

    static func enlace(_ e: String, _ n: String, opcion: String? = nil, bajar: Bool = true, espera: Double = 120) async {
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
            if bajar { await bajarlo(h, n, opcion, espera) }
        }
        await cerrar()
    }

    private static func bajarlo(_ h: Hallazgo, _ n: String, _ opcion: String?, _ espera: Double) async {
        let op = opcion ?? (h.opciones.isEmpty ? (h.tipo == "audio" ? "musica" : "fotos") : (h.elegida ?? h.opciones[0].id))
        Gestor.uno.recien = nil
        let b = Date()
        let t = Gestor.uno.bajar(h, opcion: op, nombre: op, elementos: h.tipo == "fotos" && op != "musica" ? h.elementos.map(\.i) : nil)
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
            if let c = Musica.uno.canciones.first(where: { $0.id == r.cancion }) { di("   en Música: \(c.titulo) - \(c.autor), \(Medida.tiempo(c.duracion)), portada \(c.portada != nil), \(c.archivo)") }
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

    private static func parte(_ p: String) async {
        let c = Central.uno
        switch p {
        case "motor":
            await motorSolo()
        case "inicio":
            await foto("00-inicio")
            c.ajustes = true
            await esperar(5)
            await foto("01-ajustes")
            do {
                let v = try await Motor.uno.pedir("versiones", [:], como: Versiones.self)
                di("motor: Python \(v.python), yt-dlp \(v.yt_dlp), gallery-dl \(v.gallery_dl)")
                let a = try await Motor.uno.pedir("actualizar", ["carpeta": Motor.piezas.path], como: Cambios.self)
                di("poner al día: \(a.cambios.map { "\($0.pieza) \($0.antes) → \($0.ahora)" })")
            } catch { di("motor: FALLÓ \(error) \((error as? Fallo)?.detalle ?? "")") }
            c.ajustes = false
            await esperar(1)
        case "tiktok":
            await enlace("https://www.tiktok.com/@ichuyfamilia/video/7722942246592744705", "10-tiktok-video")
            await enlace("https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639", "11-tiktok-vivas")
            await enlace("https://www.tiktok.com/@ichuyfamilia/video/7722942246592744705", "12-tiktok-musica", opcion: "musica")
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
        case "sesion":
            await enlace("https://www.instagram.com/stories/instagram/", "29-pide-sesion", bajar: false)
        case "pantallas":
            c.pestana = .inicio
            await esperar(1.5)
            await foto("30-inicio-lleno")
            UserDefaults.standard.set(true, forKey: "fondoLiso")
            await esperar(1)
            await foto("30-inicio-negro")
            UserDefaults.standard.set(false, forKey: "fondoLiso")
            c.pestana = .descargas
            await esperar(2)
            await foto("31-descargas")
            for h in Gestor.uno.hechas where h.tipo != "audio" {
                guard ["fotos", "video"].contains(h.tipo) else { continue }
                c.viendo = h
                await esperar(4)
                await foto("32-visor-\(h.tipo)-\(h.sitio)")
                c.viendo = nil
                await esperar(1.2)
                if h.tipo == "video" { break }
            }
            c.pestana = .musica
            await esperar(1.5)
            await foto("33-musica")
            if let s = Musica.uno.canciones.first {
                Musica.uno.tocar(s)
                await esperar(3)
                di("música: suena \(Musica.uno.sonando), va \(String(format: "%.1f", Musica.uno.va)) de \(String(format: "%.1f", Musica.uno.dura))")
                await foto("34-musica-barrita")
                Musica.uno.abierta = true
                await esperar(2)
                await foto("35-musica-sonando")
                Musica.uno.abierta = false
                Musica.uno.parar()
                await esperar(1)
            }
        case "buscar":
            c.pestana = .inicio
            NotificationCenter.default.post(name: .init("recorrido-buscar"), object: "shakira")
            await esperar(14)
            await foto("40-buscar")
            NotificationCenter.default.post(name: .init("recorrido-buscar"), object: "")
        case "navegador":
            c.pestana = .navegador
            await esperar(1.5)
            await foto("41-navegador-portada")
            c.irA = URL(string: "https://www.pinterest.com/pin/664281013778109217/")
            await esperar(14)
            await foto("42-navegador")
            di("navegador: \(Navegador.uno.direccion?.absoluteString ?? "-") → \(await Navegador.uno.enlaceDeAhora() ?? "nada"), error \(Navegador.uno.error ?? "ninguno")")
        case "copiar":
            c.pestana = .inicio
            leido = nil
            UIPasteboard.general.string = "Mira este video https://www.tiktok.com/@ichuyfamilia/video/7722942246592744705 jaja"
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
            for e in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { e.windows.forEach { $0.overrideUserInterfaceStyle = .light } }
            c.pestana = .inicio
            await esperar(1.5)
            await foto("50-claro-inicio")
            await enlace("https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639", "51-claro-fotos", bajar: false)
            for e in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { e.windows.forEach { $0.overrideUserInterfaceStyle = .unspecified } }
        default: di("parte desconocida \(p)")
        }
    }
}
#endif
