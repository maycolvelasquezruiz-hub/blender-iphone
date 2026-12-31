import SwiftUI

/// Lo que sale al abrir un enlace: la foto o el video, y las opciones para bajarlo.
struct VistaPrevia: View {
    let mirando: Mirando
    @Environment(Central.self) private var central
    @Environment(Gestor.self) private var gestor
    @Environment(\.dismiss) private var cerrar
    @State private var h: Hallazgo?
    @State private var fallo: Fallo?
    @State private var opcion = ""
    @State private var elegidas: Set<Int> = []
    @State private var pagina = 0
    @State private var vuelta = 0
    @State private var fondo: UIImage?
    @State private var ancho: CGFloat = 388
    /// El formato de la música se recuerda para la próxima.
    @AppStorage("formatoMusica") private var formato = FormatoMusica.original.rawValue
    /// Lo más alto que puede ser la foto o el video, para que las opciones se vean sin bajar.
    private var alto: CGFloat {
        guard let h else { return 430 }
        return h.elementos.count > 1 || h.opciones.count + (h.musica ? 1 : 0) > 4 ? 356 : 430
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let h { contenido(h) } else if let fallo { elFallo(fallo) } else { esqueleto }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ancho = $0 }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { FondoDe(imagen: fondo) }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaBar(edge: .bottom) { if let h, h.tipo != "lista" { pie(h) } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cerrar", systemImage: "xmark") { cerrar() }.accessibilityIdentifier("cerrar")
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        IconoSitio(nombre: h?.sitio ?? Self.sitio(de: mirando.enlace), lado: 24)
                        Text(h?.sitio ?? Self.sitio(de: mirando.enlace)).font(.headline)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Más", systemImage: "ellipsis") {
                        Button("Abrir la publicación", systemImage: "safari") { if let u = URL(string: mirando.enlace) { UIApplication.shared.open(u) } }
                        Button("Copiar el enlace", systemImage: "link") { central.copiar(mirando.enlace) }
                        if let u = URL(string: mirando.enlace) { ShareLink(item: u) { Label("Compartir el enlace", systemImage: "square.and.arrow.up") } }
                        Button("Volver a leer", systemImage: "arrow.clockwise") { h = nil; fallo = nil; vuelta += 1 }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: vuelta) { await leer() }
        .task(id: loQueSeMira) {
            guard let d = loQueSeMira else { return }
            let e = h?.elementos.first { $0.i == pagina }
            if let f = await Imagenes.uno.fondo(d, cabeceras: e?.cabeceras) { fondo = f }
        }
    }

    static func sitio(de enlace: String) -> String {
        let host = URL(string: enlace)?.host()?.lowercased() ?? ""
        if host.hasSuffix("youtu.be") { return "YouTube" }
        if host.hasSuffix("fb.watch") { return "Facebook" }
        if host.hasSuffix("twitter.com") { return "X" }
        if host.hasSuffix("pin.it") { return "Pinterest" }
        return Sitio.todos.first { host == $0.dominio || host.hasSuffix("." + $0.dominio) }?.nombre
            ?? host.replacingOccurrences(of: "www.", with: "").components(separatedBy: ".").first?.capitalized ?? "Enlace"
    }

    /// La imagen que da los colores del fondo: la foto que está al frente o la portada.
    private var loQueSeMira: String? {
        guard let h else { return nil }
        if let e = h.elementos.first(where: { $0.i == pagina }) { return e.imagen ?? h.miniatura }
        return h.miniatura
    }

    private func leer() async {
        guard h == nil else { return }
        let id = "ver-" + UUID().uuidString
        defer { Avisos.uno.soltar(id) }
        do {
            let r = try await Motor.uno.pedir("analizar", ["enlace": mirando.enlace, "sesiones": Sesiones.paraElMotor()], como: Hallazgo.self, id: id)
            #if DEBUG
            Recorrido.llego(mirando.enlace, .success(r))
            #endif
            withAnimation(.spring(duration: 0.4)) {
                h = r
                opcion = r.opciones.isEmpty ? (r.tipo == "audio" ? "musica" : "fotos") : (r.elegida ?? r.opciones[0].id)
                elegidas = Set(r.elementos.map(\.i))
            }
        } catch {
            let f = error as? Fallo ?? Fallo(texto: error.localizedDescription)
            if f.cancelado { return }
            #if DEBUG
            Recorrido.llego(mirando.enlace, .failure(f))
            #endif
            withAnimation { fallo = f }
        }
    }

    // MARK: Contenido

    @ViewBuilder private func contenido(_ h: Hallazgo) -> some View {
        switch h.tipo {
        case "lista": lista(h)
        case "fotos": fotos(h)
        case "audio": portada(h)
        default: video(h)
        }
        if h.tipo != "lista" {
            VStack(alignment: .leading, spacing: 5) {
                if !h.titulo.isEmpty { Text(h.titulo).font(.headline).lineLimit(2).textSelection(.enabled) }
                let datos = [h.autor ?? "", Medida.tiempo(h.duracion)].filter { !$0.isEmpty }.joined(separator: " · ")
                if !datos.isEmpty { Text(datos).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let a = h.aviso, !a.isEmpty { aviso(a, h) }
        }
        if h.tipo == "video" { calidades(h) }
        if h.tipo == "fotos", h.musica { fotosOMusica(h) }
        if opcion == "musica", h.tipo != "lista" { formatos(h).transition(.opacity.combined(with: .move(edge: .top))) }
    }

    // MARK: Formato de la música

    private var elegido: FormatoMusica { FormatoMusica(rawValue: formato) ?? .original }

    private func formatos(_ h: Hallazgo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 8) {
                    ForEach(FormatoMusica.alBajar) { f in
                        let si = elegido == f
                        Button {
                            withAnimation(.snappy(duration: 0.25)) { formato = f.rawValue }
                            gestor.recien = nil
                        } label: {
                            Text(f.nombre).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(si ? Color.sobreAcento : .primary)
                                .frame(maxWidth: .infinity).frame(height: 44)
                                .background { if si { Capsule().fill(Color.acento) } }
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .accessibilityIdentifier("formato-\(f.rawValue)")
                        .accessibilityAddTraits(si ? .isSelected : [])
                    }
                }
            }
            .toque(formato)
            Text(explica(elegido, h)).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
    }

    private func explica(_ f: FormatoMusica, _ h: Hallazgo) -> String {
        let s = h.sonido
        let peso: String
        switch f {
        case .original: peso = Medida.peso(s?.peso ?? 0)
        case .m4a: peso = Medida.peso(Int(h.duracion * 160 * 125))
        default: peso = Medida.peso(f.pesaria(h.duracion))
        }
        let unos = peso.isEmpty ? "" : " Unos \(peso)."
        switch f {
        case .original:
            let que = s.map { " en \(FormatoMusica.insignia($0.formato))" + ($0.kbps > 0 ? " a \($0.kbps) kbps" : "") } ?? ""
            return "La que mejor suena: tal como la entrega la página\(que), sin tocarle nada." + unos
        case .alac: return "Suena igual que la original y la aceptan todas las apps de Apple, pero pesa mucho más." + unos
        case .mp3: return "Para carros, parlantes y aparatos viejos. Casi no se nota la diferencia." + unos
        default: return "El de siempre (AAC): liviano y lo abre cualquier app del iPhone." + unos
        }
    }

    private func video(_ h: Hallazgo) -> some View {
        Group {
            if let v = h.vista { CajaVideo(vista: v, miniatura: h.miniatura, ancho: ancho, alto: alto) }
            else {
                Portada(direccion: h.miniatura, ancho: ancho, alto: alto)
                    .overlay(alignment: .bottom) {
                        Text("No se puede ver antes, pero sí bajar").font(.footnote.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 9).glassEffect(.regular, in: .capsule).padding(12)
                    }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func portada(_ h: Hallazgo) -> some View {
        VStack(spacing: 18) {
            Miniatura(direccion: h.miniatura, lado: 900).frame(width: 280, height: 280).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 20, y: 10)
            if let v = h.vista { MuestraDeSonido(vista: v) }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
    }

    private func fotos(_ h: Hallazgo) -> some View {
        VStack(spacing: 16) {
            TabView(selection: $pagina) {
                ForEach(h.elementos) { e in
                    PaginaFoto(e: e, cuantas: h.elementos.count, alFrente: pagina == e.i, ancho: ancho, alto: altoDePaginas(h)).tag(e.i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: altoDePaginas(h))
            if h.elementos.count > 1 { tira(h) }
        }
    }

    /// Si todas son apaisadas no hace falta tanto alto.
    private func altoDePaginas(_ h: Hallazgo) -> CGFloat {
        let altos = h.elementos.map { e -> CGFloat in
            e.ancho > 0 && e.alto > 0 ? cabe(CGFloat(e.ancho) / CGFloat(e.alto), ancho: ancho, alto: alto).height : alto
        }
        return max(200, altos.max() ?? alto)
    }

    /// Todas las fotos chiquitas, para elegir cuáles bajar.
    private func tira(_ h: Hallazgo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Elige cuáles").font(.subheadline.weight(.semibold))
                Spacer()
                let todas = elegidas.count == h.elementos.count
                Button(todas ? "Quitar todas" : "Elegir todas") { gestor.recien = nil; elegidas = todas ? [] : Set(h.elementos.map(\.i)) }
                    .font(.subheadline)
            }
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(h.elementos) { e in
                            let si = elegidas.contains(e.i)
                            Button {
                                gestor.recien = nil
                                if pagina == e.i { if si { elegidas.remove(e.i) } else { elegidas.insert(e.i) } }
                                else { withAnimation { pagina = e.i }; if !si { elegidas.insert(e.i) } }
                            } label: {
                                Miniatura(direccion: e.imagen, lado: 240, cabeceras: e.cabeceras)
                                    .frame(width: 70, height: 92)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .opacity(si ? 1 : 0.4)
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(pagina == e.i ? Color.acento : .clear, lineWidth: 2.5))
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: si ? "checkmark.circle.fill" : "circle").font(.title3)
                                            .symbolRenderingMode(.palette).foregroundStyle(si ? Color.sobreAcento : .white, si ? Color.acento : .black.opacity(0.25))
                                            .shadow(color: .black.opacity(0.35), radius: 2).padding(5)
                                    }
                                    .overlay(alignment: .topLeading) {
                                        if e.tipo != "foto" {
                                            Image(systemName: e.tipo == "viva" ? "livephoto" : "play.fill").font(.caption2.bold()).foregroundStyle(.white).padding(6).shadow(radius: 3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .id(e.i)
                            .accessibilityLabel("Foto \(e.i + 1)")
                            .accessibilityAddTraits(si ? .isSelected : [])
                        }
                    }
                }
                .scrollClipDisabled()
                .onChange(of: pagina) { _, n in withAnimation { sv.scrollTo(n, anchor: .center) } }
            }
        }
    }

    // MARK: Opciones, en mosaicos de vidrio

    private struct Mosaico: Identifiable {
        var id: String
        var icono: String
        var nombre: String
        var detalle: String
    }

    private func calidades(_ h: Hallazgo) -> some View {
        mosaicos(h.opciones.map { o in
            Mosaico(id: o.id, icono: "play.rectangle", nombre: o.nombre + (o.fps > 40 ? " · \(o.fps) fps" : ""),
                    detalle: [Medida.peso(o.peso), o.detalle, o.convierte ? "se convierte" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
        } + (h.musica ? [Mosaico(id: "musica", icono: "music.note", nombre: "Solo música", detalle: detalleMusica(h))] : []))
    }

    private func fotosOMusica(_ h: Hallazgo) -> some View {
        mosaicos([
            Mosaico(id: "fotos", icono: "photo.on.rectangle", nombre: h.elementos.count == 1 ? "Foto" : "Fotos", detalle: "A tu galería"),
            Mosaico(id: "musica", icono: "music.note", nombre: "Solo música", detalle: detalleMusica(h)),
        ])
    }

    private func detalleMusica(_ h: Hallazgo) -> String {
        guard opcion == "musica" else { return "A tu pestaña Música" }
        return elegido == .original ? h.sonido.map { FormatoMusica.insignia($0.formato) } ?? "Original" : elegido.nombre
    }

    private func mosaicos(_ cosas: [Mosaico]) -> some View {
        GlassEffectContainer(spacing: 4) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(cosas) { mosaico($0) }
            }
        }
        .toque(opcion)
    }

    private func mosaico(_ m: Mosaico) -> some View {
        let si = opcion == m.id
        return Button {
            withAnimation(.snappy(duration: 0.25)) { opcion = m.id }
            gestor.recien = nil
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.nombre).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                    if !m.detalle.isEmpty { Text(m.detalle).font(.caption).opacity(0.7).lineLimit(1).minimumScaleFactor(0.8) }
                }
                Spacer(minLength: 0)
                Image(systemName: si ? "checkmark.circle.fill" : m.icono).font(si ? .title3 : .body.weight(.medium)).opacity(si ? 1 : 0.7)
                    .contentTransition(.symbolEffect(.replace))
            }
            .foregroundStyle(si ? Color.sobreAcento : .primary)
            .padding(.leading, 16).padding(.trailing, 14)
            .frame(height: 62)
            .background { if si { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.acento) } }
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier("opcion-\(m.id)")
        .accessibilityAddTraits(si ? .isSelected : [])
    }

    private func aviso(_ t: String, _ h: Hallazgo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(t, systemImage: "info.circle").font(.footnote)
            Button("Iniciar sesión en \(h.sitio)") { central.iniciarSesion(h.dominio, despues: h.enlace) }.font(.footnote.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tarjeta(18)
    }

    // MARK: Listas

    private func lista(_ h: Hallazgo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(h.titulo.isEmpty ? "Lista" : h.titulo).font(.title3.bold())
                Text("\(h.entradas?.count ?? 0) para elegir").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(h.entradas ?? []) { e in
                Button { if let l = e.enlace { central.ver(l) } } label: { FilaEntrada(entrada: e) }.buttonStyle(.plain)
            }
        }
        .padding(.top, 6)
    }

    // MARK: Esperar y fallar

    private var esqueleto: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Leyendo el enlace…").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            .frame(width: 242, height: alto)
            .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 10) {
                Capsule().frame(width: 260, height: 16)
                Capsule().frame(width: 140, height: 12)
            }
            .foregroundStyle(.primary.opacity(0.12))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.primary.opacity(0.08)).frame(height: 62) }
            }
        }
        .phaseAnimator([1.0, 0.6]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.8) }
    }

    private func elFallo(_ f: Fallo) -> some View {
        VStack(spacing: 18) {
            Image(systemName: f.sesion == nil ? "exclamationmark.magnifyingglass" : "person.crop.circle.badge.questionmark")
                .font(.system(size: 54, weight: .light)).foregroundStyle(.secondary).padding(.top, 70)
            Text(f.texto).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            if let s = f.sesion {
                Text("Entras una sola vez en el navegador de la app. Tu contraseña la escribes tú en la página de verdad; la app no la ve ni la guarda.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Iniciar sesión") { central.iniciarSesion(s, despues: mirando.enlace) }.buttonStyle(BotonPrincipal()).padding(.top, 8)
            }
            Button("Probar otra vez") { fallo = nil; vuelta += 1 }.font(.body.weight(.semibold)).padding(10)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .accessibilityIdentifier("fallo")
    }

    // MARK: Botón de abajo

    @ViewBuilder private func pie(_ h: Hallazgo) -> some View {
        VStack(spacing: 8) {
            if let t = gestor.tarea(de: h.clave) {
                BarraDescarga(tarea: t)
            } else if let u = gestor.recien, u.enlace == h.enlace {
                HStack(spacing: 10) {
                    Label(u.tipo == "audio" ? "Lista en tu música" : "Guardado en \(Guardador.puedeAlbumes ? u.sitio : "Fotos")", systemImage: "checkmark.circle.fill")
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 56).glassEffect(.regular, in: .capsule)
                        .accessibilityIdentifier("listo")
                    Button { central.dejarDeVer { central.abrir(u) } } label: {
                        Label(u.tipo == "audio" ? "Escuchar" : "Ver", systemImage: u.tipo == "audio" ? "play.fill" : "eye.fill")
                            .font(.headline).padding(.horizontal, 20).frame(height: 56)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            } else {
                Button {
                    let nombre = h.opciones.first { $0.id == opcion }?.nombre ?? opcion
                    gestor.recien = nil
                    gestor.bajar(h, opcion: opcion, nombre: nombre, elementos: h.tipo == "fotos" && opcion != "musica" ? elegidas.sorted() : nil,
                                 formato: opcion == "musica" ? elegido.rawValue : nil)
                } label: { Label(textoBoton(h), systemImage: "arrow.down") }
                    .buttonStyle(BotonPrincipal())
                    .disabled(h.tipo == "fotos" && opcion != "musica" && elegidas.isEmpty)
                    .accessibilityIdentifier("bajar")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .animation(.spring(duration: 0.35), value: gestor.tareas.count)
    }

    private func textoBoton(_ h: Hallazgo) -> String {
        if opcion == "musica" { return elegido == .original ? "Bajar la música" : "Bajar en \(elegido.nombre)" }
        if h.tipo == "fotos" {
            let n = elegidas.count
            return n == 1 ? (h.elementos.count == 1 ? "Bajar" : "Bajar 1") : "Bajar \(n)"
        }
        return "Bajar"
    }
}

/// Una portada con su propia forma.
struct Portada: View {
    var direccion: String?
    var ancho: CGFloat
    var alto: CGFloat
    @State private var forma: CGFloat = 9 / 16
    var body: some View {
        let t = cabe(forma, ancho: ancho, alto: alto)
        Miniatura(direccion: direccion, lado: 1000) { forma = $0.size.width / max(1, $0.size.height) }
            .frame(width: t.width, height: t.height)
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
    }
}

/// Una foto, un video o una foto en movimiento al centro de su página.
private struct PaginaFoto: View {
    var e: Elemento
    var cuantas: Int
    var alFrente: Bool
    var ancho: CGFloat
    var alto: CGFloat
    @State private var formaReal: CGFloat?

    var body: some View {
        let forma = e.ancho > 0 && e.alto > 0 ? CGFloat(e.ancho) / CGFloat(e.alto) : nil
        Group {
            if e.tipo == "video", let u = e.url {
                CajaVideo(vista: Vista(url: u, cabeceras: e.cabeceras), miniatura: e.miniatura, ancho: ancho, alto: alto, forma: forma)
            } else if let m = e.movimiento, alFrente {
                CajaVideo(vista: Vista(url: m), miniatura: e.imagen, mandos: false, ancho: ancho, alto: alto, forma: forma)
            } else {
                let t = cabe(forma ?? formaReal ?? 0.75, ancho: ancho, alto: alto)
                Miniatura(direccion: e.imagen, lado: 1300, cabeceras: e.cabeceras) { formaReal = $0.size.width / max(1, $0.size.height) }
                    .frame(width: t.width, height: t.height)
                    .clipShape(.rect(cornerRadius: 26, style: .continuous))
            }
        }
        .overlay(alignment: .topLeading) { if e.tipo == "viva" { InsigniaViva().padding(12) } }
        .overlay(alignment: .topTrailing) {
            if cuantas > 1 {
                Text("\(e.i + 1) de \(cuantas)").font(.caption.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 10).padding(.vertical, 6).glassEffect(.regular, in: .capsule).padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct InsigniaViva: View {
    var body: some View {
        Label("LIVE", systemImage: "livephoto").font(.caption.weight(.bold)).padding(.horizontal, 10).padding(.vertical, 6).glassEffect(.regular, in: .capsule)
    }
}

/// Escuchar un pedazo de una canción antes de bajarla.
struct MuestraDeSonido: View {
    var vista: Vista
    @State private var p = Pantallita()
    var body: some View {
        Button { p.alternar() } label: {
            Label(p.estado == .falla ? "No se puede escuchar antes" : p.andando ? "Pausar" : "Escuchar", systemImage: p.andando ? "pause.fill" : "play.fill")
                .font(.headline).padding(.horizontal, 22).frame(height: 48)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .task(id: vista) { await p.cargar(vista, sonar: true, mudo: false, andar: false) }
        .onDisappear { p.cerrar() }
    }
}

/// Cómo va una descarga, con su botón para cancelar. La cápsula se va llenando.
struct BarraDescarga: View {
    @Environment(Gestor.self) private var gestor
    var tarea: Tarea
    /// Suelta es de vidrio; dentro de una tarjeta, no.
    var suelta = true

    var body: some View {
        if case let .falla(texto, sesion) = tarea.estado {
            VStack(spacing: 12) {
                Text(texto).font(.subheadline).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    boton("Descartar") { gestor.cancelar(tarea) }
                    if let sesion {
                        boton("Iniciar sesión") { gestor.cancelar(tarea); Central.uno.iniciarSesion(sesion, despues: tarea.hallazgo.enlace) }
                    } else {
                        boton("Reintentar") { gestor.reintentar(tarea) }
                    }
                }
            }
            .padding(suelta ? 14 : 0)
            .modifier(DeVidrio(si: suelta, forma: RoundedRectangle(cornerRadius: 28, style: .continuous)))
            .accessibilityIdentifier("falla-descarga")
        } else {
            HStack(spacing: 14) {
                Aro(fraccion: tarea.fraccion, girando: tarea.estado == .espera).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tarea.texto).font(.headline).lineLimit(1)
                    Text(detalle).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancelar", systemImage: "xmark") { gestor.cancelar(tarea) }
                    .labelStyle(.iconOnly).font(.subheadline.bold()).frame(width: 40, height: 40).contentShape(.circle).buttonStyle(.plain)
            }
            .padding(.leading, 12).padding(.trailing, 8)
            .frame(height: 56)
            .background(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(Color.acento.opacity(0.18)).frame(width: max(56, g.size.width * tarea.fraccion))
                        .animation(.linear(duration: 0.2), value: tarea.fraccion)
                }
            }
            .background { if !suelta { Capsule().fill(.primary.opacity(0.08)) } }
            .clipShape(.capsule)
            .modifier(DeVidrio(si: suelta, forma: Capsule()))
            .accessibilityIdentifier("bajando")
        }
    }

    private func boton(_ t: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) { Text(t).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 46).contentShape(.capsule) }
            .buttonStyle(.plain).encima(Capsule())
    }

    private var detalle: String {
        let p = "\(Int(tarea.fraccion * 100)) %"
        return tarea.rapidez > 20000 ? p + " · " + Medida.peso(Int(tarea.rapidez)) + "/s" : p
    }
}

private struct DeVidrio<F: Shape>: ViewModifier {
    var si: Bool
    var forma: F
    func body(content: Content) -> some View { if si { content.glassEffect(.regular, in: forma) } else { content } }
}

struct Aro: View {
    var fraccion: Double
    var girando = false
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.18), lineWidth: 4)
            Circle().trim(from: 0, to: girando ? 0.2 : max(0.02, fraccion)).stroke(Color.acento, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90)).animation(.linear(duration: 0.15), value: fraccion)
        }
        .padding(2)
    }
}

struct FilaEntrada: View {
    var entrada: Entrada
    var body: some View {
        HStack(spacing: 14) {
            Miniatura(direccion: entrada.miniatura, lado: 420).frame(width: 132, height: 76).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if entrada.duracion > 0 {
                        Text(Medida.tiempo(entrada.duracion)).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.65), in: .capsule).padding(5)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(entrada.titulo).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text([entrada.autor, Medida.vistas(entrada.vistas)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
