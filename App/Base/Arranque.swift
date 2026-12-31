import Photos
import UIKit

/// Para que la galería salga al instante:
/// 1. la lista de fotos se lee por adelantado, mientras el iPhone todavía arma la pantalla;
/// 2. en el primer cuadro ya se ve cómo quedó la galería la última vez, hasta que llegan las fotos de verdad;
/// 3. todo lo demás (el Bajador, la música, la cámara lenta) espera a que se use.
enum Arranque {
    private static let lector = DispatchQueue(label: "galeria.leer", qos: .userInteractive)
    private static let grupo = DispatchGroup()
    private static let grupoVistazo = DispatchGroup()
    private static var primeras: Contenido?
    private static var foto: UIImage?
    private static var usado = false
    private static var ordenado = false

    /// Cuándo se abrió la app.
    static let inicio = Date()

    static func empezar() {
        _ = inicio
        marcar("empieza")
        grupoVistazo.enter()
        DispatchQueue.global(qos: .userInteractive).async {
            if let u = archivo(oscuro: nil), let im = UIImage(contentsOfFile: u.path) { foto = im.preparingForDisplay() ?? im }
            grupoVistazo.leave()
        }
        grupo.enter()
        lector.async {
            if [.authorized, .limited].contains(Biblioteca.permiso) {
                primeras = Contenido.separar(Fuente.todo.buscar(), tope: 200)
                marcar("fotos leídas")
            }
            grupo.leave()
        }
    }

    /// Las fotos ya leídas, una sola vez. Llega en el hilo principal.
    static func tomar(_ listo: @escaping (Contenido?) -> Void) {
        guard !usado else { return listo(nil) }
        usado = true
        // Si ya casi está, vale la pena esperar: así salen en el primer cuadro.
        if grupo.wait(timeout: .now() + 0.025) == .success {
            let c = primeras
            primeras = nil
            return listo(c)
        }
        grupo.notify(queue: .main) {
            let c = primeras
            primeras = nil
            listo(c)
        }
    }

    // MARK: La foto de la última vez

    private static var carpeta: URL { URL.applicationSupportDirectory.appending(path: "Inicio", directoryHint: .isDirectory) }

    private static func nombre(oscuro: Bool) -> String { "vistazo-\(oscuro ? "noche" : "dia")-\(Ajustes.tamano).jpg" }

    private static func archivo(oscuro: Bool?) -> URL? {
        if let oscuro { return carpeta.appending(path: nombre(oscuro: oscuro)) }
        // Al abrir todavía no se sabe si es de día o de noche: se toma la última que se guardó.
        guard let n = UserDefaults.standard.string(forKey: "vistazo") else { return nil }
        return carpeta.appending(path: n)
    }

    /// La foto de la cuadrícula, si sirve para este tamaño y estos colores.
    static func vistazo(oscuro: Bool, ancho: CGFloat) -> UIImage? {
        _ = grupoVistazo.wait(timeout: .now() + 0.03)
        defer { foto = nil }
        guard UserDefaults.standard.string(forKey: "vistazo") == nombre(oscuro: oscuro), let f = foto, abs(f.size.width / 2 - ancho) < 2 else { return nil }
        return f
    }

