import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct Caratula: View {
    var cancion: Cancion?
    var lado: CGFloat = 54
    @State private var imagen: UIImage?
    var body: some View {
        ZStack {
            Color.hueco
            if let imagen { Image(uiImage: imagen).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.system(size: lado * 0.36, weight: .medium)).foregroundStyle(.secondary) }
        }
        .frame(width: lado, height: lado)
        .clipShape(RoundedRectangle(cornerRadius: max(8, lado * 0.12), style: .continuous))
        .task(id: cancion?.id) {
            guard let u = cancion?.caratula else { imagen = nil; return }
            imagen = await Imagenes.deArchivo(u, video: false, lado: lado * 3)
        }
    }
}

/// Opus, ALAC, MP3… en chiquito.
struct InsigniaFormato: View {
    var formato: String
    var body: some View {
        Text(FormatoMusica.insignia(formato)).font(.system(size: 9.5, weight: .bold)).kerning(0.3).foregroundStyle(.secondary)
            .padding(.horizontal, 6).frame(height: 16).background(.primary.opacity(0.1), in: .rect(cornerRadius: 5, style: .continuous))
    }
}

struct PantallaMusica: View {
    @Environment(Musica.self) private var musica
    @State private var buscar = ""
    @State private var trayendo = false
    @State private var ecualizando = false

