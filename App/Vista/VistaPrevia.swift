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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let h { contenido(h) } else if let fallo { elFallo(fallo) } else { esqueleto }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color.fondo)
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
                        Button("Volver a leer", systemImage: "arrow.clockwise") { h = nil; fallo = nil; vuelta += 1 }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: vuelta) { await leer() }
        .presentationDragIndicator(.hidden)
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

    private func leer() async {
        guard h == nil else { return }
        do {
            let r = try await Motor.uno.pedir("analizar", ["enlace": mirando.enlace, "sesiones": await Sesiones.paraElMotor()], como: Hallazgo.self)
            #if DEBUG
            Recorrido.leido = .success(r)
            #endif
            withAnimation(.spring(duration: 0.4)) {
                h = r
                opcion = r.opciones.isEmpty ? (r.tipo == "audio" ? "musica" : "fotos") : (r.elegida ?? r.opciones[0].id)
                elegidas = Set(r.elementos.map(\.i))
            }
        } catch {
            let f = error as? Fallo ?? Fallo(texto: error.localizedDescription)
            #if DEBUG
            Recorrido.leido = .failure(f)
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
                if !h.titulo.isEmpty { Text(h.titulo).font(.headline).lineLimit(3).textSelection(.enabled) }
                let datos = [h.autor ?? "", Medida.tiempo(h.duracion)].filter { !$0.isEmpty }.joined(separator: " · ")
                if !datos.isEmpty { Text(datos).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let a = h.aviso, !a.isEmpty { aviso(a, h) }
        }
        if h.tipo == "video" { calidades(h) }
        if h.tipo == "fotos", h.musica { soloMusica }
    }

    private func video(_ h: Hallazgo) -> some View {
        Group {
            if let v = h.vista { CajaVideo(vista: v, miniatura: h.miniatura) }
            else {
                Miniatura(direccion: h.miniatura, lado: 1000, llenar: false)
                    .overlay(alignment: .bottom) {
                        Text("Este video no se puede ver antes, pero sí bajar").font(.footnote.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 9).glassEffect(.regular, in: .capsule).padding(14)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 440)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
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
        VStack(spacing: 14) {
            TabView(selection: $pagina) {
                ForEach(h.elementos) { e in
                    ZStack {
                        Color.black
                        if e.tipo == "video", let u = e.url {
                            CajaVideo(vista: Vista(url: u, cabeceras: e.cabeceras), miniatura: e.miniatura)
                        } else if let m = e.movimiento, pagina == e.i {
                            CajaVideo(vista: Vista(url: m), miniatura: e.miniatura, mandos: false)
                        } else {
                            Miniatura(direccion: e.miniatura ?? e.url, lado: 1300, cabeceras: e.cabeceras, llenar: false)
                        }
                    }
                    .overlay(alignment: .topLeading) { if e.tipo == "viva" { InsigniaViva().padding(14) } }
                    .tag(e.i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 440)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if h.elementos.count > 1 {
                    Text("\(pagina + 1) de \(h.elementos.count)").font(.footnote.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 12).padding(.vertical, 7).glassEffect(.regular, in: .capsule).padding(12)
                }
            }
            if h.elementos.count > 1 { tira(h) }
        }
    }

    /// Todas las fotos chiquitas, para elegir cuáles bajar.
    private func tira(_ h: Hallazgo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Elige cuáles").font(.subheadline.weight(.semibold))
                Spacer()
                let todas = elegidas.count == h.elementos.count
                Button(todas ? "Quitar todas" : "Elegir todas") { elegidas = todas ? [] : Set(h.elementos.map(\.i)) }
                    .font(.subheadline)
            }
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(h.elementos) { e in
                            let si = elegidas.contains(e.i)
                            Button {
                                if pagina == e.i { if si { elegidas.remove(e.i) } else { elegidas.insert(e.i) } }
                                else { withAnimation { pagina = e.i }; if !si { elegidas.insert(e.i) } }
                            } label: {
                                Miniatura(direccion: e.miniatura ?? e.url, lado: 240, cabeceras: e.cabeceras)
                                    .frame(width: 70, height: 92)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .opacity(si ? 1 : 0.4)
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(pagina == e.i ? Color.acento : .clear, lineWidth: 2.5))
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: si ? "checkmark.circle.fill" : "circle").font(.title3)
                                            .symbolRenderingMode(.palette).foregroundStyle(si ? Color.sobreAcento : .white, si ? Color.acento : .black.opacity(0.25)).padding(5)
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

    private func calidades(_ h: Hallazgo) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(h.opciones.enumerated()), id: \.element.id) { n, o in
                fila(o.id, "play.rectangle", o.nombre + (o.fps > 40 ? " · \(o.fps) fps" : ""),
                     [o.detalle, o.convierte ? "Se convierte para tu galería" : ""].filter { !$0.isEmpty }.joined(separator: ". "), Medida.peso(o.peso))
                if n < h.opciones.count - 1 || h.musica { Divider().padding(.leading, 56) }
            }
            if h.musica { fila("musica", "music.note", "Solo música", "Queda en tu pestaña Música", "") }
        }
        .tarjeta()
        .toque(opcion)
    }

    private var soloMusica: some View {
        VStack(spacing: 0) {
            fila("fotos", "photo.on.rectangle", "Fotos", "Las que elegiste, a tu galería", "")
            Divider().padding(.leading, 56)
            fila("musica", "music.note", "Solo música", "La canción de la publicación", "")
        }
        .tarjeta()
        .toque(opcion)
    }

    private func fila(_ id: String, _ icono: String, _ nombre: String, _ detalle: String, _ peso: String) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { opcion = id } } label: {
            HStack(spacing: 14) {
                Image(systemName: icono).font(.body.weight(.medium)).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nombre).font(.body.weight(.semibold))
                    if !detalle.isEmpty { Text(detalle).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                Text(peso).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: opcion == id ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(opcion == id ? AnyShapeStyle(Color.acento) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("opcion-\(id)")
        .accessibilityAddTraits(opcion == id ? .isSelected : [])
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
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.hueco).frame(height: 440)
                .overlay {
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.large)
                        Text("Leyendo el enlace…").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            RoundedRectangle(cornerRadius: 8).fill(Color.hueco).frame(height: 18)
            RoundedRectangle(cornerRadius: 8).fill(Color.hueco).frame(width: 160, height: 14)
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.hueco).frame(height: 180)
        }
        .phaseAnimator([1.0, 0.55]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.8) }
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
                    Button("Bajar otra vez", systemImage: "arrow.down") { gestor.recien = nil }
                        .labelStyle(.iconOnly).font(.headline).frame(width: 56, height: 56).glassEffect(.regular.interactive(), in: .circle)
                }
                .accessibilityIdentifier("listo")
            } else {
                Button {
                    let nombre = h.opciones.first { $0.id == opcion }?.nombre ?? opcion
                    gestor.recien = nil
                    gestor.bajar(h, opcion: opcion, nombre: nombre, elementos: h.tipo == "fotos" && opcion != "musica" ? elegidas.sorted() : nil)
                } label: { Label(textoBoton(h), systemImage: "arrow.down") }
                    .buttonStyle(BotonPrincipal())
                    .disabled(h.tipo == "fotos" && opcion != "musica" && elegidas.isEmpty)
                    .accessibilityIdentifier("bajar")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .animation(.spring(duration: 0.35), value: gestor.tareas.count)
    }

    private func textoBoton(_ h: Hallazgo) -> String {
        if opcion == "musica" { return "Bajar la música" }
        if h.tipo == "fotos" {
            let n = elegidas.count
            return n == 1 ? (h.elementos.count == 1 ? "Bajar" : "Bajar 1") : "Bajar \(n)"
        }
        return "Bajar"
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
        .task(id: vista) { await p.cargar(vista, sonar: true, mudo: false); p.pausar() }
        .onDisappear { p.cerrar() }
    }
}