    static func guardarVistazo() {
        guard let c = Cuadricula.principal, let pedazos = c.paraVistazo() else { return marcar("sin vistazo") }
        let oscuro = c.traitCollection.userInterfaceStyle == .dark
        let ancho = c.view.bounds.width, alto = c.view.bounds.height
        let fondo = Tono.fondo.resolvedColor(with: c.traitCollection)
        let n = nombre(oscuro: oscuro)
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "vistazo")
        DispatchQueue.global(qos: .utility).async {
            defer { DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(tarea) } }
            guard !pedazos.isEmpty else { return UserDefaults.standard.removeObject(forKey: "vistazo") }
            // Primero la miniatura buena; si esa foto está solo en iCloud, la chica que haya.
            let modos: [PHImageRequestOptions] = [PHImageRequestOptionsDeliveryMode.opportunistic, .fastFormat].map { m in
                let o = PHImageRequestOptions()
                o.isSynchronous = true
                o.deliveryMode = m
                o.resizeMode = .fast
                return o
            }
            var puestas = 0
            let f = UIGraphicsImageRendererFormat()
            f.scale = 2
            f.opaque = true
            f.preferredRange = .standard
            let d = UIGraphicsImageRenderer(size: CGSize(width: ancho, height: alto), format: f).jpegData(withCompressionQuality: 0.82) { x in
                fondo.setFill()
                x.fill(CGRect(x: 0, y: 0, width: ancho, height: alto))
                for (a, m) in pedazos {
                    autoreleasepool {
                        var cara: UIImage?
                        for o in modos where cara == nil {
                            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: m.width * 2, height: m.height * 2), contentMode: .aspectFill, options: o) { im, _ in cara = im }
                        }
                        guard let cara, cara.size.width > 0, cara.size.height > 0 else { return }
                        puestas += 1
                        x.cgContext.saveGState()
                        UIBezierPath(roundedRect: m, cornerRadius: 6).addClip()
                        let k = max(m.width / cara.size.width, m.height / cara.size.height)
                        let t = CGSize(width: cara.size.width * k, height: cara.size.height * k)
                        cara.draw(in: CGRect(x: m.midX - t.width / 2, y: m.midY - t.height / 2, width: t.width, height: t.height))
                        x.cgContext.restoreGState()
                    }
                }
            }
            // Con huecos se vería peor que sin nada.
            guard puestas * 10 >= pedazos.count * 9 else {
                marcar("vistazo con huecos: \(puestas) de \(pedazos.count)")
                return UserDefaults.standard.removeObject(forKey: "vistazo")
            }
            try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
            // Con el iPhone bloqueado, nadie la puede leer.
            guard (try? d.write(to: carpeta.appending(path: n), options: [.atomic, .completeFileProtection])) != nil else { return }
            for v in (try? FileManager.default.contentsOfDirectory(atPath: carpeta.path)) ?? [] where v != n {
                try? FileManager.default.removeItem(at: carpeta.appending(path: v))
            }
            UserDefaults.standard.set(n, forKey: "vistazo")
            marcar("vistazo guardado: \(puestas) de \(pedazos.count), \(d.count / 1024) KB")
        }
    }

    // MARK: Lo que puede esperar

    /// La app está en pantalla. Lo que no hace falta para ver las fotos se hace después, sin estorbar.
    static func activa() {
        if !ordenado {
            ordenado = true
            DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + 3) { Compartir.limpiar() }
            calentar(0, en: 1.5)
        }
        // Solo se fija si copiaste un enlace; no lo lee ni abre nada hasta que entres a Bajar.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.8) { Copiado.fijarse() }
    }

    /// Con la galería a la vista y el dedo quieto se van dejando listas las otras pantallas, de a una: así abren al toque.
    private static func calentar(_ paso: Int, en espera: Double) {
        guard paso < 3 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + espera) {
            guard let p = Pestanas.actual, p.tranquila else { return calentar(paso, en: 1.5) }
            switch paso {
            case 0: VisorVC.calentar()
            case 1: p.calentar(.musica)
            default: p.calentar(.bajar)
            }
            marcar("lista por adelantado \(["el visor", "Música", "Bajar"][paso])")
            calentar(paso + 1, en: 0.5)
        }
    }

    // MARK: Medir

    #if DEBUG
    private static let nacio: Double = {
        var p = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride
        var que = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&que, 4, &p, &n, nil, 0)
        let t = p.kp_proc.p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1e6
    }()
    #endif

    /// Cuánto pasó desde que se tocó el ícono (solo en la app de prueba).
    static func marcar(_ que: @autoclosure () -> String) {
        #if DEBUG
        let t = Date().timeIntervalSince1970 - nacio
        FileHandle.standardError.write(Data(String(format: "PRUEBA apertura %4.0f ms: %@\n", t * 1000, que()).utf8))
        #endif
    }
}