    private var lista: [Cancion] {
        buscar.isEmpty ? musica.canciones : musica.canciones.filter { ($0.titulo + " " + $0.autor).localizedCaseInsensitiveContains(buscar) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if musica.canciones.isEmpty {
                    ContentUnavailableView {
                        Label("Aún no hay música", systemImage: "music.note.list")
                    } description: {
                        Text("En Bajar, elige «Solo música» y la canción queda aquí. También puedes traer la que tengas en Archivos.")
                    } actions: {
                        Button { trayendo = true } label: { Text("Traer de Archivos").font(.headline).padding(.horizontal, 22).frame(height: 48).contentShape(.capsule) }
                            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                    }
                } else {
                    List {
                        if buscar.isEmpty { arriba.listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 4, leading: 20, bottom: 12, trailing: 20)) }
                        ForEach(lista) { c in FilaCancion(c: c) }
                            .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .searchable(text: $buscar, prompt: "Buscar en tu música")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { FondoSuave() }
            .navigationTitle("Música")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                TituloIzquierda("Música")
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Ecualizador", systemImage: "slider.vertical.3") { ecualizando = true }.accessibilityIdentifier("ecualizador")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Traer de Archivos", systemImage: "plus") { trayendo = true }.accessibilityIdentifier("traer")
                }
            }
        }
        .fileImporter(isPresented: $trayendo, allowedContentTypes: [.audio, .mpeg4Movie, UTType(filenameExtension: "opus") ?? .audio, UTType(filenameExtension: "ogg") ?? .audio], allowsMultipleSelection: true) { r in
            if case let .success(u) = r { Task { await musica.importar(u) } }
        }
        .sheet(isPresented: $ecualizando) { PantallaEcualizador().presentationDetents([.height(560)]) }
        .task { await musica.reconocer() }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .init("recorrido-ecualizador"))) { n in ecualizando = n.object as? Bool ?? false }
        #endif
    }

    private var arriba: some View {
        HStack(spacing: 10) {
            boton("Reproducir", "play.fill") {
                musica.mezclar = false
                if let c = musica.canciones.first { musica.tocar(c) }
            }
            boton("Mezclar", "shuffle") {
                musica.mezclar = true
                if let c = musica.canciones.randomElement() { musica.tocar(c) }
            }
        }
    }

    private func boton(_ t: String, _ icono: String, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) { Label(t, systemImage: icono).font(.headline).frame(maxWidth: .infinity).frame(height: 50).contentShape(.capsule) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct FilaCancion: View {
    @Environment(Musica.self) private var musica
    var c: Cancion

    var body: some View {
        let esta = musica.actual?.id == c.id
        Button { esta ? musica.alternar() : musica.tocar(c) } label: {
            HStack(spacing: 14) {
                Caratula(cancion: c)
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.titulo).font(.body.weight(esta ? .semibold : .regular)).lineLimit(1)
                    HStack(spacing: 7) {
                        InsigniaFormato(formato: c.tipo)
                        Text(c.autor).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let p = musica.convirtiendo[c.id] {
                    Aro(fraccion: p, girando: p <= 0).frame(width: 26, height: 26)
                } else if esta {
                    Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: musica.sonando)
                } else {
                    Text(Medida.tiempo(c.duracion)).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("cancion")
        .swipeActions {
            Button("Borrar", systemImage: "trash", role: .destructive) { musica.borrar(c) }
            ShareLink(item: c.ruta) { Label("Compartir", systemImage: "square.and.arrow.up") }.tint(.gray)
        }
        .contextMenu { OpcionesCancion(c: c) }
    }
}

/// Lo que se puede hacer con una canción.
struct OpcionesCancion: View {
    @Environment(Musica.self) private var musica
    var c: Cancion

    var body: some View {
        Menu("Convertir a…", systemImage: "arrow.triangle.2.circlepath") {
            ForEach([FormatoMusica.alac, .mp3, .m4a, .flac, .wav].filter { $0.rawValue != c.tipo }) { f in
                Button { musica.convertir(c, a: f) } label: {
                    Text(f.nombre)
                    Text(Self.para(f, c.duracion))
                }
            }
        }
        .disabled(musica.convirtiendo[c.id] != nil)
        ShareLink(item: c.ruta) { Label("Compartir o guardar en Archivos", systemImage: "square.and.arrow.up") }
        if !c.enlace.isEmpty { Button("Ver la publicación", systemImage: "link") { Central.uno.ver(c.enlace) } }
        Button("Borrar", systemImage: "trash", role: .destructive) { musica.borrar(c) }
    }

    static func para(_ f: FormatoMusica, _ s: Double) -> String {
        let que: String
        switch f {
        case .alac: que = "Sin pérdida, para Apple"
        case .mp3: que = "Suena en cualquier aparato"
        case .m4a: que = "Liviana, para iPhone"
        case .flac: que = "Sin pérdida, para PC"
        case .wav: que = "Sin comprimir, para editar"
        case .original: que = ""
        }
        let p = Medida.peso(f.pesaria(s))
        return p.isEmpty ? que : "\(que) · unos \(p)"
    }
}

extension FormatoMusica {
    /// Más o menos cuánto ocuparía una canción así de larga.
    func pesaria(_ s: Double) -> Int {
        let kbps: Double = switch self {
        case .original: 0
        case .alac, .flac: 960
        case .mp3: 320
        case .m4a: 256
        case .wav: 1536
        }
        return Int(s * kbps * 125)
    }
}

/// La barrita que queda sobre las pestañas mientras suena algo.
struct MiniReproductor: View {
    @Environment(Musica.self) private var musica
    var body: some View {
        HStack(spacing: 12) {
            Caratula(cancion: musica.actual, lado: 32)
            Text(musica.actual?.titulo ?? "").font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 4)
            Button(musica.sonando ? "Pausar" : "Seguir", systemImage: musica.sonando ? "pause.fill" : "play.fill") { musica.alternar() }
                .labelStyle(.iconOnly).font(.title3).contentTransition(.symbolEffect(.replace)).frame(width: 34, height: 40).contentShape(.rect)
            Button("Siguiente", systemImage: "forward.fill") { musica.siguiente() }.labelStyle(.iconOnly).font(.body).frame(width: 34, height: 40).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture { Central.uno.reproductor() }
        .accessibilityIdentifier("mini")
    }
}

struct Sonando: View {
    @Environment(Musica.self) private var musica
    @State private var moviendo: Double?
    @State private var fondo: UIImage?
    @State private var ecualizando = false

    var body: some View {
        VStack(spacing: 24) {
            Capsule().fill(.primary.opacity(0.3)).frame(width: 38, height: 5).padding(.top, 8)
            Spacer(minLength: 0)
            GeometryReader { g in
                Caratula(cancion: musica.actual, lado: min(g.size.width, g.size.height))
                    .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
                    .scaleEffect(musica.sonando ? 1 : 0.88)
                    .animation(.spring(duration: 0.5, bounce: 0.3), value: musica.sonando)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: 360)
            VStack(spacing: 6) {
                Text(musica.actual?.titulo ?? "").font(.title2.bold()).lineLimit(2).multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    if let c = musica.actual { InsigniaFormato(formato: c.tipo) }
                    Text(musica.actual?.autor ?? "").font(.title3).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            linea
            mandos
            pie
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { FondoDe(imagen: fondo) }
        .sheet(isPresented: $ecualizando) { PantallaEcualizador().presentationDetents([.height(560)]) }
        .task(id: musica.actual?.id) {
            guard let u = musica.actual?.caratula, let i = await Imagenes.deArchivo(u, video: false, lado: 240) else { fondo = nil; return }
            fondo = Imagenes.borrosa(i)
        }
    }

    private var linea: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { min(moviendo ?? musica.va, max(1, musica.dura)) }, set: { moviendo = $0 }), in: 0...max(1, musica.dura)) { tocando in
                if !tocando, let m = moviendo { musica.ir(a: m); moviendo = nil }
            }
            HStack {
                Text(reloj(moviendo ?? musica.va))
                Spacer()
                Text("-" + reloj(max(0, musica.dura - (moviendo ?? musica.va))))
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var mandos: some View {
        HStack(spacing: 0) {
            mando("shuffle", musica.mezclar ? "Mezclar, activado" : "Mezclar", activo: musica.mezclar) { musica.mezclar.toggle() }
            mando("backward.fill", "Anterior", tam: 26) { musica.anterior() }
            Button { musica.alternar() } label: {
                Image(systemName: musica.sonando ? "pause.fill" : "play.fill").font(.system(size: 32, weight: .bold))
                    .contentTransition(.symbolEffect(.replace)).frame(width: 78, height: 78)
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(musica.sonando ? "Pausar" : "Seguir")
            mando("forward.fill", "Siguiente", tam: 26) { musica.siguiente() }
            mando(musica.repetir == .una ? "repeat.1" : "repeat", ["Repetir", "Repetir todas", "Repetir esta"][musica.repetir.rawValue], activo: musica.repetir != .no) {
                musica.repetir = Musica.Repetir(rawValue: (musica.repetir.rawValue + 1) % 3) ?? .no
            }
        }
        .buttonStyle(.plain)
    }

    /// El ecualizador, a dónde suena y qué más se puede hacer.
    private var pie: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { ecualizando = true } label: {
                    Label(musica.ecualizacion.plano ? "Ecualizador" : musica.ecualizacion.nombre, systemImage: "slider.vertical.3").font(.subheadline.weight(.semibold))
                        .lineLimit(1).padding(.horizontal, 18).frame(height: 48).contentShape(.capsule)
                }
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityIdentifier("ecualizador")
                Spacer(minLength: 0)
                SalidaDeSonido().frame(width: 48, height: 48).glassEffect(.regular.interactive(), in: .circle)
                if let c = musica.actual {
                    Menu { OpcionesCancion(c: c) } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 48, height: 48).contentShape(.circle) }
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Más opciones")
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func reloj(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private func mando(_ icono: String, _ nombre: String, tam: CGFloat = 19, activo: Bool = true, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            Image(systemName: icono).font(.system(size: tam, weight: .semibold)).foregroundStyle(activo ? .primary : .tertiary)
                .contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect)
        }
        .accessibilityLabel(nombre)
    }
}

/// El botón oficial para mandar el sonido a audífonos, un parlante o la tele.
private struct SalidaDeSonido: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .label
        v.activeTintColor = .label
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}