/// Cómo va una descarga, con su botón para cancelar.
struct BarraDescarga: View {
    @Environment(Gestor.self) private var gestor
    var tarea: Tarea
    var body: some View {
        if case let .falla(texto, sesion) = tarea.estado {
            VStack(spacing: 10) {
                Text(texto).font(.subheadline).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button("Descartar") { gestor.cancelar(tarea) }.frame(maxWidth: .infinity).frame(height: 48).glassEffect(.regular.interactive(), in: .capsule)
                    if let sesion {
                        Button("Iniciar sesión") { gestor.cancelar(tarea); Central.uno.iniciarSesion(sesion, despues: tarea.hallazgo.enlace) }
                            .frame(maxWidth: .infinity).frame(height: 48).glassEffect(.regular.interactive(), in: .capsule)
                    } else {
                        Button("Reintentar") { gestor.reintentar(tarea) }.frame(maxWidth: .infinity).frame(height: 48).glassEffect(.regular.interactive(), in: .capsule)
                    }
                }
                .font(.subheadline.weight(.semibold)).buttonStyle(.plain)
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .accessibilityIdentifier("falla-descarga")
        } else {
            HStack(spacing: 14) {
                Aro(fraccion: tarea.fraccion, girando: tarea.estado == .espera).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tarea.texto).font(.headline)
                    Text(detalle).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancelar", systemImage: "xmark") { gestor.cancelar(tarea) }
                    .labelStyle(.iconOnly).font(.subheadline.bold()).frame(width: 40, height: 40).contentShape(.circle).buttonStyle(.plain)
            }
            .padding(.leading, 12).padding(.trailing, 8)
            .frame(height: 56)
            .glassEffect(.regular, in: .capsule)
            .accessibilityIdentifier("bajando")
        }
    }
    private var detalle: String {
        let p = "\(Int(tarea.fraccion * 100)) %"
        return tarea.rapidez > 20000 ? p + " · " + Medida.peso(Int(tarea.rapidez)) + "/s" : p
    }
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
